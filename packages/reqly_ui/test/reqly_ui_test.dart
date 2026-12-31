import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

Widget _app(Widget child, {Brightness brightness = Brightness.dark}) => MaterialApp(
  theme: RqTheme.build(brightness),
  home: RqToaster(child: Scaffold(body: child)),
);

void main() {
  test('themes carry Reqly extensions', () {
    for (final b in Brightness.values) {
      final theme = RqTheme.build(b);
      expect(theme.extension<RqColors>(), b == Brightness.dark ? RqColors.dark : RqColors.light);
      expect(theme.extension<RqText>(), isNotNull);
    }
  });

  test('method and status colours', () {
    const c = RqColors.dark;
    expect(c.method('get'), c.methodGet);
    expect(c.method('BREW'), c.muted);
    expect(c.status(201), c.success);
    expect(c.status(302), c.info);
    expect(c.status(404), c.warning);
    expect(c.status(503), c.danger);
  });

  test('highlightLine splits JSON tokens', () {
    final runs = highlightLine('  "id": 12, "ok": true, "n": null, "s": "x"', RqCodeLanguage.json);
    final kinds = {for (final (text, kind) in runs) text.trim(): kind};
    expect(kinds['"id"'], RqTokenKind.key);
    expect(kinds['12'], RqTokenKind.number);
    expect(kinds['true'], RqTokenKind.boolean);
    expect(kinds['null'], RqTokenKind.boolean);
    expect(kinds['"x"'], RqTokenKind.string);
    expect(runs.map((r) => r.$1).join(), '  "id": 12, "ok": true, "n": null, "s": "x"');
  });

  test('palette filter matches every word', () {
    final item = RqPaletteItem(id: '1', label: 'List users', method: 'GET', onSelect: () {}, detail: '/v1/users');
    expect(RqCommandPalette.matches(item, 'get users'), isTrue);
    expect(RqCommandPalette.matches(item, 'post users'), isFalse);
    expect(RqCommandPalette.matches(item, ''), isTrue);
  });

  testWidgets('segmented control reports the tapped value', (tester) async {
    String? picked;
    await tester.pumpWidget(
      _app(
        RqSegmented<String>(
          segments: const [RqSegment('light', 'Light'), RqSegment('dark', 'Dark'), RqSegment('auto', 'Auto')],
          value: 'auto',
          onChanged: (v) => picked = v,
        ),
      ),
    );
    await tester.tap(find.text('Dark'));
    expect(picked, 'dark');
  });

  testWidgets('key/value editor adds a row when typing in the blank row', (tester) async {
    var rows = <RqKvRow>[const RqKvRow(id: 'a', key: 'Accept', value: '*/*')];
    var n = 0;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) =>
              RqKeyValueEditor(rows: rows, newId: () => 'new${n++}', onChanged: (r) => setState(() => rows = r)),
        ),
      ),
    );
    expect(find.text('Accept'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Add key'), 'X-Trace');
    await tester.pump();
    expect(rows.length, 2);
    expect(rows.last.key, 'X-Trace');
    await tester.tap(find.byTooltip('Remove row').first);
    await tester.pump();
    expect(rows.single.key, 'X-Trace');
  });

  testWidgets('variable controller colours unknown names', (tester) async {
    final controller = RqVariableController(text: '{{base}}/{{nope}}', isKnown: (n) => n == 'base');
    late TextSpan span;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            span = controller.buildTextSpan(context: context, withComposing: false);
            return const SizedBox();
          },
        ),
      ),
    );
    final children = span.children!.cast<TextSpan>();
    expect(children.first.style!.color, RqColors.dark.variable);
    expect(children.last.style!.color, RqColors.dark.variableMissing);
  });

  testWidgets('toast shows and runs its action', (tester) async {
    var undone = false;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => RqButton(
            label: 'Go',
            onPressed: () =>
                RqToaster.of(context).show('Filled from cURL', actions: [RqToastAction('Undo', () => undone = true)]),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pump();
    expect(find.text('Filled from cURL'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(undone, isTrue);
    expect(find.text('Filled from cURL'), findsNothing);
  });

  testWidgets('code view renders only visible lines', (tester) async {
    final text = List.generate(50000, (i) => '"line$i": $i,').join('\n');
    await tester.pumpWidget(
      _app(
        SizedBox(
          height: 300,
          child: RqCodeView(text: text, language: RqCodeLanguage.json),
        ),
      ),
    );
    expect(find.textContaining('line0', findRichText: true), findsOneWidget);
    expect(find.textContaining('line49999', findRichText: true), findsNothing);
  });
}
