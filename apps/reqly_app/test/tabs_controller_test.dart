import 'package:flutter_test/flutter_test.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

void main() {
  test('starts with one empty quick tab; closing the last opens a fresh one', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final c = await testContainer(db, FakeExecutor());
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final first = c.read(tabsProvider).active!;
    expect(first.isQuick, isTrue);
    tabs.close(first.id);
    final state = c.read(tabsProvider);
    expect(state.tabs, hasLength(1));
    expect(state.active!.id, isNot(first.id));
  });

  test('new tab opens after the active one and becomes active', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final c = await testContainer(db, FakeExecutor());
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final a = c.read(tabsProvider).active!.id;
    final b = tabs.newTab();
    tabs.select(a);
    final d = tabs.newTab();
    expect(c.read(tabsProvider).tabs.map((t) => t.id), [a, d, b]);
    expect(c.read(tabsProvider).activeId, d);
  });

  test('replaceSpec fills from cURL and can be undone', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final c = await testContainer(db, FakeExecutor());
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    tabs.updateSpec(id, (s) => s.copyWith(name: 'Mine', url: 'https://old.dev'));
    final parsed = CurlImporter.parse("curl -X PUT https://new.dev -H 'A: 1'").spec;
    final previous = tabs.replaceSpec(id, parsed)!;
    final now = tabs.tab(id)!.spec;
    expect(now.method, HttpMethod.put);
    expect(now.url, 'https://new.dev');
    expect(now.name, 'Mine', reason: 'keeps the tab name');
    tabs.replaceSpec(id, previous);
    expect(tabs.tab(id)!.spec.url, 'https://old.dev');
  });

  test('send stores the response and a history entry', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final exec = FakeExecutor();
    final c = await testContainer(db, exec);
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    tabs.updateSpec(id, (s) => s.copyWith(url: 'https://x.dev/{{missing}}'));
    await tabs.send(id);
    final tab = tabs.tab(id)!;
    expect(tab.run, isA<RunDone>());
    expect(((tab.run as RunDone).outcome as ExecutionSuccess).response.statusCode, 200);
    expect(tab.warnings.first, contains('{{missing}}'));
    expect(exec.sent.single.uri.toString(), 'https://x.dev/%7B%7Bmissing%7D%7D');
    final history = await c.read(historyRepositoryProvider).watchRecent().first;
    expect(history.single.status, 200);
  });

  test('an invalid URL fails without sending', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final exec = FakeExecutor();
    final c = await testContainer(db, exec);
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    await tabs.send(id);
    final run = tabs.tab(id)!.run as RunDone;
    expect((run.outcome as ExecutionFailure).error.kind, ExecutionErrorKind.invalidUrl);
    expect(exec.sent, isEmpty);
  });

  test('saved tabs track unsaved changes', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final c = await testContainer(db, FakeExecutor());
    addTearDown(c.dispose);
    final tabs = c.read(tabsProvider.notifier);
    final id = c.read(tabsProvider).active!.id;
    final stored = await c
        .read(workspaceRepositoryProvider)
        .saveRequest(c.read(projectIdProvider), tabs.tab(id)!.spec.copyWith(name: 'Ping', url: 'https://x.dev'));
    tabs.markSaved(id, stored);
    expect(tabs.tab(id)!.dirty, isFalse);
    expect(tabs.tab(id)!.isQuick, isFalse);
    tabs.updateSpec(id, (s) => s.copyWith(url: 'https://y.dev'));
    expect(tabs.tab(id)!.dirty, isTrue);
    tabs.openSaved(stored);
    expect(c.read(tabsProvider).tabs, hasLength(1), reason: 'focuses the open tab instead of duplicating');
  });
}
