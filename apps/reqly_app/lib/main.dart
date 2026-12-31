import 'dart:ui';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/db/database.dart';
import 'data/repositories/repositories.dart';
import 'data/secrets/secret_store.dart';
import 'data/settings/app_prefs.dart';
import 'platform/native_titlebar.dart';
import 'state/providers.dart';
import 'state/tabs_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final titlebar = setUpNativeTitlebar();

  final db = AppDatabase(
    driftDatabase(
      name: 'reqly',
      native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
    ),
  );
  final fallbackProject = await WorkspaceRepository(db).ensureDefaultProject();
  final storedProject = await SettingsRepository(db).get(ActiveProjectController.settingKey);
  final projectId = storedProject != null && await ProjectRepository(db).get(storedProject) != null
      ? storedProject
      : fallbackProject;
  final theme = ThemeModeController.parse(await SettingsRepository(db).get(ThemeModeController.settingKey));
  final prefs = AppPrefs.parse(await SettingsRepository(db).get(AppPrefs.settingKey));
  final activeEnv = await SettingsRepository(db).get(ActiveEnvironmentController.settingKey(projectId));

  // Read secret values once, before tabs are restored, so restored tabs get
  // theirs back. If the keychain is slow or refuses, the app starts without
  // them and shows a banner.
  final secrets = SecretStore(KeychainBackend());
  await secrets.load().timeout(const Duration(seconds: 8), onTimeout: () {});
  final restored = await TabsRepository(db, secrets).load();

  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      projectIdProvider.overrideWith(() => ActiveProjectController(projectId)),
      themeModeProvider.overrideWith(() => ThemeModeController(theme)),
      prefsProvider.overrideWith(() => PrefsController(prefs)),
      secretStoreProvider.overrideWithValue(secrets),
      activeEnvironmentIdProvider.overrideWith(() => ActiveEnvironmentController({projectId: activeEnv})),
      tabsProvider.overrideWith(() => TabsController(restored)),
      nativeTitlebarProvider.overrideWith(() => NativeTitlebarController(titlebar)),
    ],
  );
  if (titlebar != null) watchFullscreen(container);

  // Save open tabs when the window closes.
  AppLifecycleListener(
    onExitRequested: () async {
      await container.read(tabsProvider.notifier).flush();
      return AppExitResponse.exit;
    },
  );

  runApp(UncontrolledProviderScope(container: container, child: const ReqlyApp()));
}
