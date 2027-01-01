import 'dart:async';
import 'dart:ui';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/body_files.dart';
import 'data/db/database.dart';
import 'data/repositories/repositories.dart';
import 'data/secrets/secret_store.dart';
import 'data/settings/app_prefs.dart';
import 'features/request/request_editor.dart';
import 'platform/bench.dart';
import 'platform/native_titlebar.dart';
import 'state/layout_controller.dart';
import 'state/providers.dart';
import 'state/tabs_controller.dart';

Future<void> main() async {
  Bench.start();
  WidgetsFlutterBinding.ensureInitialized();
  final titlebar = setUpNativeTitlebar();

  final db = AppDatabase(
    driftDatabase(
      name: Bench.databaseName,
      native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
    ),
  );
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
  await secrets.load().timeout(const Duration(seconds: 8), onTimeout: () {});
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

  runApp(UncontrolledProviderScope(container: container, child: const ReqlyApp()));
  Bench.watch(urlFocusNode);
}
