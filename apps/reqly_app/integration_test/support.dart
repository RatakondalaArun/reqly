import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';

/// The real app on a temporary database file, an in-memory secret store and
/// the real HTTP executor.
class TestApp {
  TestApp._(this.container, this.db, this.dir);

  final ProviderContainer container;
  final AppDatabase db;
  final Directory dir;

  String get projectId => container.read(projectIdProvider);
  WorkspaceRepository get workspace => container.read(workspaceRepositoryProvider);

  static Future<TestApp> start(WidgetTester tester, {List<Override> overrides = const []}) async {
    final dir = await Directory.systemTemp.createTemp('reqly_it');
    final db = AppDatabase(NativeDatabase(File('${dir.path}/reqly.sqlite')));
    final projectId = await WorkspaceRepository(db).ensureDefaultProject();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        projectIdProvider.overrideWith(() => ActiveProjectController(projectId)),
        secretStoreProvider.overrideWithValue(SecretStore.memory()),
        tabsProvider.overrideWith(() => TabsController(const [])),
        ...overrides,
      ],
    );
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const ReqlyApp()));
    await tester.pumpAndSettle();
    return TestApp._(container, db, dir);
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await db.close();
    await dir.delete(recursive: true);
  }
}

/// Pumps frames until [finder] matches or [timeout] passes.
Future<void> pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 16));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}
