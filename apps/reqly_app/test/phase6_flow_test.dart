import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/environment_repository.dart';
import 'package:reqly_app/features/shell/shortcut_map.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';
import 'phase6_test.dart' show jsonResponse;

void main() {
  late AppDatabase db;

  late FakeExecutor executor;

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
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
    return container;
  }

  Future<void> shortcut(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
  }

  testWidgets('the star in the URL bar adds the request to Favourites', (tester) async {
    final c = await pumpApp(tester);
    final project = c.read(projectIdProvider);
    final stored = await db0(
      tester,
      () => c.read(workspaceRepositoryProvider).saveRequest(project, RequestSpec(name: 'Login', url: 'https://x.dev')),
    );
    c.read(tabsProvider.notifier).openSaved(stored);
    await settle(tester);
    expect(find.text('FAVOURITES'), findsNothing);

    await tester.tap(find.byTooltip(keys('Add to favourites (⇧⌘F)')));
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.favorite, isTrue);
    expect(find.text('FAVOURITES'), findsOneWidget);
    expect(find.byKey(ValueKey('fav:${stored.id}')), findsOneWidget);

    // ⇧⌘F toggles it back.
    await shortcut(tester, LogicalKeyboardKey.keyF, shift: true);
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.favorite, isFalse);
    expect(find.text('FAVOURITES'), findsNothing);
  });

  testWidgets('⌘K finds a request in another project and opens it there', (tester) async {
    final c = await pumpApp(tester);
    final other = await db0(tester, () async {
      final id = await c.read(projectRepositoryProvider).create('Billing');
      await c
          .read(workspaceRepositoryProvider)
          .saveRequest(id, RequestSpec(name: 'List invoices', url: 'https://billing.dev/invoices'));
      return id;
    });
    await shortcut(tester, LogicalKeyboardKey.keyK);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'invoices');
    await settle(tester);
    expect(find.textContaining('List'), findsWidgets);
    expect(find.textContaining('Billing'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(c.read(projectIdProvider), other);
    expect(c.read(activeTabProvider)!.spec.name, 'List invoices');
  });

  testWidgets('the Extract tab adds rules to the request', (tester) async {
    final c = await pumpApp(tester);
    await tester.tap(find.text('Extract'));
    await settle(tester);
    expect(find.text('Add rule'), findsOneWidget);
    await tester.tap(find.text('Add rule'));
    await settle(tester);
    expect(c.read(activeTabProvider)!.spec.extractors, hasLength(1));
    await tester.enterText(find.bySemanticsLabel(RegExp('^Into variable')).first, 'token');
    await tester.pump();
    expect(c.read(activeTabProvider)!.spec.extractors.single.variable, 'token');
  });

  testWidgets('Generate code reads secrets from the environment unless told otherwise', (tester) async {
    final c = await pumpApp(tester);
    final project = c.read(projectIdProvider);
    await db0(
      tester,
      () => c.read(environmentRepositoryProvider).saveVariables(VarScope.global, project, [
        Variable(key: 'api_key', value: 'k-SECRET-1234', secret: true),
      ]),
    );
    await settle(tester);
    final id = c.read(activeTabProvider)!.id;
    c
        .read(tabsProvider.notifier)
        .updateSpec(
          id,
          (s) => s.copyWith(
            url: 'https://x.dev/items',
            headers: [KeyValue(key: 'X-Api-Key', value: '{{api_key}}')],
          ),
        );
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);

    String code() => tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(code(), contains(r'"$API_KEY"'));
    expect(code(), isNot(contains('k-SECRET-1234')));

    await tester.tap(find.text('Python'));
    await settle(tester);
    expect(code(), contains('os.environ["API_KEY"]'));

    await tester.tap(find.byType(Switch).last);
    await settle(tester);
    await tester.tap(find.text('Include secrets'));
    await settle(tester);
    expect(code(), contains('k-SECRET-1234'));
  });

  testWidgets('Compare diffs the last two responses of a tab', (tester) async {
    final c = await pumpApp(tester);
    var n = 0;
    executor.respond = (r) => jsonResponse(r, n++ == 0 ? '{"id":42,"name":"Ada"}' : '{"id":42,"name":"Grace"}');
    final id = c.read(activeTabProvider)!.id;
    c.read(tabsProvider.notifier).updateSpec(id, (s) => s.copyWith(url: 'https://x.dev/users/42'));
    await settle(tester);
    await db0(tester, () => c.read(tabsProvider.notifier).send(id));
    await settle(tester);
    expect(tester.widget<RqButton>(find.widgetWithText(RqButton, 'Compare')).onPressed, isNull);
    await db0(tester, () => c.read(tabsProvider.notifier).send(id));
    await settle(tester);
    await tester.tap(find.text('Compare'));
    await settle(tester);
    expect(find.text('Compare responses'), findsOneWidget);
    final dialog = find.byType(Dialog);
    expect(find.descendant(of: dialog, matching: find.textContaining('"name": "Ada"')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.textContaining('"name": "Grace"')), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.textContaining('+1 −1 lines')), findsOneWidget);
  });

  testWidgets('the runner runs a folder and shows each result', (tester) async {
    final c = await pumpApp(tester);
    final project = c.read(projectIdProvider);
    final folder = await db0(tester, () async {
      final repo = c.read(workspaceRepositoryProvider);
      final f = await repo.createFolder(project, 'Auth flow');
      await repo.saveRequest(project, RequestSpec(name: 'Login', url: 'https://x.dev/login', collectionId: f));
      await repo.saveRequest(project, RequestSpec(name: 'Me', url: 'https://x.dev/me', collectionId: f));
      return f;
    });
    await settle(tester);
    await tester.tap(find.text('Auth flow'), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text('Run folder…'));
    await settle(tester);
    expect(find.text('Run · Auth flow'), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);

    await tester.tap(find.widgetWithText(RqButton, 'Run'));
    for (var i = 0; i < 5; i++) {
      await db0(tester, () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await settle(tester);
    expect(find.text('Run again'), findsOneWidget);
    expect(find.text('200'), findsNWidgets(2));
    expect(find.textContaining('Finished'), findsOneWidget);
    expect(executor.sent.map((r) => r.uri.path), ['/login', '/me']);
    expect(folder, isNotEmpty);
  });

  testWidgets('⌘/ opens the keyboard shortcuts sheet', (tester) async {
    await pumpApp(tester);
    await shortcut(tester, LogicalKeyboardKey.slash);
    await settle(tester);
    expect(find.text('Keyboard shortcuts'), findsWidgets);
    expect(find.text('Generate code'), findsWidgets);
  });
}
