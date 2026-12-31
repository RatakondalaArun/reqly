import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:reqly_core/reqly_core.dart' as core show Variable;
import 'package:reqly_core/reqly_core.dart' hide Variable;

import '../db/database.dart';
import 'environment_repository.dart';
import 'repositories.dart';

/// Where an import goes: an existing project, or a new one with [newProjectName].
class ImportTarget {
  const ImportTarget.project(String this.projectId) : newProjectName = null;
  const ImportTarget.newProject(String this.newProjectName) : projectId = null;

  final String? projectId;
  final String? newProjectName;
}

class ImportResult {
  const ImportResult({
    required this.projectId,
    required this.folderIds,
    required this.requests,
    required this.environmentIds,
  });

  final String projectId;

  /// The new top-level folders, in order.
  final List<String> folderIds;
  final int requests;
  final List<String> environmentIds;
}

/// Writes an import [Bundle] into the database and reads folders, projects
/// and environments back out as bundles for the exporters. Secret values go
/// through the repositories, so they land in the keychain only.
class TransferRepository {
  TransferRepository(this._db, this._projects, this._workspace, this._environments);

  final AppDatabase _db;
  final ProjectRepository _projects;
  final WorkspaceRepository _workspace;
  final EnvironmentRepository _environments;

  /// Imports [bundle] in one transaction: on any error nothing is kept.
  /// Names that already exist get " (2)", " (3)" and so on.
  Future<ImportResult> apply(Bundle bundle, ImportTarget target) => _db.transaction(() async {
    final projectId = target.projectId ?? await _projects.create(target.newProjectName!);
    // Plain selects, not the watch streams: a stream started inside the
    // transaction can outlive it.
    final topFolders = await (_db.select(
      _db.collections,
    )..where((t) => t.projectId.equals(projectId) & t.parentId.isNull())).get();
    final takenFolders = {for (final f in topFolders) f.name};
    final folderIds = <String>[];
    var requests = 0;

    Future<void> writeRequests(List<RequestSpec> specs, String? folderId) async {
      for (final spec in specs) {
        await _workspace.saveRequest(
          projectId,
          spec.copyWith(collectionId: folderId, clearCollection: folderId == null),
        );
        requests++;
      }
    }

    Future<String> writeFolder(BundleFolder f, String? parentId, String name) async {
      final id = await _workspace.createFolder(projectId, name, parentId: parentId);
      if (f.auth is! InheritAuth) await _environments.setFolderAuth(id, f.auth);
      if (f.variables.isNotEmpty) await _environments.saveVariables(VarScope.collection, id, f.variables);
      final taken = <String>{};
      for (final child in f.folders) {
        await writeFolder(child, id, _unique(child.name, taken));
      }
      await writeRequests(f.requests, id);
      return id;
    }

    for (final f in bundle.folders) {
      folderIds.add(await writeFolder(f, null, _unique(f.name, takenFolders)));
    }
    await writeRequests(bundle.requests, null);

    final existingEnvs = await (_db.select(_db.environments)..where((t) => t.projectId.equals(projectId))).get();
    final takenEnvs = {for (final e in existingEnvs) e.name};
    final envIds = <String>[];
    for (final e in bundle.environments) {
      final id = await _environments.createEnvironment(projectId, _unique(e.name, takenEnvs), color: e.color);
      await _environments.saveVariables(VarScope.environment, id, e.variables);
      envIds.add(id);
    }

    if (bundle.globals.isNotEmpty) {
      // Globals are merged: names the project already has are left alone.
      final current = await _environments.variables(VarScope.global, projectId);
      final have = {for (final v in current) v.key};
      await _environments.saveVariables(VarScope.global, projectId, [
        ...current,
        for (final v in bundle.globals)
          if (!have.contains(v.key)) v,
      ]);
    }
    return ImportResult(projectId: projectId, folderIds: folderIds, requests: requests, environmentIds: envIds);
  });

  /// Returns [name], or "name (2)", "name (3)"… when [taken] has it, and adds
  /// the result to [taken].
  static String _unique(String name, Set<String> taken) {
    var candidate = name;
    for (var n = 2; taken.contains(candidate); n++) {
      candidate = '$name ($n)';
    }
    taken.add(candidate);
    return candidate;
  }

  // ---- export ----

  Future<BundleFolder> _folder(FolderNode node) async => BundleFolder(
    name: node.collection.name,
    auth: node.collection.authJson == null
        ? const InheritAuth()
        : AuthConfig.fromJson((jsonDecode(node.collection.authJson!) as Map).cast<String, Object?>()),
    variables: await _environments.variables(VarScope.collection, node.collection.id),
    folders: [for (final c in node.folders) await _folder(c)],
    requests: [for (final r in node.requests) _workspace.hydrated(r)],
  );

  Future<Bundle> exportFolder(String projectId, String folderId) async {
    final tree = await _workspace.watchTree(projectId).first;
    FolderNode? find(List<FolderNode> nodes) {
      for (final n in nodes) {
        if (n.collection.id == folderId) return n;
        if (find(n.folders) case final hit?) return hit;
      }
      return null;
    }

    final node = find(tree.folders);
    if (node == null) throw StateError('No folder $folderId');
    return Bundle(
      format: BundleFormat.reqly,
      formatLabel: 'Reqly',
      name: node.collection.name,
      folders: [await _folder(node)],
    );
  }

  Future<Bundle> exportProject(String projectId) async {
    final project = await _projects.get(projectId);
    final tree = await _workspace.watchTree(projectId).first;
    final envs = await _environments.watchEnvironments(projectId).first;
    return Bundle(
      format: BundleFormat.reqly,
      formatLabel: 'Reqly',
      name: project?.name ?? 'Project',
      folders: [for (final f in tree.folders) await _folder(f)],
      requests: [for (final r in tree.rootRequests) _workspace.hydrated(r)],
      environments: [for (final e in envs) await exportEnvironment(e.environment.id)],
      globals: await _environments.variables(VarScope.global, projectId),
    );
  }

  Future<BundleEnvironment> exportEnvironment(String environmentId) async {
    final env = await _environments.environment(environmentId);
    return BundleEnvironment(
      name: env?.name ?? 'Environment',
      color: env?.color,
      variables: await _environments.variables(VarScope.environment, environmentId),
    );
  }
}

/// Counts for the Export dialog.
extension BundleCounts on Bundle {
  int get variableCount {
    int inFolder(BundleFolder f) => f.variables.length + f.folders.fold<int>(0, (n, c) => n + inFolder(c));
    return folders.fold<int>(0, (n, f) => n + inFolder(f)) +
        environments.fold<int>(0, (n, e) => n + e.variables.length) +
        globals.length;
  }

  /// Secret variables (any scope, including request-local) in the bundle.
  int get secretCount {
    int vars(List<core.Variable> v) => v.where((x) => x.secret).length;
    int reqs(List<RequestSpec> r) => r.fold<int>(0, (n, s) => n + vars(s.variables));
    int inFolder(BundleFolder f) =>
        vars(f.variables) + reqs(f.requests) + f.folders.fold<int>(0, (n, c) => n + inFolder(c));
    return folders.fold<int>(0, (n, f) => n + inFolder(f)) +
        reqs(requests) +
        environments.fold<int>(0, (n, e) => n + vars(e.variables)) +
        vars(globals);
  }
}
