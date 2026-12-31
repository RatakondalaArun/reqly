import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';

import '../data/db/database.dart';
import '../data/repositories/repositories.dart';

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

final settingsRepositoryProvider = Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));
final workspaceRepositoryProvider = Provider((ref) => WorkspaceRepository(ref.watch(databaseProvider)));
final historyRepositoryProvider = Provider((ref) => HistoryRepository(ref.watch(databaseProvider)));
final tabsRepositoryProvider = Provider((ref) => TabsRepository(ref.watch(databaseProvider)));
final projectRepositoryProvider = Provider((ref) => ProjectRepository(ref.watch(databaseProvider)));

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

final executorProvider = Provider<RequestExecutor>((ref) {
  final executor = IoRequestExecutor();
  ref.onDispose(executor.close);
  return executor;
});

/// App-wide request defaults (timeouts, redirects, TLS).
final defaultSettingsProvider = Provider((ref) => const EffectiveSettings());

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

/// Variables visible to every request. Environments arrive in Phase 3; until
/// then only dynamic values and request-local variables resolve.
final variableChainProvider = Provider<VariableScopeChain>((ref) => VariableScopeChain.empty);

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
