import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/features/request/request_editor.dart';
import 'package:reqly_app/features/shell/shortcut_map.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late String envId;
  late String project;
  late FakeExecutor executor;

  Future<ProviderContainer> pumpApp(WidgetTester tester, {List<Variable> local = const []}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    executor = FakeExecutor();
    final container = await tester.runAsync(() => testContainer(db, executor));
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await settle(tester);
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    project = container.read(projectIdProvider);
    final repo = container.read(environmentRepositoryProvider);
    envId = await db0(tester, () async {
      final id = await repo.createEnvironment(project, 'Staging');
      await repo.saveVariables(VarScope.environment, id, [
        Variable(id: newId(), key: 'base_url', value: 'https://staging.dev'),
        Variable(id: newId(), key: 'token', value: 'sk_secret_value_9f2c', secret: true),
      ]);
      return id;
    });
    await db0(tester, () => container.read(activeEnvironmentIdProvider.notifier).set(envId));
    final tab = container.read(activeTabProvider)!;
    container
        .read(tabsProvider.notifier)
        .updateSpec(tab.id, (s) => s.copyWith(url: '{{base_url}}/t/{{tenant}}?k={{token}}', variables: local));
    await settle(tester);
    return container;
  }

  /// Puts the caret at [offset] in the URL bar and presses Alt+Enter.
  Future<void> openAt(WidgetTester tester, int offset) async {
    urlFocusNode.requestFocus();
    await tester.pump();
    final editable = tester.widget<EditableText>(
      find.byWidgetPredicate((w) => w is EditableText && w.focusNode == urlFocusNode),
    );
    editable.controller.selection = TextSelection.collapsed(offset: offset);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await settle(tester);
  }

  Finder cardField() => find.descendant(of: find.byType(RqVariableCard), matching: find.byType(TextField));

  testWidgets('changing an environment value from the URL bar saves it to the environment', (tester) async {
    final c = await pumpApp(tester);
    await openAt(tester, 3);
    expect(find.text('BASE_URL · STAGING'), findsOneWidget);
    await tester.enterText(cardField(), 'https://new.dev');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text('Saved to Staging.'), findsOneWidget);
    final vars = await db0(tester, () => c.read(environmentRepositoryProvider).variables(VarScope.environment, envId));
    expect(vars.firstWhere((v) => v.key == 'base_url').value, 'https://new.dev');
    expect(c.read(variableChainProvider(null)).lookup('base_url')?.value, 'https://new.dev');
  });

  testWidgets('a secret is never shown and a new value goes to the keychain', (tester) async {
    final c = await pumpApp(tester);
    final url = c.read(activeTabProvider)!.spec.url;
    await openAt(tester, url.indexOf('{{token}}') + 3);
    expect(find.text('TOKEN · STAGING · SECRET'), findsOneWidget);
    expect(find.textContaining('sk_secret_value'), findsNothing);
    final field = tester.widget<TextField>(cardField());
    expect(field.controller!.text, isEmpty);
    expect(field.obscureText, isTrue);
    await tester.enterText(cardField(), 'sk_rotated_value_1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final token = (await db0(
      tester,
      () => c.read(environmentRepositoryProvider).variables(VarScope.environment, envId),
    )).firstWhere((v) => v.key == 'token');
    expect(token.secret, isTrue);
    expect(token.value, 'sk_rotated_value_1234');
    final row = await db0(tester, () => db.select(db.variables).get());
    expect(row.where((r) => r.key == 'token').single.value, isNull, reason: 'secret values stay out of SQLite');
  });

  testWidgets('an undefined variable can be added to globals', (tester) async {
    final c = await pumpApp(tester);
    final url = c.read(activeTabProvider)!.spec.url;
    await openAt(tester, url.indexOf('{{tenant}}') + 3);
    expect(find.text('Not defined in any scope. Add it:'), findsOneWidget);
    expect(find.text('Staging'), findsWidgets);
    await tester.enterText(cardField(), 't_42');
    await tester.tap(find.text('Global'));
    await tester.pump();
    await tester.tap(find.text('Add'));
    await settle(tester);
    final globals = await db0(tester, () => c.read(environmentRepositoryProvider).variables(VarScope.global, project));
    expect(globals.single.key, 'tenant');
    expect(globals.single.value, 't_42');
  });

  testWidgets('a request variable changes only the open tab', (tester) async {
    final c = await pumpApp(
      tester,
      local: [Variable(id: 'v1', key: 'base_url', value: 'http://localhost')],
    );
    await openAt(tester, 3);
    expect(find.text('BASE_URL · REQUEST'), findsOneWidget);
    await tester.enterText(cardField(), 'http://127.0.0.1:8080');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.variables.single.value, 'http://127.0.0.1:8080');
    final vars = await db0(tester, () => c.read(environmentRepositoryProvider).variables(VarScope.environment, envId));
    expect(vars.firstWhere((v) => v.key == 'base_url').value, 'https://staging.dev');
  });

  testWidgets('Enter in a card opened from the URL bar saves and does not send', (tester) async {
    final c = await pumpApp(tester);
    await openAt(tester, 3);
    await tester.enterText(cardField(), 'https://enter.dev');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(executor.sent, isEmpty, reason: 'Enter belongs to the card, not to the URL bar behind it');
    final vars = await db0(tester, () => c.read(environmentRepositoryProvider).variables(VarScope.environment, envId));
    expect(vars.firstWhere((v) => v.key == 'base_url').value, 'https://enter.dev');
  });

  testWidgets('sending with an undefined variable in the host says which one and how to add it', (tester) async {
    final c = await pumpApp(tester);
    final tab = c.read(activeTabProvider)!;
    c.read(tabsProvider.notifier).updateSpec(tab.id, (s) => s.copyWith(url: '{{host}}/x?token=abc'));
    await settle(tester);
    await tester.runAsync(() => c.read(tabsProvider.notifier).send(tab.id));
    await settle(tester);
    expect(executor.sent, isEmpty);
    expect(find.text('Undefined variable'), findsOneWidget);
    expect(find.textContaining('uses {{host}}, which is not defined'), findsOneWidget);
    expect(find.textContaining(keys('press ⌥↵ to add it')), findsOneWidget);
    expect(find.textContaining('FormatException'), findsNothing);
  });
}
