/// Start-up: the launch screen, and the work it waits for.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'app.dart';
import 'data/body_files.dart';
import 'data/db/database.dart';
import 'data/repositories/repositories.dart';
import 'data/secrets/secret_store.dart';
import 'data/settings/app_prefs.dart';
import 'platform/bench.dart';
import 'platform/native_titlebar.dart';
import 'state/layout_controller.dart';
import 'state/providers.dart';
import 'state/tabs_controller.dart';

/// What start-up is doing, for the launch screen.
enum BootStep { workspace, keychain, tabs }

/// Start-up's progress, and the launch screen's way to skip the keychain wait.
class BootProgress {
  final step = ValueNotifier(BootStep.workspace);
  final _skip = Completer<void>();

  /// Completes when the person chooses to start without secret values.
  Future<void> get skipped => _skip.future;

  void skipSecrets() {
    if (!_skip.isCompleted) _skip.complete();
  }
}

/// Opens the database, reads settings, secret values and open tabs, and
/// returns the app's provider container.
Future<ProviderContainer> startApp(BootProgress progress, NativeTitlebar? titlebar) async {
  final db = AppDatabase(
    driftDatabase(
      name: Bench.databaseName,
      native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
    ),
  );
  progress.step.value = BootStep.workspace;
  final fallbackProject = await WorkspaceRepository(db).ensureDefaultProject();
  await Bench.seedIfNeeded(db, fallbackProject);
  final storedProject = await SettingsRepository(db).get(ActiveProjectController.settingKey);
  final projectId = storedProject != null && await ProjectRepository(db).get(storedProject) != null
      ? storedProject
      : fallbackProject;
  final theme = ThemeModeController.parse(await SettingsRepository(db).get(ThemeModeController.settingKey));
  final prefs = AppPrefs.parse(await SettingsRepository(db).get(AppPrefs.settingKey));
  final layout = WindowLayout.parse(await SettingsRepository(db).get(WindowLayout.settingKey));
  final activeEnv = await SettingsRepository(db).get(ActiveEnvironmentController.settingKey(projectId));

  // Read secret values once, before tabs are restored, so restored tabs get
  // theirs back. If the keychain is slow or refuses, the app starts without
  // them and shows a banner.
  final secrets = Bench.enabled ? SecretStore.memory() : SecretStore(KeychainBackend());
  progress.step.value = BootStep.keychain;
  await Future.any([secrets.load().timeout(const Duration(seconds: 8), onTimeout: () {}), progress.skipped]);
  progress.step.value = BootStep.tabs;
  final restored = await TabsRepository(db, secrets).load();
  final lostSecrets = await countLostSecrets(db, secrets);

  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      projectIdProvider.overrideWith(() => ActiveProjectController(projectId)),
      themeModeProvider.overrideWith(() => ThemeModeController(theme)),
      prefsProvider.overrideWith(() => PrefsController(prefs)),
      windowLayoutProvider.overrideWith(() => WindowLayoutController(layout)),
      secretStoreProvider.overrideWithValue(secrets),
      activeEnvironmentIdProvider.overrideWith(() => ActiveEnvironmentController({projectId: activeEnv})),
      tabsProvider.overrideWith(() => TabsController(restored)),
      nativeTitlebarProvider.overrideWith(() => NativeTitlebarController(titlebar)),
      lostSecretsProvider.overrideWith(() => LostSecretsController(lostSecrets)),
    ],
  );
  if (titlebar != null) watchFullscreen(container);
  // Spilled response files left by sessions that did not exit cleanly.
  unawaited(container.read(bodyFilesProvider).cleanOld());

  // Save open tabs when the window closes.
  AppLifecycleListener(
    onExitRequested: () async {
      await container.read(tabsProvider.notifier).flush();
      container.read(bodyFilesProvider).deleteAll();
      return AppExitResponse.exit;
    },
  );

  return container;
}

/// Shows the launch screen until [start] finishes, then the app. A fast start
/// shows only the background; the logo comes after [logoAfter], what it is
/// waiting for after [statusAfter], and a way past the keychain after
/// [skipAfter]. A failure shows what happened and what to do.
class ReqlyBoot extends StatefulWidget {
  const ReqlyBoot({
    super.key,
    required this.start,
    this.logoAfter = const Duration(milliseconds: 400),
    this.statusAfter = const Duration(milliseconds: 1500),
    this.skipAfter = const Duration(seconds: 4),
  });

  final Future<ProviderContainer> Function(BootProgress progress) start;
  final Duration logoAfter;
  final Duration statusAfter;
  final Duration skipAfter;

  @override
  State<ReqlyBoot> createState() => _ReqlyBootState();
}

class _ReqlyBootState extends State<ReqlyBoot> {
  final _progress = BootProgress();
  final _timers = <Timer>[];
  ProviderContainer? _container;
  Object? _error;
  StackTrace? _stack;
  BootStep? _failedAt;
  var _logo = false;
  var _status = false;
  var _skip = false;
  var _copied = false;

  @override
  void initState() {
    super.initState();
    _progress.step.addListener(_changed);
    _timers
      ..add(Timer(widget.logoAfter, () => setState(() => _logo = true)))
      ..add(Timer(widget.statusAfter, () => setState(() => _status = true)))
      ..add(Timer(widget.skipAfter, () => setState(() => _skip = true)));
    _run();
  }

  Future<void> _run() async {
    try {
      final container = await widget.start(_progress);
      if (!mounted) return;
      _stopTimers();
      setState(() => _container = container);
    } on Object catch (e, stack) {
      if (!mounted) return;
      _stopTimers();
      setState(() {
        _error = e;
        _stack = stack;
        _failedAt = _progress.step.value;
      });
    }
  }

  void _changed() => setState(() {});

  void _stopTimers() {
    for (final t in _timers) {
      t.cancel();
    }
  }

  @override
  void dispose() {
    _stopTimers();
    _progress.step.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;
    if (container != null) return UncontrolledProviderScope(container: container, child: const ReqlyApp());
    return MaterialApp(
      title: 'Reqly',
      debugShowCheckedModeBanner: false,
      theme: RqTheme.light(),
      darkTheme: RqTheme.dark(),
      builder: (context, child) {
        RqMotion.reduced = MediaQuery.disableAnimationsOf(context);
        return child!;
      },
      home: _error == null ? _loading() : _failed(),
    );
  }

  Widget _loading() {
    final keychain = _progress.step.value == BootStep.keychain;
    return RqSplash(
      showLogo: _logo,
      status: !_status ? null : (keychain ? 'Waiting for the system keychain…' : 'Opening your workspace…'),
      detail: _status && keychain
          ? 'If a dialog asks for access to the keychain, allow it so open tabs get their secret values back.'
          : null,
      actions: [if (_skip && keychain) RqSplashAction('Start without secrets', _progress.skipSecrets)],
    );
  }

  Widget _failed() {
    final database = _failedAt == BootStep.workspace;
    final details = 'Reqly could not start.\n$_error\n$_stack';
    return RqSplash(
      error: RqSplashError(
        title: database ? 'Reqly could not open its database' : 'Reqly could not start',
        message: database
            ? 'Another copy of Reqly may be using it, or the file is damaged. Quit the other copy and open Reqly '
                  'again, or move the file out of its folder to start with an empty workspace.'
            : 'Open Reqly again. If this keeps happening, copy the details into a bug report.',
        detail: '$_error',
      ),
      actions: [
        if (database) RqSplashAction('Show database folder', _showFolder),
        RqSplashAction(_copied ? 'Copied' : 'Copy details', () async {
          await Clipboard.setData(ClipboardData(text: details));
          if (mounted) setState(() => _copied = true);
        }),
        RqSplashAction('Quit', () => exit(0), primary: true),
      ],
    );
  }

  Future<void> _showFolder() async {
    final dir = (await getApplicationSupportDirectory()).path;
    final opener = Platform.isMacOS
        ? 'open'
        : Platform.isWindows
        ? 'explorer'
        : 'xdg-open';
    await Process.run(opener, [dir]);
  }
}
