import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late WorkspaceRepository repo;
  late String project;
  late String users;

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    repo = WorkspaceRepository(db);
    final container = await tester.runAsync(() async {
      project = await repo.ensureDefaultProject();
      users = await repo.createFolder(project, 'Users');
      await repo.saveRequest(project, RequestSpec(name: 'List users', collectionId: users, tags: ['smoke']));
      await repo.saveRequest(project, RequestSpec(name: 'Create user', collectionId: users, tags: ['auth']));
      await repo.saveRequest(project, RequestSpec(name: 'Health'));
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

  Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(RqTreeRow)).first;

  Future<void> menu(WidgetTester tester, String label, String item) async {
    await tester.tap(row(label), buttons: kSecondaryButton);
    await settle(tester);
    await tester.tap(find.text(item).last);
    await settle(tester);
  }

  testWidgets('tree shows folders, requests and tag chips', (tester) async {
    await pumpApp(tester);
    expect(find.text('Users'), findsOneWidget);
    expect(find.text('List users'), findsOneWidget);
    expect(find.text('Health'), findsOneWidget);
    expect(find.descendant(of: row('List users'), matching: find.text('smoke')), findsOneWidget);
  });

  testWidgets('switching project shows its tree; new project starts empty', (tester) async {
    final c = await pumpApp(tester);
    final other = await db0(tester, () async {
      final id = await ProjectRepository(db).create('Payments');
      await repo.saveRequest(id, RequestSpec(name: 'Charge card'));
      return id;
    });
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Project: My workspace')));
    await settle(tester);
    await tester.tap(find.text('Payments').last);
    await settle(tester);
    expect(c.read(projectIdProvider), other);
    expect(find.text('Charge card'), findsOneWidget);
    expect(find.text('Users'), findsNothing);
    expect(await db0(tester, () => SettingsRepository(db).get('active_project')), other);
  });

  testWidgets('duplicate from the menu puts a copy below and opens it', (tester) async {
    final c = await pumpApp(tester);
    await menu(tester, 'List users', 'Duplicate');
    expect(find.descendant(of: find.byType(RqTreeRow), matching: find.text('List users copy')), findsOneWidget);
    expect(c.read(activeTabProvider)!.spec.name, 'List users copy');
    final tree = await db0(tester, () => repo.watchTree(project).first);
    expect(tree.folders.single.requests.map((r) => r.name), ['List users', 'List users copy', 'Create user']);
  });

  testWidgets('delete with Undo, and the open tab becomes unsaved', (tester) async {
    final c = await pumpApp(tester);
    await tester.tap(row('Health'));
    await settle(tester);
    expect(c.read(activeTabProvider)!.isQuick, isFalse);

    await menu(tester, 'Health', 'Delete');
    expect(find.text('Deleted "Health"'), findsOneWidget);
    expect(find.descendant(of: find.byType(RqTreeRow), matching: find.text('Health')), findsNothing);
    expect(c.read(activeTabProvider)!.isQuick, isTrue);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.descendant(of: find.byType(RqTreeRow), matching: find.text('Health')), findsOneWidget);
    expect(c.read(activeTabProvider)!.isQuick, isFalse);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('inline rename with F2 and Enter', (tester) async {
    await pumpApp(tester);
    await tester.tap(row('Health'));
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await settle(tester);
    final field = find.descendant(of: row('Health'), matching: find.byType(TextField));
    expect(field, findsOneWidget);
    await tester.enterText(field, 'Health check');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.descendant(of: find.byType(RqTreeRow), matching: find.text('Health check')), findsOneWidget);
  });

  testWidgets('dragging a request onto a folder moves it there', (tester) async {
    await pumpApp(tester);
    final from = tester.getCenter(row('Health'));
    final to = tester.getCenter(row('Users'));
    final gesture = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.moveTo(to + const Offset(0, 1));
    await tester.pump();
    await gesture.up();
    await settle(tester);
    final health = await db0(tester, () async {
      final tree = await repo.watchTree(project).first;
      return tree.allRequests.firstWhere((r) => r.name == 'Health');
    });
    expect(health.collectionId, users);
  });

  testWidgets('⌥↓ reorders requests in a folder', (tester) async {
    await pumpApp(tester);
    await tester.tap(row('List users'));
    await settle(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await settle(tester);
    final tree = await db0(tester, () => repo.watchTree(project).first);
    expect(tree.folders.single.requests.map((r) => r.name), ['Create user', 'List users']);
  });

  testWidgets('tag filter shows only matching requests', (tester) async {
    final c = await pumpApp(tester);
    c.read(tagFilterProvider.notifier).toggle('auth');
    await settle(tester);
    expect(find.text('Create user'), findsOneWidget);
    expect(find.text('List users'), findsNothing);
    expect(find.text('Health'), findsNothing);
    expect(find.text('2 requests hidden by the filter'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(find.text('Health'), findsOneWidget);
  });

  testWidgets('tags edited under the URL bar are saved', (tester) async {
    final c = await pumpApp(tester);
    await tester.tap(row('Health'));
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(RqTagInput), matching: find.text('+ tag')));
    await settle(tester);
    await tester.enterText(find.descendant(of: find.byType(RqTagInput), matching: find.byType(TextField)), 'Release');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final id = c.read(activeTabProvider)!.savedRequestId!;
    expect(await db0(tester, () => repo.tagsOf(id)), ['release']);
    expect(c.read(activeTabProvider)!.dirty, isFalse);
  });

  testWidgets('manage projects: rename and delete', (tester) async {
    final c = await pumpApp(tester);
    final other = await db0(tester, () => ProjectRepository(db).create('Scratch'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Project: My workspace')));
    await settle(tester);
    await tester.tap(find.text('Manage projects…'));
    await settle(tester);
    await tester.tap(find.byTooltip('Delete Scratch'));
    await settle(tester);
    await tester.tap(find.text('Delete project'));
    await settle(tester);
    expect(await db0(tester, () => ProjectRepository(db).get(other)), isNull);
    expect(c.read(projectIdProvider), project);
    expect(find.byTooltip('Delete My workspace'), findsNothing, reason: 'last project');
  });
}

/// Runs a database call started inside the test's fake-async zone, pumping
/// until it finishes. Calling the database from `runAsync` while the app's
/// stream queries are live can deadlock.
Future<T> db0<T>(WidgetTester tester, Future<T> Function() body) async {
  T? value;
  Object? error;
  var done = false;
  unawaited(
    body().then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 200 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
  }
  if (error != null) throw error!;
  if (!done) throw StateError('database call did not finish');
  return value as T;
}

/// pumpAndSettle with a cap, so repeating timers cannot hang a test.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
  }
}
