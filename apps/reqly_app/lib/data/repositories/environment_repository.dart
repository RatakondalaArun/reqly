import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:reqly_core/reqly_core.dart' hide Variable;
import 'package:reqly_core/reqly_core.dart' as core show Variable;

import '../db/database.dart';
import '../secrets/secret_store.dart';

int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

/// Where a variable list belongs.
enum VarScope {
  global('global'),
  environment('environment'),
  collection('collection');

  const VarScope(this.dbName);

  final String dbName;
}

/// An environment with its variable count, for lists.
class EnvironmentSummary {
  const EnvironmentSummary(this.environment, this.variables);

  final Environment environment;
  final int variables;
}

/// The six environment colours, by stored name.
const environmentColors = ['green', 'amber', 'red', 'blue', 'purple', 'teal'];

/// Environments, variables of every stored scope, and folder auth. Secret
/// values go to [SecretStore]; their database rows keep `value = NULL`.
class EnvironmentRepository {
  EnvironmentRepository(this._db, this._secrets);

  final AppDatabase _db;
  final SecretStore _secrets;

  // ---- environments ----

  Stream<List<EnvironmentSummary>> watchEnvironments(String projectId) => _db
      .customSelect(
        'SELECT e.*, (SELECT COUNT(*) FROM variables v WHERE v.scope = ? AND v.scope_id = e.id) AS n '
        'FROM environments e WHERE e.project_id = ? ORDER BY e.sort_key, e.created_at',
        variables: [Variable.withString(VarScope.environment.dbName), Variable.withString(projectId)],
        readsFrom: {_db.environments, _db.variables},
      )
      .watch()
      .map((rows) => [for (final r in rows) EnvironmentSummary(_db.environments.map(r.data), r.read<int>('n'))]);

  Future<Environment?> environment(String id) =>
      (_db.select(_db.environments)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<String> createEnvironment(String projectId, String name, {String? color}) async {
    final last =
        await (_db.select(_db.environments)
              ..where((t) => t.projectId.equals(projectId))
              ..orderBy([(t) => OrderingTerm.desc(t.sortKey)])
              ..limit(1))
            .getSingleOrNull();
    final count = await (_db.select(_db.environments)..where((t) => t.projectId.equals(projectId))).get();
    final id = newId();
    final now = _now();
    await _db
        .into(_db.environments)
        .insert(
          EnvironmentsCompanion.insert(
            id: id,
            projectId: Value(projectId),
            name: name,
            color: Value(color ?? environmentColors[count.length % environmentColors.length]),
            sortKey: Value(SortKeys.between(last?.sortKey, null)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> renameEnvironment(String id, String name) => (_db.update(
    _db.environments,
  )..where((t) => t.id.equals(id))).write(EnvironmentsCompanion(name: Value(name), updatedAt: Value(_now())));

  Future<void> setColor(String id, String color) => (_db.update(
    _db.environments,
  )..where((t) => t.id.equals(id))).write(EnvironmentsCompanion(color: Value(color), updatedAt: Value(_now())));

  /// Deletes an environment with its variables and their secret values.
  Future<void> deleteEnvironment(String id) => _db.transaction(() async {
    final vars = await _rows(VarScope.environment, id);
    await (_db.delete(
      _db.variables,
    )..where((t) => t.scope.equals(VarScope.environment.dbName) & t.scopeId.equals(id))).go();
    await (_db.delete(_db.environments)..where((t) => t.id.equals(id))).go();
    await _secrets.deleteAll([for (final v in vars) SecretStore.variableKey(v.id)]);
  });

  /// Copies an environment as "<name> copy", secrets included. Returns its id.
  Future<String> duplicateEnvironment(String id) => _db.transaction(() async {
    final src = await environment(id);
    if (src == null) throw ArgumentError('No environment $id');
    final copy = await createEnvironment(src.projectId!, '${src.name} copy', color: src.color);
    final vars = await variables(VarScope.environment, id);
    await saveVariables(VarScope.environment, copy, [
      for (final v in vars)
        core.Variable(key: v.key, value: v.value, enabled: v.enabled, secret: v.secret, description: v.description),
    ]);
    return copy;
  });

  // ---- variables ----

  Future<List<VariableRow>> _rows(VarScope scope, String scopeId) =>
      (_db.select(_db.variables)
            ..where((t) => t.scope.equals(scope.dbName) & t.scopeId.equals(scopeId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
          .get();

  core.Variable _toModel(VariableRow r) => core.Variable(
    id: r.id,
    key: r.key,
    value: r.secret ? _secrets.peek(SecretStore.variableKey(r.id)) : r.value,
    enabled: r.enabled,
    secret: r.secret,
  );

  /// A scope's variables with secret values filled in (null when the
  /// keychain could not be read).
  Future<List<core.Variable>> variables(VarScope scope, String scopeId) async => [
    for (final r in await _rows(scope, scopeId)) _toModel(r),
  ];

  Stream<List<core.Variable>> watchVariables(VarScope scope, String scopeId) =>
      (_db.select(_db.variables)
            ..where((t) => t.scope.equals(scope.dbName) & t.scopeId.equals(scopeId))
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey)]))
          .watch()
          .map((rows) => [for (final r in rows) _toModel(r)]);

  /// Every folder variable in [projectId], by folder id.
  Stream<Map<String, List<core.Variable>>> watchFolderVariables(String projectId) => _db
      .customSelect(
        'SELECT v.* FROM variables v JOIN collections c ON c.id = v.scope_id '
        'WHERE v.scope = ? AND c.project_id = ? ORDER BY v.sort_key',
        variables: [Variable.withString(VarScope.collection.dbName), Variable.withString(projectId)],
        readsFrom: {_db.variables, _db.collections},
      )
      .watch()
      .map((rows) {
        final out = <String, List<core.Variable>>{};
        for (final r in rows) {
          final row = _db.variables.map(r.data);
          out.putIfAbsent(row.scopeId!, () => []).add(_toModel(row));
        }
        return out;
      });

  /// Replaces a scope's variables with [vars], in that order. Secret values
  /// go to the keychain (a secret with a null value keeps its stored one);
  /// removed variables lose their secret values. Throws
  /// [SecretStoreUnavailable] if a secret must be written and cannot be.
  Future<void> saveVariables(VarScope scope, String scopeId, List<core.Variable> vars) async {
    final keys = SortKeys.sequence(vars.length);
    final before = await _rows(scope, scopeId);
    final keep = {for (final v in vars) v.id};
    // Keychain first: if it fails, the database is left as it was.
    for (final v in vars) {
      final key = SecretStore.variableKey(v.id);
      if (v.secret && v.value != null) await _secrets.write(key, v.value!);
    }
    await _db.transaction(() async {
      await (_db.delete(_db.variables)..where((t) => t.scope.equals(scope.dbName) & t.scopeId.equals(scopeId))).go();
      for (var i = 0; i < vars.length; i++) {
        final v = vars[i];
        await _db
            .into(_db.variables)
            .insert(
              VariablesCompanion.insert(
                id: v.id,
                scope: scope.dbName,
                scopeId: Value(scopeId),
                key: v.key,
                value: Value(v.secret ? null : v.value),
                enabled: Value(v.enabled),
                secret: Value(v.secret),
                sortKey: Value(keys[i]),
              ),
            );
      }
    });
    await _secrets.deleteAll([
      for (final b in before)
        if (!keep.contains(b.id)) SecretStore.variableKey(b.id),
      // Secret turned into text: its keychain value is no longer used.
      for (final v in vars)
        if (!v.secret) SecretStore.variableKey(v.id),
    ]);
  }

  // ---- folder auth ----

  Future<AuthConfig> folderAuth(String folderId) async {
    final row = await (_db.select(_db.collections)..where((t) => t.id.equals(folderId))).getSingleOrNull();
    if (row?.authJson == null) return const InheritAuth();
    return AuthConfig.fromJson((jsonDecode(row!.authJson!) as Map).cast<String, Object?>());
  }

  /// Sets a folder's auth. [InheritAuth] clears it.
  Future<void> setFolderAuth(String folderId, AuthConfig auth) =>
      (_db.update(_db.collections)..where((t) => t.id.equals(folderId))).write(
        CollectionsCompanion(
          authJson: Value(auth is InheritAuth ? null : jsonEncode(auth.toJson())),
          updatedAt: Value(_now()),
        ),
      );
}
