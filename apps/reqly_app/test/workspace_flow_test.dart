import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_app/app.dart';
import 'package:reqly_app/features/request/request_editor.dart';
import 'package:reqly_app/state/providers.dart';
import 'package:reqly_app/state/tabs_controller.dart';
import 'package:reqly_core/reqly_core.dart';

import 'helpers.dart';

const _curl = r'''curl -X POST 'https://api.acme.dev/v1/users?page=2' \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer abc123' \
  -d '{"name":"Ada"}' ''';

void main() {
  late String clipboard;

  setUp(() {
    clipboard = '';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clipboard};
        if (call.method == 'Clipboard.setData') {
          clipboard = ((call.arguments as Map)['text'] as String?) ?? '';
        }
        if (call.method == 'Clipboard.hasStrings') return {'value': clipboard.isNotEmpty};
        return null;
      },
    );
  });

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDb();
    final container = await tester.runAsync(() => testContainer(db, FakeExecutor()));
    await tester.pumpWidget(UncontrolledProviderScope(container: container!, child: const ReqlyApp()));
    await tester.pump();
    addTearDown(() async {
      container.dispose();
      await tester.runAsync(db.close);
    });
    return container;
  }

  Future<void> shortcut(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
  }

  testWidgets('pasting cURL into the URL bar fills the request', (tester) async {
    final c = await pumpApp(tester);
    clipboard = _curl;
    final url = find.bySemanticsLabel('Request URL');
    expect(url, findsOneWidget);
    // A single-line field drops newlines, so the app re-reads the clipboard.
    await tester.enterText(_urlField(), _curl.replaceAll('\n', ''));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final spec = c.read(activeTabProvider)!.spec;
    expect(spec.method, HttpMethod.post);
    expect(spec.url, 'https://api.acme.dev/v1/users?page=2');
    expect(spec.auth, const BearerAuth(token: 'abc123'));
    expect(spec.headers.single.key, 'Content-Type');
    expect(spec.body, isA<JsonBody>());
    expect(find.text('Filled from cURL'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    expect(find.text('Params'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(c.read(activeTabProvider)!.spec.url, isEmpty);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('path variables in the URL get an editable table', (tester) async {
    final c = await pumpApp(tester);
    await tester.enterText(_urlField(), 'https://api.acme.dev/users/:id/posts/{postId}');
    await tester.pump();
    expect(find.text('PATH VARIABLES'), findsOneWidget);
    expect(c.read(activeTabProvider)!.spec.pathParams.map((p) => p.key), ['id', 'postId']);

    // Fields in order: URL, query draft key and value, then id key and value.
    await tester.enterText(
      find.descendant(of: find.byType(RequestEditor), matching: find.byType(TextField)).at(4),
      '42',
    );
    await tester.pump();
    expect(c.read(activeTabProvider)!.spec.pathParams.first.value, '42');

    // Editing the URL keeps the value of a variable that stays.
    await tester.enterText(_urlField(), 'https://api.acme.dev/users/:id');
    await tester.pump();
    final rows = c.read(activeTabProvider)!.spec.pathParams;
    expect(rows.map((p) => '${p.key}=${p.value}'), ['id=42']);
  });

  testWidgets('⌘N opens a new quick request tab', (tester) async {
    final c = await pumpApp(tester);
    expect(c.read(tabsProvider).tabs, hasLength(1));
    await shortcut(tester, LogicalKeyboardKey.keyN);
    await tester.pump();
    expect(c.read(tabsProvider).tabs, hasLength(2));
    expect(c.read(activeTabProvider)!.isQuick, isTrue);
  });

  testWidgets('pasting cURL into the command palette opens a new tab', (tester) async {
    final c = await pumpApp(tester);
    await shortcut(tester, LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();
    const paletteRow = 'New request from cURL in clipboard';
    expect(find.text(paletteRow), findsOneWidget);
    clipboard = _curl;
    await shortcut(tester, LogicalKeyboardKey.keyV);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(paletteRow), findsNothing, reason: 'palette closed');
    final state = c.read(tabsProvider);
    expect(state.tabs, hasLength(2));
    expect(state.active!.spec.method, HttpMethod.post);
    expect(find.text('New request from cURL'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('theme selector switches between light, dark and auto', (tester) async {
    final c = await pumpApp(tester);
    expect(c.read(themeModeProvider), ThemeMode.system);
    await tester.tap(find.byTooltip('Dark theme'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.read(themeModeProvider), ThemeMode.dark);
    expect(Theme.of(tester.element(find.text('Reqly'))).brightness, Brightness.dark);
    await tester.tap(find.byTooltip('Light theme'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(Theme.of(tester.element(find.text('Reqly'))).brightness, Brightness.light);
    final stored = await tester.runAsync(() => c.read(settingsRepositoryProvider).get('theme_mode'));
    expect(stored, 'light');
  });
}

/// The URL bar's field.
Finder _urlField() => find.byWidgetPredicate((w) => w is TextField && w.focusNode == urlFocusNode);
