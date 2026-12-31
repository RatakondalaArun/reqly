import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:reqly_core/reqly_core.dart' hide Variable;

import '../db/database.dart';
import '../secrets/secret_store.dart';

int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

Map<String, Object?> _decode(String json) => (jsonDecode(json) as Map).cast<String, Object?>();

/// Request-local secret values: kept out of stored JSON and put in the
/// keychain as one entry per request (or tab) holding `{variableId: value}`.
class RequestSecrets {
  RequestSecrets(this._store);

  final SecretStore _store;

  Map<String, String> _read(String key) {
    final raw = _store.peek(key);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, String>();
    } on Object {
      return {};
    }
  }

  /// Stores [spec]'s secret values under [key] and returns its JSON without
  /// them. A secret with no value in [spec] keeps its stored value.
  Future<String> strip(String key, RequestSpec spec) async {
    // Keychain not readable: the values cannot be kept (the app shows a banner).
    if (!_store.ready) return jsonEncode(spec.toJson());
    final old = _read(key);
    final values = <String, String>{
      for (final v in spec.variables)
        if (v.secret && (v.value ?? old[v.id]) != null) v.id: v.value ?? old[v.id]!,
    };
    if (values.isEmpty) {
      await _store.delete(key);
    } else if (!_mapEquals(values, old)) {
      await _store.write(key, jsonEncode(values));
    }
    return jsonEncode(spec.toJson());
  }

  /// [spec] with secret values filled in from [key].
  RequestSpec hydrate(String key, RequestSpec spec) {
    if (!spec.variables.any((v) => v.secret)) return spec;
    final values = _read(key);
    if (values.isEmpty) return spec;
    return spec.copyWith(
      variables: [
        for (final v in spec.variables) v.secret && values[v.id] != null ? v.copyWith(value: values[v.id]) : v,
      ],
    );
  }

  Future<void> copy(String fromKey, String toKey) async {
    final raw = _store.peek(fromKey);
    if (raw != null && _store.ready) await _store.write(toKey, raw);
  }

  Future<void> delete(String key) => _store.delete(key);

  String? raw(String key) => _store.peek(key);

  Future<void> restore(String key, String? raw) async {
    if (raw != null && _store.ready) await _store.write(key, raw);
  }

  static bool _mapEquals(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}

/// Key/value app settings.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Future<String?> get(String key) async {
    final row = await (_db.select(_db.appSettings)..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> set(String key, String value) =>
      _db.into(_db.appSettings).insertOnConflictUpdate(AppSetting(key: key, value: value));
}

class SearchRequest {
  const SearchRequest(this.row, this.projectName, this.folderPath, this.tags);

  final Request row;
  final String projectName;
  final String folderPath;
  final List<String> tags;
}

class SearchFolder {
  const SearchFolder(this.row, this.projectName, this.parentPath);

  final Collection row;
  final String projectName;
  final String parentPath;
}

class SearchIndex {
  const SearchIndex({required this.requests, required this.folders});

  final List<SearchRequest> requests;
  final List<SearchFolder> folders;
}

/// A folder in the sidebar tree, with its children.
class FolderNode {
  FolderNode(this.collection, this.folders, this.requests);

  final Collection collection;
  final List<FolderNode> folders;
  final List<Request> requests;
}

class WorkspaceTree {
  const WorkspaceTree(this.projectId, this.folders, this.rootRequests);

  final String projectId;
  final List<FolderNode> folders;
  final List<Request> rootRequests;

  /// Every folder, depth-first, with its depth. For pickers.
  List<(Collection, int)> get flatFolders {
    final out = <(Collection, int)>[];
    void walk(List<FolderNode> nodes, int depth) {
      for (final n in nodes) {
        out.add((n.collection, depth));
        walk(n.folders, depth + 1);
      }
    }

    walk(folders, 0);
    return out;
  }

  /// Every request in the order the tree shows them: each folder's
  /// subfolders, then its requests; root requests last.
  Iterable<Request> get allRequests sync* {
    Iterable<Request> walk(List<FolderNode> nodes) sync* {
      for (final n in nodes) {
        yield* walk(n.folders);
        yield* n.requests;
      }
    }

    yield* walk(folders);
    yield* rootRequests;
  }
}

/// Tag rules: lower-case, 1–24 characters of letters, digits, `-` and `_`.
abstract final class TagRules {
  static final RegExp _valid = RegExp(r'^[a-z0-9_-]{1,24}$');

  /// The stored form of [raw], or null when it is not a valid tag.
  static String? normalize(String raw) {
    final t = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
    return _valid.hasMatch(t) ? t : null;
  }

  /// Normalized, de-duplicated, in input order.
  static List<String> clean(Iterable<String> raw) {
    final out = <String>[];
    for (final r in raw) {
      final t = normalize(r);
      if (t != null && !out.contains(t)) out.add(t);
    }
    return out;
  }
}

/// A project with what it holds, for the switcher and manage dialog.
class ProjectSummary {
  const ProjectSummary(this.project, {required this.folders, required this.requests});

  final Project project;
  final int folders;
  final int requests;
}

/// Projects: list, create, rename, delete.
class ProjectRepository {
  ProjectRepository(this._db, [SecretStore? secrets]) : _secrets = secrets ?? SecretStore.memory();

  final AppDatabase _db;
  final SecretStore _secrets;

  Stream<List<ProjectSummary>> watchAll() {
    final query = _db.customSelect(
      'SELECT p.*, '
      '(SELECT COUNT(*) FROM collections c WHERE c.project_id = p.id) AS folder_count, '
      '(SELECT COUNT(*) FROM requests r WHERE r.project_id = p.id) AS request_count '
      'FROM projects p ORDER BY p.sort_key, p.created_at',
      readsFrom: {_db.projects, _db.collections, _db.requests},
    );
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          ProjectSummary(
            _db.projects.map(r.data),
            folders: r.read<int>('folder_count'),
            requests: r.read<int>('request_count'),
          ),
      ],
    );
  }

  Future<Project?> get(String id) => (_db.select(_db.projects)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<String> create(String name) async {
    final last =
        await (_db.select(_db.projects)
              ..orderBy([(t) => OrderingTerm.desc(t.sortKey)])
              ..limit(1))
            .getSingleOrNull();
    final id = newId();
    final now = _now();
    await _db
        .into(_db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: name,
            sortKey: Value(SortKeys.between(last?.sortKey, null)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> rename(String id, String name) => (_db.update(
    _db.projects,
  )..where((t) => t.id.equals(id))).write(ProjectsCompanion(name: Value(name), updatedAt: Value(_now())));

  /// Deletes the project with its folders, requests and tags. Refuses to
  /// delete the last project. Returns the ids of the deleted requests.
  Future<Set<String>> delete(String id) => _db.transaction(() async {
    final count = await _db.projects.count().getSingle();
    if (count <= 1) throw StateError('The last project cannot be deleted.');
    final reqs = await (_db.select(_db.requests)..where((t) => t.projectId.equals(id))).get();
    final folders = await (_db.select(_db.collections)..where((t) => t.projectId.equals(id))).get();
    final envs = await (_db.select(_db.environments)..where((t) => t.projectId.equals(id))).get();
    // Variables are keyed by scope id, not foreign keys: remove them here.
    final scopeIds = [id, ...folders.map((f) => f.id), ...envs.map((e) => e.id)];
    final vars = await (_db.select(_db.variables)..where((t) => t.scopeId.isIn(scopeIds))).get();
    await (_db.delete(_db.variables)..where((t) => t.scopeId.isIn(scopeIds))).go();
    await (_db.delete(_db.projects)..where((t) => t.id.equals(id))).go();
    await _secrets.deleteAll([
      for (final v in vars) SecretStore.variableKey(v.id),
      for (final r in reqs) SecretStore.requestKey(r.id),
    ]);
    return {for (final r in reqs) r.id};
  });
}

/// A deleted request, kept so the delete can be undone.
class DeletedRequest {
  const DeletedRequest(this.row, this.tags, [this.secrets]);

  final Request row;
  final List<String> tags;

  /// The request's keychain entry, put back on undo.
  final String? secrets;
}

/// Folders and saved requests within projects.
class WorkspaceRepository {
  factory WorkspaceRepository(AppDatabase db, [SecretStore? secrets]) =>
      WorkspaceRepository._(db, secrets ?? SecretStore.memory());

  WorkspaceRepository._(this._db, SecretStore store) : _store = store, _secrets = RequestSecrets(store);

  final AppDatabase _db;
  final SecretStore _store;
  final RequestSecrets _secrets;

  /// Returns the id of the first project, creating "My workspace" if none.
  Future<String> ensureDefaultProject() async {
    final existing =
        await (_db.select(_db.projects)
              ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing.id;
    final id = newId();
    final now = _now();
    await _db
        .into(_db.projects)
        .insert(ProjectsCompanion.insert(id: id, name: 'My workspace', createdAt: now, updatedAt: now));
    return id;
  }

  Stream<WorkspaceTree> watchTree(String projectId) {
    final collections = _db.select(_db.collections)
      ..where((t) => t.projectId.equals(projectId))
      ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.name)]);
    final requests = _db.select(_db.requests)
      ..where((t) => t.projectId.equals(projectId))
      ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.createdAt)]);
    // One trigger for changes to either table; both are read fresh each time.
    return _db
        .customSelect('SELECT 1', readsFrom: {_db.collections, _db.requests})
        .watch()
        .asyncMap((_) async => _buildTree(projectId, await collections.get(), await requests.get()));
  }

  static WorkspaceTree _buildTree(String projectId, List<Collection> cols, List<Request> reqs) {
    final byParent = <String?, List<Collection>>{};
    for (final c in cols) {
      byParent.putIfAbsent(c.parentId, () => []).add(c);
    }
    final reqsByFolder = <String?, List<Request>>{};
    for (final r in reqs) {
      reqsByFolder.putIfAbsent(r.collectionId, () => []).add(r);
    }
    List<FolderNode> build(String? parent, Set<String> seen) => [
      for (final c in byParent[parent] ?? const <Collection>[])
        if (seen.add(c.id)) FolderNode(c, build(c.id, seen), reqsByFolder[c.id] ?? const []),
    ];
    return WorkspaceTree(projectId, build(null, {}), reqsByFolder[null] ?? const []);
  }

  // ---- ordering helpers ----

  Future<List<Collection>> _folderSiblings(String projectId, String? parentId) =>
      (_db.select(_db.collections)
            ..where(
              (t) =>
                  t.projectId.equals(projectId) &
                  (parentId == null ? t.parentId.isNull() : t.parentId.equals(parentId)),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.name)]))
          .get();

  Future<List<Request>> _requestSiblings(String projectId, String? collectionId) =>
      (_db.select(_db.requests)
            ..where(
              (t) =>
                  t.projectId.equals(projectId) &
                  (collectionId == null ? t.collectionId.isNull() : t.collectionId.equals(collectionId)),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  /// A key that places an item at [index] among [keys] (which exclude the item
  /// itself). Null index means the end. Equal neighbouring keys (rows from
  /// schema v1 all have 'm') are spread out first via [respread].
  static Future<String> _keyAt(List<String> keys, int? index, Future<List<String>> Function() respread) async {
    var ks = keys;
    for (var i = 1; i < ks.length; i++) {
      if (ks[i - 1].compareTo(ks[i]) >= 0) {
        ks = await respread();
        break;
      }
    }
    final at = (index ?? ks.length).clamp(0, ks.length);
    return SortKeys.between(at == 0 ? null : ks[at - 1], at == ks.length ? null : ks[at]);
  }

  /// Rewrites the keys of folder siblings in their current order.
  Future<List<String>> _respreadFolders(List<Collection> siblings) async {
    final keys = SortKeys.sequence(siblings.length);
    for (var i = 0; i < siblings.length; i++) {
      await (_db.update(
        _db.collections,
      )..where((t) => t.id.equals(siblings[i].id))).write(CollectionsCompanion(sortKey: Value(keys[i])));
    }
    return keys;
  }

  Future<List<String>> _respreadRequests(List<Request> siblings) async {
    final keys = SortKeys.sequence(siblings.length);
    for (var i = 0; i < siblings.length; i++) {
      await (_db.update(
        _db.requests,
      )..where((t) => t.id.equals(siblings[i].id))).write(RequestsCompanion(sortKey: Value(keys[i])));
    }
    return keys;
  }

  Future<String> _folderKey(String projectId, String? parentId, int? index, {String? excluding}) async {
    final sibs = (await _folderSiblings(projectId, parentId)).where((c) => c.id != excluding).toList();
    return _keyAt([for (final c in sibs) c.sortKey], index, () => _respreadFolders(sibs));
  }

  Future<String> _requestKey(String projectId, String? collectionId, int? index, {String? excluding}) async {
    final sibs = (await _requestSiblings(projectId, collectionId)).where((r) => r.id != excluding).toList();
    return _keyAt([for (final r in sibs) r.sortKey], index, () => _respreadRequests(sibs));
  }

  // ---- folders ----

  Future<Collection?> folder(String id) =>
      (_db.select(_db.collections)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Creates a folder at [index] among its siblings (default: last).
  Future<String> createFolder(String projectId, String name, {String? parentId, int? index}) =>
      _db.transaction(() async {
        final id = newId();
        final now = _now();
        await _db
            .into(_db.collections)
            .insert(
              CollectionsCompanion.insert(
                id: id,
                projectId: projectId,
                parentId: Value(parentId),
                name: name,
                sortKey: Value(await _folderKey(projectId, parentId, index)),
                createdAt: now,
                updatedAt: now,
              ),
            );
        return id;
      });

  Future<void> renameFolder(String id, String name) => (_db.update(
    _db.collections,
  )..where((t) => t.id.equals(id))).write(CollectionsCompanion(name: Value(name), updatedAt: Value(_now())));

  /// Deletes a folder with everything inside. Returns the ids of the requests
  /// that went with it, so their open tabs can be detached.
  Future<Set<String>> deleteFolder(String id) => _db.transaction(() async {
    final ids = await _subtree(id);
    final reqs = await (_db.select(_db.requests)..where((t) => t.collectionId.isIn(ids))).get();
    final vars = await (_db.select(
      _db.variables,
    )..where((t) => t.scope.equals('collection') & t.scopeId.isIn(ids))).get();
    await (_db.delete(_db.variables)..where((t) => t.scope.equals('collection') & t.scopeId.isIn(ids))).go();
    await (_db.delete(_db.collections)..where((t) => t.id.equals(id))).go();
    await _store.deleteAll([
      for (final v in vars) SecretStore.variableKey(v.id),
      for (final r in reqs) SecretStore.requestKey(r.id),
    ]);
    return {for (final r in reqs) r.id};
  });

  /// Ids of [id] and every folder below it.
  Future<Set<String>> _subtree(String id) async {
    final out = <String>{id};
    var frontier = [id];
    while (frontier.isNotEmpty) {
      final kids = await (_db.select(_db.collections)..where((t) => t.parentId.isIn(frontier))).get();
      frontier = [
        for (final k in kids)
          if (out.add(k.id)) k.id,
      ];
    }
    return out;
  }

  /// Whether [folderId] may be moved into [parentId]: not into itself or a
  /// folder below it.
  Future<bool> canMoveFolder(String folderId, String? parentId) async =>
      parentId == null || !(await _subtree(folderId)).contains(parentId);

  /// Moves a folder (with everything inside) to [parentId] in [projectId], at
  /// [index] among the folders there. Throws [ArgumentError] on a cycle.
  Future<void> moveFolder(String id, {required String projectId, String? parentId, int? index}) =>
      _db.transaction(() async {
        final ids = await _subtree(id);
        if (parentId != null && ids.contains(parentId)) {
          throw ArgumentError('A folder cannot be moved into itself.');
        }
        final key = await _folderKey(projectId, parentId, index, excluding: id);
        await (_db.update(_db.collections)..where((t) => t.id.equals(id))).write(
          CollectionsCompanion(parentId: Value(parentId), sortKey: Value(key), updatedAt: Value(_now())),
        );
        // Moving to another project takes every folder and request inside.
        await (_db.update(
          _db.collections,
        )..where((t) => t.id.isIn(ids))).write(CollectionsCompanion(projectId: Value(projectId)));
        await (_db.update(
          _db.requests,
        )..where((t) => t.collectionId.isIn(ids))).write(RequestsCompanion(projectId: Value(projectId)));
      });

  /// Copies a folder with its subfolders, requests, tags and auth, and puts
  /// the copy right after the original. Returns the copy's id.
  Future<String> duplicateFolder(String id) => _db.transaction(() async {
    final src = await folder(id);
    if (src == null) throw ArgumentError('No folder $id');
    final sibs = await _folderSiblings(src.projectId, src.parentId);
    final at = sibs.indexWhere((c) => c.id == id);
    final key = await _folderKey(src.projectId, src.parentId, at + 1);
    return _copyFolder(src, parentId: src.parentId, name: '${src.name} copy', sortKey: key);
  });

  Future<String> _copyFolder(Collection src, {String? parentId, required String name, required String sortKey}) async {
    final id = newId();
    final now = _now();
    await _db
        .into(_db.collections)
        .insert(
          src.copyWith(id: id, parentId: Value(parentId), name: name, sortKey: sortKey, createdAt: now, updatedAt: now),
        );
    for (final r in await _requestSiblings(src.projectId, src.id)) {
      await _copyRequest(r, collectionId: id, name: r.name, sortKey: r.sortKey);
    }
    for (final f in await _folderSiblings(src.projectId, src.id)) {
      await _copyFolder(f, parentId: id, name: f.name, sortKey: f.sortKey);
    }
    return id;
  }

  // ---- requests ----

  Future<Request?> requestRow(String id) => (_db.select(_db.requests)..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Inserts or updates [spec] as a saved request. A new request goes last in
  /// its folder in [projectId]; an existing one keeps its project and place
  /// unless its folder changed. Tags are cleaned and copied to `request_tags`.
  /// Returns the stored spec.
  Future<RequestSpec> saveRequest(String projectId, RequestSpec spec) => _db.transaction(() async {
    final now = DateTime.now().toUtc();
    final existing = await requestRow(spec.id);
    // The `favorite` column is the source of truth: a save from an older tab
    // copy must not clear a star set since.
    final stored = spec.copyWith(
      updatedAt: now,
      tags: TagRules.clean(spec.tags),
      favorite: existing?.favorite ?? spec.favorite,
    );
    final project = existing?.projectId ?? projectId;
    final key = existing != null && existing.collectionId == stored.collectionId
        ? existing.sortKey
        : await _requestKey(project, stored.collectionId, null, excluding: stored.id);
    await _db
        .into(_db.requests)
        .insertOnConflictUpdate(
          RequestsCompanion.insert(
            id: stored.id,
            projectId: project,
            collectionId: Value(stored.collectionId),
            name: stored.name,
            method: stored.method.label,
            url: stored.url,
            // Secret values go to the keychain, never into this column.
            specJson: await _secrets.strip(SecretStore.requestKey(stored.id), stored),
            favorite: Value(stored.favorite),
            sortKey: Value(key),
            createdAt: stored.createdAt.millisecondsSinceEpoch,
            updatedAt: now.millisecondsSinceEpoch,
          ),
        );
    await _writeTags(stored.id, stored.tags);
    return stored;
  });

  Future<void> _writeTags(String requestId, List<String> tags) async {
    await (_db.delete(_db.requestTags)..where((t) => t.requestId.equals(requestId))).go();
    for (final t in tags) {
      await _db.into(_db.requestTags).insert(RequestTagsCompanion.insert(requestId: requestId, tag: t));
    }
  }

  Future<RequestSpec?> loadRequest(String id) async {
    final row = await requestRow(id);
    return row == null ? null : hydrated(row);
  }

  /// A stored request with its secret values filled in from the keychain.
  RequestSpec hydrated(Request row) => _secrets.hydrate(SecretStore.requestKey(row.id), specOf(row));

  /// Deletes a request and returns what [restoreRequest] needs to undo it.
  Future<DeletedRequest?> deleteRequest(String id) => _db.transaction(() async {
    final row = await requestRow(id);
    if (row == null) return null;
    final tags = await tagsOf(id);
    final secrets = _secrets.raw(SecretStore.requestKey(id));
    await (_db.delete(_db.requests)..where((t) => t.id.equals(id))).go();
    await _secrets.delete(SecretStore.requestKey(id));
    return DeletedRequest(row, tags, secrets);
  });

  /// Puts back a request removed by [deleteRequest]. If its folder or project
  /// is gone too, it goes to the project root (or is dropped with no project).
  Future<void> restoreRequest(DeletedRequest deleted) => _db.transaction(() async {
    var row = deleted.row;
    final project = await (_db.select(_db.projects)..where((t) => t.id.equals(row.projectId))).getSingleOrNull();
    if (project == null) return;
    if (row.collectionId != null && await folder(row.collectionId!) == null) {
      row = row.copyWith(collectionId: const Value(null));
    }
    await _db.into(_db.requests).insertOnConflictUpdate(row);
    await _writeTags(row.id, deleted.tags);
    await _secrets.restore(SecretStore.requestKey(row.id), deleted.secrets);
  });

  Future<void> renameRequest(String id, String name) async {
    final row = await requestRow(id);
    if (row == null) return;
    await saveRequest(row.projectId, specOf(row).copyWith(name: name));
  }

  /// Moves a request to [collectionId] in [projectId], at [index] among the
  /// requests there (default: last).
  Future<void> moveRequest(String id, {required String projectId, String? collectionId, int? index}) =>
      _db.transaction(() async {
        final row = await requestRow(id);
        if (row == null) return;
        final key = await _requestKey(projectId, collectionId, index, excluding: id);
        final spec = specOf(row).copyWith(collectionId: collectionId, clearCollection: collectionId == null);
        await (_db.update(_db.requests)..where((t) => t.id.equals(id))).write(
          RequestsCompanion(
            projectId: Value(projectId),
            collectionId: Value(collectionId),
            sortKey: Value(key),
            specJson: Value(jsonEncode(spec.toJson())),
            updatedAt: Value(_now()),
          ),
        );
      });

  /// Copies a request as "<name> copy" right after the original. Returns the
  /// copy's spec.
  Future<RequestSpec> duplicateRequest(String id) => _db.transaction(() async {
    final row = await requestRow(id);
    if (row == null) throw ArgumentError('No request $id');
    final sibs = await _requestSiblings(row.projectId, row.collectionId);
    final at = sibs.indexWhere((r) => r.id == id);
    final key = await _requestKey(row.projectId, row.collectionId, at + 1);
    final copyId = await _copyRequest(row, collectionId: row.collectionId, name: '${row.name} copy', sortKey: key);
    return (await loadRequest(copyId))!;
  });

  Future<String> _copyRequest(
    Request row, {
    String? collectionId,
    required String name,
    required String sortKey,
  }) async {
    final now = DateTime.now().toUtc();
    final spec = specOf(row).copyWith(
      id: newId(),
      name: name,
      collectionId: collectionId,
      clearCollection: collectionId == null,
      createdAt: now,
      updatedAt: now,
    );
    await _db
        .into(_db.requests)
        .insert(
          row.copyWith(
            id: spec.id,
            name: name,
            collectionId: Value(collectionId),
            specJson: jsonEncode(spec.toJson()),
            sortKey: sortKey,
            createdAt: now.millisecondsSinceEpoch,
            updatedAt: now.millisecondsSinceEpoch,
          ),
        );
    await _writeTags(spec.id, spec.tags);
    await _secrets.copy(SecretStore.requestKey(row.id), SecretStore.requestKey(spec.id));
    return spec.id;
  }

  // ---- tags ----

  Future<List<String>> tagsOf(String requestId) async => [
    for (final r in await (_db.select(_db.requestTags)..where((t) => t.requestId.equals(requestId))).get()) r.tag,
  ];

  /// Replaces a saved request's tags, in the table and in its stored spec.
  Future<List<String>> setTags(String requestId, Iterable<String> tags) => _db.transaction(() async {
    final row = await requestRow(requestId);
    final clean = TagRules.clean(tags);
    if (row == null) return clean;
    final spec = specOf(row).copyWith(tags: clean);
    await (_db.update(
      _db.requests,
    )..where((t) => t.id.equals(requestId))).write(RequestsCompanion(specJson: Value(jsonEncode(spec.toJson()))));
    await _writeTags(requestId, clean);
    return clean;
  });

  /// Every tag used in [projectId] with how many requests carry it, most used
  /// first.
  Stream<List<(String, int)>> watchTagCounts(String projectId) => _db
      .customSelect(
        'SELECT t.tag AS tag, COUNT(*) AS n FROM request_tags t JOIN requests r ON r.id = t.request_id '
        'WHERE r.project_id = ? GROUP BY t.tag ORDER BY n DESC, t.tag',
        variables: [Variable.withString(projectId)],
        readsFrom: {_db.requestTags, _db.requests},
      )
      .watch()
      .map((rows) => [for (final r in rows) (r.read<String>('tag'), r.read<int>('n'))]);

  /// Tags of every request in [projectId], by request id.
  Stream<Map<String, List<String>>> watchTagsByRequest(String projectId) => _db
      .customSelect(
        'SELECT t.request_id AS id, t.tag AS tag FROM request_tags t JOIN requests r ON r.id = t.request_id '
        'WHERE r.project_id = ? ORDER BY t.rowid',
        variables: [Variable.withString(projectId)],
        readsFrom: {_db.requestTags, _db.requests},
      )
      .watch()
      .map((rows) {
        final out = <String, List<String>>{};
        for (final r in rows) {
          out.putIfAbsent(r.read<String>('id'), () => []).add(r.read<String>('tag'));
        }
        return out;
      });

  static RequestSpec specOf(Request row) =>
      RequestSpec.fromJson(_decode(row.specJson)).copyWith(favorite: row.favorite);

  /// Stars or unstars a request.
  Future<void> setFavorite(String id, bool on) =>
      (_db.update(_db.requests)..where((t) => t.id.equals(id))).write(RequestsCompanion(favorite: Value(on)));

  /// Every saved request and folder in every project, for global search.
  Future<SearchIndex> searchIndex() async {
    final projects = {for (final p in await _db.select(_db.projects).get()) p.id: p.name};
    final folders = await _db.select(_db.collections).get();
    final byId = {for (final f in folders) f.id: f};
    String path(String? id) {
      final names = <String>[];
      final seen = <String>{};
      while (id != null && seen.add(id)) {
        final f = byId[id];
        if (f == null) break;
        names.insert(0, f.name);
        id = f.parentId;
      }
      return names.join(' / ');
    }

    final tags = <String, List<String>>{};
    for (final t in await _db.select(_db.requestTags).get()) {
      (tags[t.requestId] ??= []).add(t.tag);
    }
    final requests = await (_db.select(_db.requests)..orderBy([(t) => OrderingTerm.asc(t.sortKey)])).get();
    return SearchIndex(
      requests: [
        for (final r in requests)
          SearchRequest(r, projects[r.projectId] ?? '', path(r.collectionId), tags[r.id] ?? const []),
      ],
      folders: [for (final f in folders) SearchFolder(f, projects[f.projectId] ?? '', path(f.parentId))],
    );
  }

  /// The auth of the nearest folder (from [collectionId] upward) that sets one.
  Future<AuthConfig?> inheritedAuth(String? collectionId) async {
    var id = collectionId;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final row = await folder(id);
      if (row == null) return null;
      if (row.authJson != null) {
        final auth = AuthConfig.fromJson(_decode(row.authJson!));
        if (auth is! InheritAuth) return auth;
      }
      id = row.parentId;
    }
    return null;
  }
}

/// Request history.
class HistoryRepository {
  HistoryRepository(this._db, {this.limit = 1000});

  final AppDatabase _db;

  /// Oldest entries beyond this count are removed.
  final int limit;

  Future<void> add(RequestSpec spec, ExecutionOutcome outcome, {String? savedRequestId}) async {
    final (status, error, size) = switch (outcome) {
      ExecutionSuccess(:final response) => (response.statusCode, null, response.bodyBytes),
      ExecutionFailure(:final error) => (null, error.kind.name, null),
    };
    await _db
        .into(_db.historyEntries)
        .insert(
          HistoryEntriesCompanion.insert(
            id: newId(),
            requestId: Value(savedRequestId),
            method: spec.method.label,
            url: spec.url,
            specJson: jsonEncode(spec.toJson()),
            status: Value(status),
            errorKind: Value(error),
            durationMs: outcome.elapsed.inMilliseconds,
            sizeBytes: Value(size),
            createdAt: _now(),
          ),
        );
    await _db.customStatement(
      'DELETE FROM history_entries WHERE id NOT IN '
      '(SELECT id FROM history_entries ORDER BY created_at DESC LIMIT ?)',
      [limit],
    );
  }

  Stream<List<HistoryEntry>> watchRecent({int limit = 200}) =>
      (_db.select(_db.historyEntries)
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
            ..limit(limit))
          .watch();

  Future<void> clear() => _db.delete(_db.historyEntries).go();

  Future<void> remove(String id) => (_db.delete(_db.historyEntries)..where((t) => t.id.equals(id))).go();

  static RequestSpec specOf(HistoryEntry row) => RequestSpec.fromJson(_decode(row.specJson));
}

/// A tab as stored between launches.
class StoredTab {
  const StoredTab(this.id, this.spec, this.savedRequestId, {this.active = false});

  final String id;
  final RequestSpec spec;
  final String? savedRequestId;
  final bool active;
}

class TabsRepository {
  TabsRepository(this._db, [SecretStore? secrets]) : _secrets = RequestSecrets(secrets ?? SecretStore.memory());

  final AppDatabase _db;
  final RequestSecrets _secrets;

  Future<List<StoredTab>> load() async {
    final rows = await (_db.select(_db.openTabs)..orderBy([(t) => OrderingTerm.asc(t.position)])).get();
    final out = <StoredTab>[];
    for (final r in rows) {
      try {
        final spec = _secrets.hydrate(SecretStore.tabKey(r.id), RequestSpec.fromJson(_decode(r.specJson)));
        out.add(StoredTab(r.id, spec, r.savedRequestId, active: r.active));
      } on Object {
        // A corrupt row is dropped rather than blocking startup.
      }
    }
    return out;
  }

  Future<void> save(List<StoredTab> tabs) => _db.transaction(() async {
    final before = await _db.select(_db.openTabs).get();
    final keep = {for (final t in tabs) t.id};
    for (final b in before) {
      if (!keep.contains(b.id)) await _secrets.delete(SecretStore.tabKey(b.id));
    }
    await _db.delete(_db.openTabs).go();
    for (var i = 0; i < tabs.length; i++) {
      final t = tabs[i];
      await _db
          .into(_db.openTabs)
          .insert(
            OpenTabsCompanion.insert(
              id: t.id,
              position: i,
              specJson: await _secrets.strip(SecretStore.tabKey(t.id), t.spec),
              savedRequestId: Value(t.savedRequestId),
              active: Value(t.active),
            ),
          );
    }
  });
}
