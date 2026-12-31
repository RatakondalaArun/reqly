import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'features/environments/environments_page.dart';
import 'features/settings/settings_page.dart';
import 'features/shell/workspace_page.dart';
import 'state/providers.dart';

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
    builder: (context, child) => RqToaster(child: child ?? const SizedBox.shrink()),
  );
}
