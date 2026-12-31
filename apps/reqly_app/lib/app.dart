import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'features/environments/environments_page.dart';
import 'features/request/request_editor.dart';
import 'features/runner/runner_controller.dart';
import 'features/runner/runner_page.dart';
import 'features/settings/settings_page.dart';
import 'features/shell/workspace_page.dart';
import 'platform/hotkey.dart';
import 'state/providers.dart';
import 'state/tabs_controller.dart';

/// Tabs are app state, not routes; routes are whole screens.
GoRouter buildRouter() => GoRouter(
  routes: [
    GoRoute(
      path: '/',
      pageBuilder: (_, _) => const NoTransitionPage(child: WorkspacePage()),
    ),
    GoRoute(
      path: '/environments',
      pageBuilder: (_, state) => NoTransitionPage(child: EnvironmentsPage(select: state.uri.queryParameters['select'])),
    ),
    GoRoute(
      path: '/runner',
      pageBuilder: (_, state) {
        final q = state.uri.queryParameters;
        final folder = q['folder'];
        return NoTransitionPage(
          child: RunnerPage(
            key: ValueKey(state.uri.toString()),
            target: folder != null ? RunTarget.folder(folder) : RunTarget.project(q['project'] ?? ''),
          ),
        );
      },
    ),
    GoRoute(
      path: '/settings',
      pageBuilder: (_, _) => const NoTransitionPage(child: SettingsPage()),
    ),
  ],
);

class ReqlyApp extends ConsumerStatefulWidget {
  const ReqlyApp({super.key});

  @override
  ConsumerState<ReqlyApp> createState() => _ReqlyAppState();
}

class _ReqlyAppState extends ConsumerState<ReqlyApp> {
  final _router = buildRouter();

  @override
  void initState() {
    super.initState();
    // Quick Request first: the URL field has focus as soon as it is on screen.
    urlFocusNode.requestFocus();
    // Keep the system-wide shortcut in step with Settings.
    ref.listenManual(
      prefsProvider.select((p) => p.hotkeyEnabled ? p.hotkey : null),
      (_, combo) => _applyHotkey(combo),
      fireImmediately: true,
    );
  }

  Future<void> _applyHotkey(String? combo) async {
    final status = ref.read(hotkeyStatusProvider.notifier);
    try {
      await ref.read(hotkeyServiceProvider).apply(combo, _onHotkey);
      status.set(null);
    } on Object catch (e) {
      status.set(
        e is FormatException
            ? e.message
            : 'The system refused this combination. It may be used by another app; try another.',
      );
    }
  }

  Future<void> _onHotkey() async {
    await bringToFront();
    _router.go('/');
    ref.read(tabsProvider.notifier).newTab();
    WidgetsBinding.instance.addPostFrameCallback((_) => urlFocusNode.requestFocus());
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Reqly',
    debugShowCheckedModeBanner: false,
    theme: RqTheme.light(),
    darkTheme: RqTheme.dark(),
    themeMode: ref.watch(themeModeProvider),
    routerConfig: _router,
    builder: (context, child) {
      // Reduce motion (macOS), Show animations off (Windows), GTK animations off (Linux).
      RqMotion.reduced = MediaQuery.disableAnimationsOf(context);
      return RqToaster(child: child ?? const SizedBox.shrink());
    },
  );
}
