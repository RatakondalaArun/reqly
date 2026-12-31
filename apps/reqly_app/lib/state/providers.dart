import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';

import '../data/db/database.dart';
import '../data/repositories/repositories.dart';

/// Overridden in `main` with the opened database.
final databaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

/// Overridden in `main` with the default project's id.
final projectIdProvider = Provider<String>((ref) => throw UnimplementedError('projectIdProvider must be overridden'));

final settingsRepositoryProvider = Provider((ref) => SettingsRepository(ref.watch(databaseProvider)));
final workspaceRepositoryProvider = Provider((ref) => WorkspaceRepository(ref.watch(databaseProvider)));
final historyRepositoryProvider = Provider((ref) => HistoryRepository(ref.watch(databaseProvider)));
final tabsRepositoryProvider = Provider((ref) => TabsRepository(ref.watch(databaseProvider)));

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
