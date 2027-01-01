import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';

import '../data/body_files.dart';
import '../data/db/database.dart';
import '../data/repositories/environment_repository.dart';
import '../data/repositories/repositories.dart';
import '../data/repositories/transfer_repository.dart';
import '../data/secrets/secret_store.dart';
import '../data/settings/app_prefs.dart';

/// Overridden in `main` with the opened database.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

/// The active project. Overridden in `main` with the stored choice.
final projectIdProvider = NotifierProvider<ActiveProjectController, String>(
  () => throw UnimplementedError('projectIdProvider must be overridden'),
);

class ActiveProjectController extends Notifier<String> {
  ActiveProjectController(this._initial);

  final String _initial;

  static const settingKey = 'active_project';

  @override
  String build() => _initial;

  Future<void> set(String id) async {
    if (id == state) return;
    state = id;
    await ref.read(settingsRepositoryProvider).set(settingKey, id);
  }
}

/// Secret values. Overridden in `main` with the loaded keychain store.
final secretStoreProvider = Provider<SecretStore>((ref) => SecretStore.memory());

/// Bumps on every secret change and tells whether the keychain is usable.
class SecretStatusController extends Notifier<({int revision, bool available})> {
  @override
  ({int revision, bool available}) build() {
    final store = ref.watch(secretStoreProvider);
    void bump() => state = (revision: state.revision + 1, available: store.available);
    store.addListener(bump);
    ref.onDispose(() => store.removeListener(bump));
    return (revision: 0, available: store.available);
  }

  Future<void> retry() => ref.read(secretStoreProvider).load();
}

/// How many secret variables have no value in the keychain, counted at
/// launch. More than zero means the keychain lost them: on Windows the
/// encrypted file is deleted when it cannot be decrypted (a new user profile
/// or machine); elsewhere the keychain was reset. Zero once dismissed.
class LostSecretsController extends Notifier<int> {
  LostSecretsController([this._initial = 0]);

  final int _initial;

  @override
  int build() => _initial;

  void dismiss() => state = 0;
}

final lostSecretsProvider = NotifierProvider<LostSecretsController, int>(LostSecretsController.new);

/// Counts secret variables whose value is missing from [secrets]. Zero when
/// the keychain could not be read at all: the other banner covers that.
Future<int> countLostSecrets(AppDatabase db, SecretStore secrets) async {
  if (!secrets.ready) return 0;
  final rows = await (db.select(db.variables)..where((v) => v.secret.equals(true))).get();
  return rows.where((v) => secrets.peek(SecretStore.variableKey(v.id)) == null).length;
}

final secretStatusProvider = NotifierProvider<SecretStatusController, ({int revision, bool available})>(
  SecretStatusController.new,
);

final settingsRepositoryProvider = Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));
final workspaceRepositoryProvider = Provider(
  (ref) => WorkspaceRepository(ref.watch(databaseProvider), ref.watch(secretStoreProvider)),
);
final historyRepositoryProvider = Provider((ref) => HistoryRepository(ref.watch(databaseProvider)));
final tabsRepositoryProvider = Provider(
  (ref) => TabsRepository(ref.watch(databaseProvider), ref.watch(secretStoreProvider)),
);
final projectRepositoryProvider = Provider(
  (ref) => ProjectRepository(ref.watch(databaseProvider), ref.watch(secretStoreProvider)),
);
final environmentRepositoryProvider = Provider(
  (ref) => EnvironmentRepository(ref.watch(databaseProvider), ref.watch(secretStoreProvider)),
);
final transferRepositoryProvider = Provider(
  (ref) => TransferRepository(
    ref.watch(databaseProvider),
    ref.watch(projectRepositoryProvider),
    ref.watch(workspaceRepositoryProvider),
    ref.watch(environmentRepositoryProvider),
  ),
);

final projectsProvider = StreamProvider<List<ProjectSummary>>((ref) => ref.watch(projectRepositoryProvider).watchAll());

/// Tags used in the active project, most used first.
final tagCountsProvider = StreamProvider<List<(String, int)>>(
  (ref) => ref.watch(workspaceRepositoryProvider).watchTagCounts(ref.watch(projectIdProvider)),
);

/// Tags picked in the sidebar filter; requests with any of them are shown.
class TagFilterController extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(projectIdProvider); // a project switch clears the filter
    return const {};
  }

  void toggle(String tag) => state = state.contains(tag) ? ({...state}..remove(tag)) : {...state, tag};

  void clear() => state = const {};
}

final tagFilterProvider = NotifierProvider<TagFilterController, Set<String>>(TagFilterController.new);

/// A folder the tree should open, select and scroll to (from search). The
/// tree clears it once shown.
class RevealFolderController extends Notifier<String?> {
  @override
  String? build() => null;

  void reveal(String folderId) => state = folderId;

  void done() => state = null;
}

final revealFolderProvider = NotifierProvider<RevealFolderController, String?>(RevealFolderController.new);

/// Whether the Favourites section at the top of the tree is open.
class FavouritesOpenController extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

final favouritesOpenProvider = NotifierProvider<FavouritesOpenController, bool>(FavouritesOpenController.new);

final executorProvider = Provider<RequestExecutor>((ref) {
  final dir = ref.read(bodyFilesProvider).dir;
  final executor = IoRequestExecutor(tempDir: dir.existsSync() ? dir : null);
  ref.onDispose(executor.close);
  return executor;
});

/// Preferences from Settings: request defaults, proxy, global shortcut.
class PrefsController extends Notifier<AppPrefs> {
  PrefsController([this._initial = const AppPrefs()]);

  final AppPrefs _initial;

  @override
  AppPrefs build() => _initial;

  Future<void> set(AppPrefs prefs) async {
    if (prefs == state) return;
    state = prefs;
    await ref.read(settingsRepositoryProvider).set(AppPrefs.settingKey, prefs.encode());
  }

  /// Saves the proxy password in the keychain; empty removes it.
  Future<void> setProxyPassword(String password) async {
    final store = ref.read(secretStoreProvider);
    if (password.isEmpty) {
      await store.delete(SecretStore.proxyKey);
    } else {
      await store.write(SecretStore.proxyKey, password);
    }
  }
}

final prefsProvider = NotifierProvider<PrefsController, AppPrefs>(PrefsController.new);

/// Process environment, for the System proxy mode. Replaced in tests.
final processEnvironmentProvider = Provider<Map<String, String>>((ref) => Platform.environment);

/// App-wide request defaults (timeouts, redirects, TLS, proxy).
final defaultSettingsProvider = Provider((ref) {
  ref.watch(secretStatusProvider); // the proxy password may change
  return ref
      .watch(prefsProvider)
      .effective(
        proxyPassword: ref.read(secretStoreProvider).peek(SecretStore.proxyKey),
        environment: ref.watch(processEnvironmentProvider),
      );
});

final workspaceTreeProvider = StreamProvider<WorkspaceTree>(
  (ref) => ref.watch(workspaceRepositoryProvider).watchTree(ref.watch(projectIdProvider)),
);

/// The tree of any project, for pickers that can look into another project.
final projectTreeProvider = StreamProvider.family<WorkspaceTree, String>(
  (ref, projectId) => ref.watch(workspaceRepositoryProvider).watchTree(projectId),
);

/// Tags of every request in the active project, by request id.
final requestTagsProvider = StreamProvider<Map<String, List<String>>>(
  (ref) => ref.watch(workspaceRepositoryProvider).watchTagsByRequest(ref.watch(projectIdProvider)),
);

final historyProvider = StreamProvider<List<HistoryEntry>>((ref) => ref.watch(historyRepositoryProvider).watchRecent());

/// Environments of the active project, in order.
final environmentsProvider = StreamProvider<List<EnvironmentSummary>>(
  (ref) => ref.watch(environmentRepositoryProvider).watchEnvironments(ref.watch(projectIdProvider)),
);

/// The active environment of each project, persisted as `active_env:<projectId>`.
/// The state is the active project's choice (null: no environment).
class ActiveEnvironmentController extends Notifier<String?> {
  ActiveEnvironmentController([Map<String, String?> initial = const {}]) : _known = {...initial};

  final Map<String, String?> _known;

  static String settingKey(String projectId) => 'active_env:$projectId';

  @override
  String? build() {
    final project = ref.watch(projectIdProvider);
    if (_known.containsKey(project)) return _known[project];
    Future.microtask(() async {
      final stored = await ref.read(settingsRepositoryProvider).get(settingKey(project));
      _known[project] = stored;
      if (ref.mounted && ref.read(projectIdProvider) == project) state = stored;
    });
    return null;
  }

  Future<void> set(String? environmentId) async {
    final project = ref.read(projectIdProvider);
    _known[project] = environmentId;
    state = environmentId;
    await ref.read(settingsRepositoryProvider).set(settingKey(project), environmentId ?? '');
  }
}

final activeEnvironmentIdProvider = NotifierProvider<ActiveEnvironmentController, String?>(
  ActiveEnvironmentController.new,
);

/// The active environment, or null when none is chosen or it was deleted.
final activeEnvironmentProvider = Provider<EnvironmentSummary?>((ref) {
  final id = ref.watch(activeEnvironmentIdProvider);
  if (id == null || id.isEmpty) return null;
  final list = ref.watch(environmentsProvider).value ?? const [];
  return list.where((e) => e.environment.id == id).firstOrNull;
});

final globalVariablesProvider = StreamProvider<List<Variable>>(
  (ref) => ref.watch(environmentRepositoryProvider).watchVariables(VarScope.global, ref.watch(projectIdProvider)),
);

final environmentVariablesProvider = StreamProvider.family<List<Variable>, String>(
  (ref, environmentId) => ref.watch(environmentRepositoryProvider).watchVariables(VarScope.environment, environmentId),
);

/// Folder variables of the active project, by folder id.
final folderVariablesProvider = StreamProvider<Map<String, List<Variable>>>(
  (ref) => ref.watch(environmentRepositoryProvider).watchFolderVariables(ref.watch(projectIdProvider)),
);

/// Variables visible to a request in folder `collectionId` (null: top level):
/// Environment > folders, nearest first > Global. Request-local variables are
/// added by the request builder.
final variableChainProvider = Provider.family<VariableScopeChain, String?>((ref, collectionId) {
  ref.watch(secretStatusProvider); // re-read secret values when they change
  final store = ref.read(secretStoreProvider);
  Map<String, String> secretsOf(List<Variable> vars) => {
    for (final v in vars)
      if (v.secret)
        if (store.peek(SecretStore.variableKey(v.id)) case final value?) v.id: value,
  };
  VariableScope scope(ScopeKind kind, List<Variable> vars, String label, String id) =>
      VariableScope.fromVariables(kind, vars, label: label, id: id, secretValues: secretsOf(vars));

  final scopes = <VariableScope>[];
  final env = ref.watch(activeEnvironmentProvider);
  if (env != null) {
    final vars = ref.watch(environmentVariablesProvider(env.environment.id)).value ?? const [];
    scopes.add(scope(ScopeKind.environment, vars, env.environment.name, env.environment.id));
  }
  final byFolder = ref.watch(folderVariablesProvider).value ?? const {};
  if (collectionId != null && byFolder.isNotEmpty) {
    final tree = ref.watch(workspaceTreeProvider).value;
    final folders = {for (final (f, _) in tree?.flatFolders ?? const <(Collection, int)>[]) f.id: f};
    String? id = collectionId;
    final seen = <String>{};
    // Nearest folder first: the chain keeps this order within a kind.
    while (id != null && seen.add(id)) {
      final folder = folders[id];
      if (folder == null) break;
      if (byFolder[id] case final vars?) scopes.add(scope(ScopeKind.collection, vars, folder.name, id));
      id = folder.parentId;
    }
  }
  final globals = ref.watch(globalVariablesProvider).value ?? const [];
  if (globals.isNotEmpty) scopes.add(scope(ScopeKind.global, globals, 'Global', ref.watch(projectIdProvider)));
  return VariableScopeChain(scopes);
});

/// Light, Dark or Auto (follow the OS). Persisted as `theme_mode`.
class ThemeModeController extends Notifier<ThemeMode> {
  ThemeModeController([this._initial = ThemeMode.system]);

  final ThemeMode _initial;

  static const settingKey = 'theme_mode';

  static ThemeMode parse(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  @override
  ThemeMode build() => _initial;

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(settingsRepositoryProvider).set(settingKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'auto',
    });
  }
}

/// Overridden in `main` with the stored value so the first frame is right.
final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

/// Which list the sidebar shows.
enum SidebarView { collections, history }

class SidebarViewController extends Notifier<SidebarView> {
  @override
  SidebarView build() => SidebarView.collections;

  void set(SidebarView v) => state = v;
}

final sidebarViewProvider = NotifierProvider<SidebarViewController, SidebarView>(SidebarViewController.new);
