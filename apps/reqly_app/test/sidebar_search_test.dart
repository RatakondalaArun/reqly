import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/features/sidebar/sidebar_search.dart';
import 'package:reqly_app/state/layout_controller.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  test('search words and matching', () {
    expect(searchWords('  Get  BRANCH '), ['get', 'branch']);
    expect(searchWords('   '), isEmpty);
    expect(matchesWords(['get', 'branch'], ['Get a branch', 'GET']), isTrue);
    expect(matchesWords(['list', 'health'], ['List users', '/users']), isFalse);
    expect(matchesWords(const [], const []), isTrue);
    expect(RqHighlightText.ranges('Branch branches', ['bra', 'anch']), [(0, 6), (7, 13)]);
  });

  late AppDatabase db;

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    final repo = WorkspaceRepository(db);
    final container = await tester.runAsync(() async {
      final project = await repo.ensureDefaultProject();
      final branches = await repo.createFolder(project, 'Branches');
      final people = await repo.createFolder(project, 'People');
      await repo.saveRequest(
        project,
        RequestSpec(name: 'List branches', collectionId: branches, url: '{{base}}/branches'),
      );
      await repo.saveRequest(
        project,
        RequestSpec(
          name: 'Archive one',
          method: HttpMethod.post,
          collectionId: branches,
          url: '{{base}}/branches/1/archive',
        ),
      );
      await repo.saveRequest(project, RequestSpec(name: 'Current user', collectionId: people, url: '{{base}}/me'));
      await repo.saveRequest(project, RequestSpec(name: 'Health', url: '{{base}}/health'));
      return testContainer(db, FakeExecutor());
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await settle(tester);
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  Finder field() => find.bySemanticsLabel('Search requests');

  testWidgets('typing narrows the tree to matching requests and their folders', (tester) async {
    await pumpApp(tester);
    await tester.enterText(
      find.descendant(of: find.byType(RqResizablePanel), matching: find.byType(TextField)),
      'branch',
    );
    await settle(tester);
    expect(find.text('List branches'), findsOneWidget);
    expect(find.text('Branches'), findsOneWidget);
    expect(find.text('Current user'), findsNothing);
    expect(find.text('People'), findsNothing);
    expect(find.text('Health'), findsNothing);
    // "Archive one" matched by its URL, which is shown beside it.
    expect(find.text('Archive one'), findsOneWidget);
    expect(find.text('{{base}}/branches/1/archive'), findsOneWidget);
    expect(find.text('2 requests in 1 folder'), findsOneWidget);

    await tester.enterText(
      find.descendant(of: find.byType(RqResizablePanel), matching: find.byType(TextField)),
      'post',
    );
    await settle(tester);
    expect(find.text('Archive one'), findsOneWidget);
    expect(find.text('List branches'), findsNothing);

    // A folder's name shows all of its requests, and only those.
    await tester.enterText(
      find.descendant(of: find.byType(RqResizablePanel), matching: find.byType(TextField)),
      'people',
    );
    await settle(tester);
    expect(find.text('Current user'), findsOneWidget);
    expect(find.text('List branches'), findsNothing);

    await tester.enterText(find.descendant(of: find.byType(RqResizablePanel), matching: find.byType(TextField)), 'zzz');
    await settle(tester);
    expect(find.text('No request matches “zzz”'), findsOneWidget);
    await tester.tap(find.text('Clear search'));
    await settle(tester);
    expect(find.text('Health'), findsOneWidget);
  });

  testWidgets('⌘F shows a hidden sidebar and focuses the field; Esc clears it', (tester) async {
    final c = await pumpApp(tester);
    await c.read(windowLayoutProvider.notifier).setSidebarHidden(true);
    await settle(tester);
    expect(field(), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await settle(tester);
    expect(sidebarSearchFocusNode.hasFocus, isTrue);

    c.read(sidebarQueryProvider.notifier).set('health');
    await settle(tester);
    expect(find.text('List branches'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(c.read(sidebarQueryProvider), isEmpty);
    expect(find.text('List branches'), findsOneWidget);
  });

  testWidgets('Down from the field selects the first result', (tester) async {
    await pumpApp(tester);
    sidebarSearchFocusNode.requestFocus();
    await tester.enterText(find.descendant(of: find.byType(RqResizablePanel), matching: find.byType(TextField)), 'me');
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);
    expect(collectionsTreeFocusNode.hasFocus, isTrue);
    final row = tester.widget<RqTreeRow>(
      find.ancestor(of: find.text('Current user'), matching: find.byType(RqTreeRow)).first,
    );
    expect(row.selected, isTrue);
  });

  testWidgets('history is searched by URL, method and status', (tester) async {
    final c = await pumpApp(tester);
    await db0(tester, () async {
      final h = HistoryRepository(db);
      await h.add(RequestSpec(url: 'https://x.dev/branches'), _ok(200));
      await h.add(RequestSpec(method: HttpMethod.delete, url: 'https://x.dev/me'), _ok(404));
    });
    c.read(sidebarViewProvider.notifier).set(SidebarView.history);
    await settle(tester);
    c.read(sidebarQueryProvider.notifier).set('404');
    await settle(tester);
    expect(find.text('x.dev/me'), findsOneWidget);
    expect(find.text('x.dev/branches'), findsNothing);
  });
}

ExecutionOutcome _ok(int status) => ExecutionSuccess(
  ResponseData(
    statusCode: status,
    reason: '',
    headers: const [],
    cookies: const [],
    body: InMemoryBody(Uint8List(0)),
    wireBytes: 0,
    timing: const Timing(timeToFirstByte: Duration.zero, total: Duration.zero),
    redirects: const [],
    finalUri: Uri.parse('http://x.dev/'),
    method: HttpMethod.get,
  ),
  startedAt: DateTime.now(),
  elapsed: Duration.zero,
);
