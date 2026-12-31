import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

void main() {
  Future<ProviderContainer> pumpApp(WidgetTester tester, {ThemeMode theme = ThemeMode.light, double text = 1}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = memoryDb();
    final container = await tester.runAsync(
      () => testContainer(
        db,
        FakeExecutor(),
        overrides: [themeModeProvider.overrideWith(() => ThemeModeController(theme))],
      ),
    );
    final project = container!.read(projectIdProvider);
    await tester.runAsync(() async {
      final repo = container.read(workspaceRepositoryProvider);
      final folder = await repo.createFolder(project, 'Auth flow');
      await repo.saveRequest(
        project,
        RequestSpec(name: 'Login', method: HttpMethod.post, url: 'https://x.dev/login', collectionId: folder),
      );
      await repo.saveRequest(project, RequestSpec(name: 'Me', url: 'https://x.dev/me', collectionId: folder));
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const ReqlyApp()));
    await settle(tester);
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('screens meet contrast and labelled-target guidelines (${theme.name})', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, theme: theme);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      for (final route in ['/settings', '/environments']) {
        GoRouter.of(tester.element(find.byType(Scaffold).first)).go(route);
        await settle(tester);
        await expectLater(tester, meetsGuideline(textContrastGuideline), reason: route);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: route);
      }
      handle.dispose();
    });
  }

  testWidgets('tree rows tell a screen reader what they are and where', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpApp(tester);
    expect(find.bySemanticsLabel('Auth flow, folder, 1 of 1'), findsOneWidget);
    expect(find.bySemanticsLabel('Login, POST request, 1 of 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Me, GET request, 2 of 2'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('F6 moves focus between the areas of the window', (tester) async {
    await pumpApp(tester);
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    expect(focused(), 'url', reason: 'the URL field has focus at start');
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.pump();
    final afterRequest = focused();
    expect(afterRequest, isNot('url'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f6);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(), 'url');
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('layouts hold at ${(scale * 100).round()}% text', (tester) async {
      await pumpApp(tester, text: scale);
      expect(tester.takeException(), isNull);
      for (final route in ['/settings', '/environments']) {
        GoRouter.of(tester.element(find.byType(Scaffold).first)).go(route);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: route);
      }
    });
  }
}
