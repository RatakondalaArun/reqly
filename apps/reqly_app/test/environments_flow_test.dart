import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/data/secrets/secret_store.dart';
import 'package:reqly_app/features/request/request_editor.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late WorkspaceRepository repo;
  late EnvironmentRepository envs;
  late FakeExecutor executor;
  late SecretStore secrets;
  late String project;
  late String users;
  late String dev;

  Future<ProviderContainer> pumpApp(WidgetTester tester, {bool keychainFails = false}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    executor = FakeExecutor();
    final container = await tester.runAsync(() async {
      final backend = MemoryBackend()..fail = keychainFails;
      secrets = keychainFails ? SecretStore(backend) : SecretStore.memory();
      await secrets.load();
      repo = WorkspaceRepository(db, secrets);
      envs = EnvironmentRepository(db, secrets);
      project = await repo.ensureDefaultProject();
      users = await repo.createFolder(project, 'Users');
      await repo.saveRequest(project, RequestSpec(name: 'List users', collectionId: users, url: '{{base_url}}/users'));
      dev = await envs.createEnvironment(project, 'Development');
      await envs.createEnvironment(project, 'Staging');
      if (!keychainFails) {
        await envs.saveVariables(VarScope.environment, dev, [
          Variable(key: 'base_url', value: 'http://localhost:8080'),
          Variable(key: 'token', value: 'tok-1234567890', secret: true),
        ]);
      }
      await envs.saveVariables(VarScope.global, project, [Variable(key: 'base_url', value: 'https://api.acme.dev')]);
      return testContainer(db, executor, secrets: secrets);
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await settle(tester);
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(RqTreeRow)).first;

  Future<void> openRequest(WidgetTester tester, String name) async {
    await tester.tap(row(name));
    await settle(tester);
  }

  Future<void> send(WidgetTester tester, ProviderContainer c) async {
    final id = c.read(activeTabProvider)!.id;
    await db0(tester, () => c.read(tabsProvider.notifier).send(id));
    await settle(tester);
  }

  testWidgets('switcher: pick an environment, its values win over globals, choice is saved', (tester) async {
    final c = await pumpApp(tester);
    expect(find.bySemanticsLabel(RegExp('^Environment: No environment')), findsOneWidget);
    await openRequest(tester, 'List users');
    await send(tester, c);
    expect(executor.sent.last.uri.toString(), 'https://api.acme.dev/users');

    await tester.tap(find.bySemanticsLabel(RegExp('^Environment: No environment')));
    await settle(tester);
    expect(find.text('Staging'), findsOneWidget);
    await tester.tap(find.text('Development').last);
    await settle(tester);
    expect(find.bySemanticsLabel(RegExp('^Environment: Development')), findsWidgets);
    await send(tester, c);
    expect(executor.sent.last.uri.toString(), 'http://localhost:8080/users');
    expect(await db0(tester, () => SettingsRepository(db).get('active_env:$project')), dev);

    // ⌘E opens the same menu.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
    await tester.tap(find.text('No environment').last);
    await settle(tester);
    expect(c.read(activeEnvironmentProvider), isNull);
  });

  testWidgets('folder settings: variables and auth apply to requests in the folder', (tester) async {
    final c = await pumpApp(tester);
    await tester.tap(row('Users'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Folder settings…'));
    await settle(tester);
    expect(find.text('Folder settings · Users'), findsOneWidget);

    Finder inDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);
    await tester.tap(inDialog(find.text('Bearer')));
    await settle(tester);
    await tester.enterText(inDialog(find.byType(TextField)).first, '{{token}}');
    await tester.tap(inDialog(find.text('Variables')));
    await settle(tester);
    await tester.enterText(inDialog(find.byType(TextField)).at(0), 'base_url');
    await settle(tester);
    await tester.enterText(inDialog(find.byType(TextField)).at(1), 'http://folder.local');
    await tester.tap(inDialog(find.text('Save')));
    await settle(tester);
    expect(find.text('Folder settings · Users'), findsNothing);

    final vars = await db0(tester, () => envs.variables(VarScope.collection, users));
    expect(vars.single.key, 'base_url');
    expect(await db0(tester, () => envs.folderAuth(users)), const BearerAuth(token: '{{token}}'));

    await c.read(activeEnvironmentIdProvider.notifier).set(dev);
    await settle(tester);
    await openRequest(tester, 'List users');
    await send(tester, c);
    final sent = executor.sent.last;
    // Environment beats folder; the folder's bearer token resolves from the environment secret.
    expect(sent.uri.toString(), 'http://localhost:8080/users');
    expect(sent.headers, contains(('Authorization', 'Bearer tok-1234567890')));

    // The request's Auth tab names the folder.
    await tester.tap(find.text('Auth'));
    await settle(tester);
    expect(find.textContaining('Inherited from folder', findRichText: true), findsOneWidget);
    expect(find.text('Edit folder'), findsOneWidget);
  });

  testWidgets('request Vars tab: request variables win over everything', (tester) async {
    final c = await pumpApp(tester);
    await c.read(activeEnvironmentIdProvider.notifier).set(dev);
    await openRequest(tester, 'List users');
    await tester.tap(find.text('Vars'));
    await settle(tester);
    final editor = find.byType(RqKeyValueEditor);
    await tester.enterText(find.descendant(of: editor, matching: find.byType(TextField)).at(0), 'base_url');
    await settle(tester);
    await tester.enterText(find.descendant(of: editor, matching: find.byType(TextField)).at(1), 'http://mine');
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.variables.single.key, 'base_url');
    await send(tester, c);
    expect(executor.sent.last.uri.toString(), 'http://mine/users');
  });

  testWidgets('URL autocomplete inserts a variable after {{', (tester) async {
    final c = await pumpApp(tester);
    await c.read(activeEnvironmentIdProvider.notifier).set(dev);
    await openRequest(tester, 'List users');
    final url = find.bySemanticsLabel('Request URL');
    await tester.tap(url);
    await settle(tester);
    final field = find.byWidgetPredicate((w) => w is TextField && w.focusNode == urlFocusNode);
    await tester.enterText(field, '{{to');
    await settle(tester);
    expect(find.text('token'), findsOneWidget);
    expect(find.text('•••• 7890'), findsOneWidget, reason: 'secrets are masked in the list');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.url, '{{token}}');
  });

  testWidgets('environments screen: create, add a variable (saved), set active', (tester) async {
    final c = await pumpApp(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await settle(tester);
    expect(find.text('Environments'), findsWidgets);
    expect(find.text('Globals'), findsOneWidget);

    await tester.tap(find.text('New environment'));
    await settle(tester);
    await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), 'Production');
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(find.text('Production'), findsWidgets);

    final editor = find.byType(RqKeyValueEditor);
    await tester.enterText(find.descendant(of: editor, matching: find.byType(TextField)).at(0), 'base_url');
    await settle(tester);
    await tester.enterText(find.descendant(of: editor, matching: find.byType(TextField)).at(1), 'https://prod');
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    final prod = (await db0(
      tester,
      () => envs.watchEnvironments(project).first,
    )).firstWhere((e) => e.environment.name == 'Production').environment;
    expect(prod.color, 'red');
    final saved = await db0(tester, () => envs.variables(VarScope.environment, prod.id));
    expect(saved.single.value, 'https://prod');

    await tester.tap(find.text('Set active'));
    await settle(tester);
    expect(c.read(activeEnvironmentProvider)!.environment.id, prod.id);
    expect(find.textContaining('https://prod'), findsWidgets, reason: 'the preview shows what resolves');
  });

  testWidgets('keychain unavailable: banner shows and secret warning on send', (tester) async {
    final c = await pumpApp(tester, keychainFails: true);
    expect(find.textContaining('The system keychain is not available'), findsOneWidget);
    await db0(
      tester,
      () => db
          .into(db.variables)
          .insert(
            VariablesCompanion.insert(
              id: 'v1',
              scope: 'environment',
              scopeId: Value(dev),
              key: 'api_key',
              secret: const Value(true),
            ),
          ),
    );
    await c.read(activeEnvironmentIdProvider.notifier).set(dev);
    await settle(tester);
    c.read(tabsProvider.notifier).newTab();
    await settle(tester);
    final id = c.read(activeTabProvider)!.id;
    c.read(tabsProvider.notifier).updateSpec(id, (s) => s.copyWith(url: 'https://x.dev/?k={{api_key}}'));
    await send(tester, c);
    expect(c.read(activeTabProvider)!.warnings.single, contains('secret whose value is unavailable'));
  });
}
