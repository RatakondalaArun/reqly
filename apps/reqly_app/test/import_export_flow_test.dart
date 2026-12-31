import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/features/import_export/import_dialog.dart';
import 'package:reqly_app/platform/files.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

String fixture(String name) => File('../../packages/reqly_core/test/fixtures/$name').readAsStringSync();

class FakeFiles implements FileAccess {
  PickedFile? next;
  String? savePath = '/tmp/out.json';
  final Map<String, String> written = {};

  @override
  Future<PickedFile?> pickImportFile() async => next;

  @override
  Future<String?> saveLocation(String suggestedName) async => savePath == null ? null : '$savePath:$suggestedName';

  @override
  Future<void> writeText(String path, String text) async => written[path] = text;
}

void main() {
  late AppDatabase db;
  late WorkspaceRepository repo;
  late EnvironmentRepository envs;
  late SecretStore secrets;
  late FakeFiles files;
  late String project;

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    files = FakeFiles();
    final container = await tester.runAsync(() async {
      secrets = SecretStore.memory();
      await secrets.load();
      repo = WorkspaceRepository(db, secrets);
      envs = EnvironmentRepository(db, secrets);
      project = await repo.ensureDefaultProject();
      final dev = await envs.createEnvironment(project, 'Dev');
      await envs.saveVariables(VarScope.environment, dev, [
        Variable(key: 'token', value: 'dev-secret-123456', secret: true),
      ]);
      return testContainer(
        db,
        FakeExecutor(),
        secrets: secrets,
        overrides: [
          fileAccessProvider.overrideWithValue(files),
          importParserProvider.overrideWithValue((text, grouping) async => importText(text, grouping: grouping)),
        ],
      );
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await settle(tester);
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  Finder inDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);

  Future<void> openImport(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
    expect(inDialog(find.text('Import')), findsWidgets);
  }

  testWidgets('cURL tab: password moves to a secret variable, opens a tab, nothing is sent', (tester) async {
    final container = await pumpApp(tester);
    await openImport(tester);
    await tester.tap(inDialog(find.text('cURL')));
    await settle(tester);
    await tester.enterText(
      inDialog(find.byType(TextField)),
      'curl -X POST https://api.acme.dev/login -H "Content-Type: application/json" '
      '--data \'{"email": "a@b.c", "password": "hunter2"}\'',
    );
    await settle(tester);
    expect(inDialog(find.textContaining('{{login_password}}')), findsOneWidget);
    await tester.tap(inDialog(find.text('Open in new tab')));
    await settle(tester);
    final tab = container.read(tabsProvider).active!;
    final body = (tab.spec.body as JsonBody).text;
    expect(body, contains('{{login_password}}'));
    expect(body, isNot(contains('hunter2')));
    expect(tab.spec.variables.single.secret, isTrue);
    expect(tab.spec.variables.single.value, 'hunter2');
  });

  testWidgets('File tab: Postman collection into a new project, report, toast', (tester) async {
    final container = await pumpApp(tester);
    final text = fixture('postman_v21.json');
    files.next = PickedFile('acme.postman_collection.json', text.length, () async => text);
    await openImport(tester);
    await tester.tap(inDialog(find.text('Choose a file…')));
    await settle(tester);
    expect(inDialog(find.textContaining('Postman Collection v2.1 · 6 requests')), findsOneWidget);
    expect(inDialog(find.text('unsupported, set to No auth')), findsOneWidget);
    expect(inDialog(find.text('kept, not run')), findsOneWidget);
    expect(inDialog(find.bySemanticsLabel(RegExp('^Into project: New project: Acme API'))), findsOneWidget);
    await tester.tap(inDialog(find.text('Import 6 requests')));
    await settle(tester);
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining('Imported 6 requests into Acme API'), findsOneWidget);
    final newProject = container.read(projectIdProvider);
    expect(newProject, isNot(project));
    final tree = await db0(tester, () => repo.watchTree(newProject).first);
    expect(tree.folders.single.collection.name, 'Acme API');
    expect(find.text('Acme API'), findsWidgets);

    await tester.tap(find.text('Show report'));
    await settle(tester);
    expect(inDialog(find.textContaining('Import report')), findsOneWidget);
  });

  testWidgets('File tab: errors are shown and nothing is written', (tester) async {
    await pumpApp(tester);
    files.next = PickedFile('bad.json', 10, () async => '{"swagger": "2.0"}');
    await openImport(tester);
    await tester.tap(inDialog(find.text('Choose a file…')));
    await settle(tester);
    expect(inDialog(find.textContaining('Swagger 2.0')), findsOneWidget);
    expect(tester.widget<RqButton>(inDialog(find.widgetWithText(RqButton, 'Import'))).onPressed, isNull);
  });

  testWidgets('Export project: secrets off by default; on asks for confirmation', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Project: ')).first);
    await settle(tester);
    await tester.tap(find.text('Export project…'));
    await settle(tester);
    expect(inDialog(find.textContaining('1 secret variables are exported empty')), findsOneWidget);
    await tester.tap(inDialog(find.text('Export…')));
    await settle(tester);
    final plain = files.written.values.single;
    expect(files.written.keys.single, endsWith('.reqly.json'));
    expect(plain, isNot(contains('dev-secret-123456')));
    expect(importText(plain).environments.single.variables.single.secret, isTrue);

    files.written.clear();
    await tester.tap(find.bySemanticsLabel(RegExp('^Project: ')).first);
    await settle(tester);
    await tester.tap(find.text('Export project…'));
    await settle(tester);
    await tester.tap(inDialog(find.byType(Switch)));
    await settle(tester);
    expect(find.text('Include secret values?'), findsOneWidget);
    await tester.tap(find.text('Include secrets'));
    await settle(tester);
    await tester.tap(inDialog(find.text('Export…')));
    await settle(tester);
    expect(files.written.values.single, contains('dev-secret-123456'));
  });
}
