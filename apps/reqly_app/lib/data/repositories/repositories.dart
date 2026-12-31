import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:reqly_core/reqly_core.dart';

import '../db/database.dart';

int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

Map<String, Object?> _decode(String json) => (jsonDecode(json) as Map).cast<String, Object?>();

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

  Iterable<Request> get allRequests sync* {
    yield* rootRequests;
    Iterable<Request> walk(List<FolderNode> nodes) sync* {
      for (final n in nodes) {
        yield* n.requests;
        yield* walk(n.folders);
      }
    }

    yield* walk(folders);
  }
}

/// Projects, folders and saved requests.
class WorkspaceRepository {
  WorkspaceRepository(this._db);

  final AppDatabase _db;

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
    final collections =
        (_db.select(_db.collections)
              ..where((t) => t.projectId.equals(projectId))
              ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.name)]))
            .watch();
    return collections.asyncExpand((cols) {
      final requests =
          (_db.select(_db.requests)
                ..where((t) => t.projectId.equals(projectId))
                ..orderBy([(t) => OrderingTerm.asc(t.sortKey), (t) => OrderingTerm.asc(t.createdAt)]))
              .watch();
      return requests.map((reqs) => _buildTree(projectId, cols, reqs));
    });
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

  Future<String> createFolder(String projectId, String name, {String? parentId}) async {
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
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> renameFolder(String id, String name) => (_db.update(
    _db.collections,
  )..where((t) => t.id.equals(id))).write(CollectionsCompanion(name: Value(name), updatedAt: Value(_now())));

  Future<void> deleteFolder(String id) => (_db.delete(_db.collections)..where((t) => t.id.equals(id))).go();

  /// Inserts or updates [spec] as a saved request. Returns the stored spec.
  Future<RequestSpec> saveRequest(String projectId, RequestSpec spec) async {
    final now = DateTime.now().toUtc();
    final stored = spec.copyWith(updatedAt: now);
    await _db
        .into(_db.requests)
        .insertOnConflictUpdate(
          RequestsCompanion.insert(
            id: stored.id,
            projectId: projectId,
            collectionId: Value(stored.collectionId),
            name: stored.name,
            method: stored.method.label,
            url: stored.url,
            // Request-local secret values stay in the spec: they were typed into
            // this request. Environment secrets never reach the spec.
            specJson: jsonEncode(stored.toJson(includeSecrets: true)),
            favorite: Value(stored.favorite),
            createdAt: stored.createdAt.millisecondsSinceEpoch,
            updatedAt: now.millisecondsSinceEpoch,
          ),
        );
    return stored;
  }

  Future<RequestSpec?> loadRequest(String id) async {
    final row = await (_db.select(_db.requests)..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : specOf(row);
  }

  Future<void> deleteRequest(String id) => (_db.delete(_db.requests)..where((t) => t.id.equals(id))).go();

  Future<void> renameRequest(String id, String name) async {
    final spec = await loadRequest(id);
    if (spec == null) return;
    final row = await (_db.select(_db.requests)..where((t) => t.id.equals(id))).getSingle();
    await saveRequest(row.projectId, spec.copyWith(name: name));
  }

  static RequestSpec specOf(Request row) => RequestSpec.fromJson(_decode(row.specJson));

  /// The auth of the nearest folder (from [collectionId] upward) that sets one.
  Future<AuthConfig?> inheritedAuth(String? collectionId) async {
    var id = collectionId;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final row = await (_db.select(_db.collections)..where((t) => t.id.equals(id!))).getSingleOrNull();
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
  TabsRepository(this._db);

  final AppDatabase _db;

  Future<List<StoredTab>> load() async {
    final rows = await (_db.select(_db.openTabs)..orderBy([(t) => OrderingTerm.asc(t.position)])).get();
    final out = <StoredTab>[];
    for (final r in rows) {
      try {
        out.add(StoredTab(r.id, RequestSpec.fromJson(_decode(r.specJson)), r.savedRequestId, active: r.active));
      } on Object {
        // A corrupt row is dropped rather than blocking startup.
      }
    }
    return out;
  }

  Future<void> save(List<StoredTab> tabs) => _db.transaction(() async {
    await _db.delete(_db.openTabs).go();
    for (var i = 0; i < tabs.length; i++) {
      final t = tabs[i];
      await _db
          .into(_db.openTabs)
          .insert(
            OpenTabsCompanion.insert(
              id: t.id,
              position: i,
              specJson: jsonEncode(t.spec.toJson(includeSecrets: true)),
              savedRequestId: Value(t.savedRequestId),
              active: Value(t.active),
            ),
          );
    }
  });
}
