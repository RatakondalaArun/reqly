import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/data/db/database.dart';
import 'package:reqly_app/data/repositories/repositories.dart';
import 'package:reqly_app/features/sidebar/sidebar.dart';
import 'package:reqly_app/state/layout_controller.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'helpers.dart';

void main() {
  test('window layout parses, clamps and falls back', () {
    const l = WindowLayout(sidebarWidth: 320, sidebarHidden: true, response: ResponsePosition.bottom);
    expect(WindowLayout.parse(l.encode()), l);
    expect(WindowLayout.parse(null), const WindowLayout());
    expect(WindowLayout.parse('not json'), const WindowLayout());
    expect(WindowLayout.parse('{"sidebarWidth": 5000, "response": "diagonal"}').sidebarWidth, WindowLayout.maxSidebar);
    expect(WindowLayout.parse('{"response": "diagonal"}').response, ResponsePosition.right);
  });

  late AppDatabase db;

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    db = memoryDb();
    final container = await tester.runAsync(() => testContainer(db, FakeExecutor()));
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await tester.pump();
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  Future<String?> stored(WidgetTester tester) => db0(tester, () => SettingsRepository(db).get(WindowLayout.settingKey));

  testWidgets('⌘B and the title bar button hide and show the sidebar, and it is remembered', (tester) async {
    final c = await pumpApp(tester);
    expect(find.byType(Sidebar), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(find.byType(Sidebar), findsNothing);
    expect(c.read(windowLayoutProvider).sidebarHidden, isTrue);
    expect(WindowLayout.parse(await stored(tester)).sidebarHidden, isTrue);

    await tester.tap(find.bySemanticsLabel(RegExp('Show sidebar')));
    await tester.pump();
    expect(find.byType(Sidebar), findsOneWidget);
  });

  testWidgets('dragging the sidebar edge resizes it; dragging it to the edge hides it', (tester) async {
    final c = await pumpApp(tester);
    final edge = tester.getTopRight(find.byType(RqResizablePanel)) + const Offset(-2, 300);
    await tester.dragFrom(edge, const Offset(100, 0));
    await tester.pump();
    final width = c.read(windowLayoutProvider).sidebarWidth;
    expect(width, closeTo(RqSize.sidebar + 100, 20)); // drag slop
    expect(tester.getSize(find.byType(Sidebar)).width, width);
    expect(WindowLayout.parse(await stored(tester)).sidebarWidth, width.roundToDouble());

    final edge2 = tester.getTopRight(find.byType(RqResizablePanel)) + const Offset(-2, 300);
    await tester.dragFrom(edge2, Offset(-width, 0));
    await tester.pump(const Duration(milliseconds: 400)); // double-tap timer
    expect(find.byType(Sidebar), findsNothing);
    expect(c.read(windowLayoutProvider).sidebarWidth, width, reason: 'showing it again restores the width');
  });

  testWidgets('the response can sit on the right or at the bottom', (tester) async {
    final c = await pumpApp(tester);
    RqSplitPane pane() => tester.widget<RqSplitPane>(find.byType(RqSplitPane));
    expect(pane().axis, Axis.horizontal);

    await tester.tap(find.bySemanticsLabel(RegExp('Response at the bottom')).first);
    await tester.pump();
    expect(pane().axis, Axis.vertical);
    expect(c.read(windowLayoutProvider).response, ResponsePosition.bottom);
    expect(WindowLayout.parse(await stored(tester)).response, ResponsePosition.bottom);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(pane().axis, Axis.horizontal);
  });

  testWidgets('a narrow window stacks the panes even when right is chosen', (tester) async {
    await pumpApp(tester);
    tester.view.physicalSize = const Size(900, 800);
    await tester.pump();
    expect(tester.widget<RqSplitPane>(find.byType(RqSplitPane)).axis, Axis.vertical);
  });
}
