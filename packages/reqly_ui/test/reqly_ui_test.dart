import 'package:flutter/services.dart';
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

  test('fold ranges match brackets across lines and ignore strings', () {
    final lines = '{\n  "a": [\n    1,\n    "}"\n  ],\n  "b": {}\n}'.split('\n');
    expect(computeFoldRanges(lines), {0: 6, 1: 4});
  });

  testWidgets('folding hides lines and unfolding restores them', (tester) async {
    const text = '{\n  "items": [\n    "alpha",\n    "beta"\n  ],\n  "n": 1\n}';
    final folds = RqCodeFoldController();
    await tester.pumpWidget(
      _app(
        SizedBox(
          height: 400,
          child: RqCodeView(text: text, language: RqCodeLanguage.json, foldController: folds),
        ),
      ),
    );
    expect(find.textContaining('alpha', findRichText: true), findsOneWidget);
    await tester.tap(find.byIcon(Icons.expand_more).at(1));
    await tester.pump();
    expect(find.textContaining('alpha', findRichText: true), findsNothing);
    expect(find.text('2 lines'), findsOneWidget);
    folds.expandAll();
    await tester.pump();
    expect(find.textContaining('alpha', findRichText: true), findsOneWidget);
    folds.collapseAll();
    await tester.pump();
    expect(find.textContaining('alpha', findRichText: true), findsNothing);
    expect(find.textContaining('"n"', findRichText: true), findsOneWidget, reason: 'outermost block stays open');
  });

  testWidgets('single-line text is vertically centred in the field', (tester) async {
    await tester.pumpWidget(
      _app(
        Center(
          child: SizedBox(
            width: 300,
            child: RqTextField(controller: TextEditingController(text: 'all'), mono: true, borderless: true),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(RqTextField));
    final text = tester.getRect(find.byType(EditableText));
    expect((text.center.dy - box.center.dy).abs(), lessThan(1.5));
  });

  testWidgets('single-line field draws no inner border under the app theme', (tester) async {
    await tester.pumpWidget(
      _app(
        const Center(
          child: SizedBox(width: 300, child: RqTextField(hint: 'Key')),
        ),
      ),
    );
    final decorator = tester.widget<InputDecorator>(find.byType(InputDecorator));
    final d = decorator.decoration;
    for (final b in [d.border, d.enabledBorder, d.focusedBorder]) {
      expect(b == null || b == InputBorder.none || b.borderSide == BorderSide.none, isTrue);
    }
    expect(d.filled, isFalse);
  });

  testWidgets('tree row: tags, +N, inline rename submit and cancel', (tester) async {
    String? renamed = 'unset';
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 300,
          child: RqTreeRow(
            label: 'Health',
            method: 'GET',
            tags: const ['a', 'b', 'c'],
            editing: true,
            onRenamed: (v) => renamed = v,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Health check');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(renamed, 'Health check');

    await tester.pumpWidget(
      _app(
        const SizedBox(
          width: 300,
          child: RqTreeRow(label: 'Health', method: 'GET', tags: ['a', 'b', 'c']),
        ),
      ),
    );
    expect(find.text('a'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('c'), findsNothing);
  });

  testWidgets('tree row label uses the whole row and shows a cut name on hover', (tester) async {
    await tester.pumpWidget(
      _app(
        const SizedBox(
          width: 300,
          child: Column(
            children: [
              RqTreeRow(label: 'Current user', method: 'GET'),
              RqTreeRow(label: 'Remove a member from a branch and revoke every invitation', method: 'DELETE'),
            ],
          ),
        ),
      ),
    );
    // Before, a Spacer took half the free width and this name was cut.
    Finder tip(String m) => find.byWidgetPredicate((w) => w is Tooltip && w.message == m);
    expect(tip('Current user'), findsNothing);
    expect(tip('Remove a member from a branch and revoke every invitation'), findsOneWidget);
  });

  testWidgets('resizable panel: drag, clamp, keys, reset and collapse', (tester) async {
    double? resized;
    var collapsed = false;
    Widget panel() => _app(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: 400,
          child: RqResizablePanel(
            width: 256,
            collapseBelow: 140,
            onResized: (w) => resized = w,
            onCollapse: () => collapsed = true,
            child: const ColoredBox(color: Colors.grey),
          ),
        ),
      ),
    );
    await tester.pumpWidget(panel());
    Finder box() => find.byType(RqResizablePanel);
    Offset edge() => tester.getTopRight(box()) + const Offset(-2, 200);

    await tester.dragFrom(edge(), const Offset(80, 0));
    await tester.pump();
    expect(resized, closeTo(336, 20));
    expect(tester.getSize(box()).width, resized);

    await tester.dragFrom(edge(), const Offset(1000, 0));
    await tester.pump();
    expect(resized, 480, reason: 'clamped to maxWidth');

    Focus.of(tester.element(find.descendant(of: box(), matching: find.byType(MouseRegion)).first)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(resized, 464);

    await tester.tapAt(edge());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(edge());
    await tester.pump(const Duration(milliseconds: 400));
    expect(resized, 256, reason: 'double-click resets');

    await tester.dragFrom(edge(), const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 400)); // double-tap timer
    expect(collapsed, isTrue);
  });

  testWidgets('variable card saves a new value, never shows a secret, and adds to a scope', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      _app(
        RqVariableCard(
          name: 'base_url',
          winner: const RqVariableCardRow('Staging', 'https://staging.dev'),
          onSave: (v) async {
            saved.add(v);
            return 'Saved to Staging.';
          },
        ),
      ),
    );
    final field = find.bySemanticsLabel('Value of base_url');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'https://staging.dev');
    await tester.enterText(find.byType(TextField), 'https://prod.dev');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(saved, ['https://prod.dev']);
    expect(find.text('Saved to Staging.'), findsOneWidget);
    expect(field, findsOneWidget);

    await tester.pumpWidget(
      _app(
        RqVariableCard(
          name: 'token',
          secret: true,
          winner: const RqVariableCardRow('Staging', '•••• 9f2c'),
          onSave: (v) async {
            saved.add(v);
            return 'Saved to Staging.';
          },
        ),
      ),
    );
    final secretField = tester.widget<TextField>(find.byType(TextField));
    expect(secretField.controller!.text, isEmpty, reason: 'a secret value never goes in the field');
    expect(secretField.obscureText, isTrue);
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(saved.length, 1, reason: 'an empty secret is not saved');

    (String, int)? added;
    await tester.pumpWidget(
      _app(
        RqVariableCard(
          name: 'tenant_id',
          addTargets: const ['Staging', 'Global', 'This request'],
          onAdd: (i, v) async {
            added = (v, i);
            return 'Added.';
          },
        ),
      ),
    );
    expect(find.text('Not defined in any scope. Add it:'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 't_42');
    await tester.tap(find.text('Global'));
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pump();
    expect(added, ('t_42', 1));
  });

  testWidgets('variable hover: Alt+Enter in a reference opens the card, Esc closes it', (tester) async {
    final controller = RqVariableController(text: '{{host}}/users');
    final focus = FocusNode();
    addTearDown(() {
      controller.dispose();
      focus.dispose();
    });
    await tester.pumpWidget(
      _app(
        RqVariableCards(
          describe: (name, card) => RqVariableCard(
            name: name,
            winner: const RqVariableCardRow('Global', 'api.dev'),
            onSave: (_) async => 'ok',
            onClose: card.close,
            autofocus: card.focus,
          ),
          child: RqVariableHover(
            controller: controller,
            child: RqTextField(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 3);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    await tester.pump();
    expect(find.text('HOST · GLOBAL'), findsOneWidget);
    expect(focus.hasFocus, isFalse, reason: 'the card field has focus');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('HOST · GLOBAL'), findsNothing);
    expect(focus.hasFocus, isTrue, reason: 'focus goes back to the field');
  });

  testWidgets('changelog view opens on the installed version and switches', (tester) async {
    await tester.pumpWidget(
      _app(
        const SingleChildScrollView(
          child: RqChangelogView(
            installed: '1.0.0',
            releases: [
              RqChangelogRelease(
                '1.1.0',
                sections: [
                  RqChangelogSection('Added', ['Search']),
                ],
              ),
              RqChangelogRelease(
                '1.0.0',
                date: '2027-01-01',
                sections: [
                  RqChangelogSection('Fixed', ['Cut-off names in `the tree`']),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Installed'), findsOneWidget);
    expect(find.text('2027-01-01'), findsOneWidget);
    expect(find.textContaining('Cut-off names'), findsOneWidget);
    await tester.tap(find.text('1.1.0'));
    await tester.pump();
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Installed'), findsNothing);
  });

  testWidgets('splash: empty at first, then logo and bar, status, actions; error instead of the bar', (tester) async {
    await tester.pumpWidget(_app(const RqSplash(showLogo: false)));
    expect(find.byType(RqLogo), findsNothing);
    expect(find.bySemanticsLabel('Loading Reqly'), findsNothing);

    var skipped = 0;
    await tester.pumpWidget(
      _app(
        RqSplash(
          status: 'Waiting for the system keychain…',
          detail: 'Allow access.',
          actions: [RqSplashAction('Start without secrets', () => skipped++)],
        ),
      ),
    );
    expect(find.byType(RqLogo), findsOneWidget);
    expect(find.bySemanticsLabel('Loading Reqly'), findsOneWidget);
    expect(find.text('Waiting for the system keychain…'), findsOneWidget);
    await tester.tap(find.text('Start without secrets'));
    expect(skipped, 1);

    await tester.pumpWidget(
      _app(
        const RqSplash(
          error: RqSplashError(title: 'Could not start', message: 'Try again.', detail: 'SqliteException(5)'),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Loading Reqly'), findsNothing);
    expect(find.text('Could not start'), findsOneWidget);
    expect(find.text('SqliteException(5)'), findsOneWidget);
  });

  testWidgets('splash bar stands still when motion is reduced', (tester) async {
    RqMotion.reduced = true;
    addTearDown(() => RqMotion.reduced = false);
    await tester.pumpWidget(_app(const RqSplash()));
    expect(tester.hasRunningAnimations, isFalse);
    RqMotion.reduced = false;
    await tester.pumpWidget(_app(const RqSplash(key: ValueKey('moving'))));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('link button runs on tap and Enter', (tester) async {
    var n = 0;
    await tester.pumpWidget(_app(RqLinkButton(label: 'v1.0.0', tooltip: 'What is new', onPressed: () => n++)));
    await tester.tap(find.text('v1.0.0'));
    expect(n, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(n, 2);
  });

  testWidgets('menu runs the chosen item after closing', (tester) async {
    var picked = '';
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showRqMenu(context, const Offset(10, 10), [
              RqMenuItem('Rename', () => picked = 'rename', shortcut: 'F2'),
              const RqMenuDivider(),
              RqMenuItem('Delete', () => picked = 'delete', danger: true),
            ]),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('F2'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(picked, 'delete');
  });

  testWidgets('tag input adds with Enter and removes with Backspace', (tester) async {
    var tags = <String>['smoke'];
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, set) => RqTagInput(
            tags: tags,
            suggestions: const [('regression', 3)],
            normalize: (s) => s.trim().isEmpty ? null : s.trim().toLowerCase(),
            onChanged: (v) => set(() => tags = v),
          ),
        ),
      ),
    );
    await tester.tap(find.text('+ tag'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Auth');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tags, ['smoke', 'auth']);
    await tester.enterText(find.byType(TextField), 'reg');
    await tester.pumpAndSettle();
    expect(find.text('regression'), findsOneWidget, reason: 'suggestion');
    await tester.enterText(find.byType(TextField), '');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(tags, ['smoke']);
  });

  testWidgets('variable autocomplete filters after {{ and inserts with Enter', (tester) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    String? inserted;
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 500,
          child: RqVariableAutocomplete(
            controller: controller,
            focusNode: focus,
            options: () => const [
              RqVariableOption('user_id', scope: 'folder', value: 'u_1'),
              RqVariableOption('base_url', scope: 'env', value: 'http://x'),
              RqVariableOption('username', scope: 'global', value: 'ada'),
            ],
            onInserted: (v) => inserted = v,
            child: RqTextField(controller: controller, focusNode: focus),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'https://x/{{us');
    await tester.pump();
    expect(find.text('user_id'), findsOneWidget);
    expect(find.text('username'), findsOneWidget);
    expect(find.text('base_url'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(inserted, 'https://x/{{username}}');
    expect(controller.selection.baseOffset, inserted!.length);
    expect(find.text('user_id'), findsNothing);

    // Esc closes the list until the user leaves the reference.
    await tester.enterText(find.byType(TextField), '{{b');
    await tester.pump();
    expect(find.text('base_url'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('base_url'), findsNothing);
  });

  testWidgets('variable table: type menu, confirm before showing a secret as text', (tester) async {
    var rows = [const RqKvRow(id: '1', key: 'token', value: 'abc', secret: true)];
    var asked = 0;
    var allow = false;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => RqKeyValueEditor(
            rows: rows,
            newId: () => 'n',
            typeColumn: true,
            confirmPlain: (_) async {
              asked++;
              return allow;
            },
            onChanged: (r) => setState(() => rows = r),
          ),
        ),
      ),
    );
    expect(find.text('TYPE'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show value'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).obscureText, isFalse);

    Future<void> chooseText() async {
      await tester.tap(find.text('secret'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('text').last);
      await tester.pumpAndSettle();
    }

    await chooseText();
    expect(asked, 1);
    expect(rows.single.secret, isTrue);
    allow = true;
    await chooseText();
    expect(asked, 2);
    expect(rows.single.secret, isFalse);
  });

  testWidgets('variable card shows winner and overrides', (tester) async {
    await tester.pumpWidget(
      _app(
        const RqVariableCard(
          name: 'base_url',
          winner: RqVariableCardRow('Development', 'http://localhost:8080'),
          overrides: [RqVariableCardRow('Global', 'https://api.acme.dev')],
        ),
      ),
    );
    expect(find.text('BASE_URL · DEVELOPMENT'), findsOneWidget);
    expect(find.text('Global: https://api.acme.dev'), findsOneWidget);
    await tester.pumpWidget(_app(const RqVariableCard(name: 'nope')));
    expect(find.text('Not defined in any scope.'), findsOneWidget);
  });

  testWidgets('compat report and file zone', (tester) async {
    var chose = 0;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            const RqCompatReport(
              rows: [
                RqReportRow(RqReportTone.ok, '24 requests', note: 'imported'),
                RqReportRow(RqReportTone.bad, 'OAuth 2.0 on 1 request', note: 'unsupported, set to No auth'),
              ],
            ),
            RqFileDropZone(onChoose: () => chose++, onPaste: () {}, detail: 'up to 20 MB'),
          ],
        ),
      ),
    );
    expect(find.text('unsupported, set to No auth'), findsOneWidget);
    await tester.tap(find.text('Choose a file…'));
    expect(chose, 1);
  });

  test('fuzzy search matches word starts and ranks them first', () {
    final hits = <int>[];
    expect(RqFuzzy.score('List invoices', 'li', hits), greaterThan(0));
    expect(hits, isNotEmpty);
    expect(RqFuzzy.score('List invoices', 'zz'), 0);
    expect(RqFuzzy.score('Get user', 'gu'), greaterThan(RqFuzzy.score('Bugs', 'gu')));
  });

  test('hotkey labels follow the platform', () {
    expect(rqHotkeyLabels('ctrl+alt+space', mac: true), ['⌃', '⌥', 'Space']);
    expect(rqHotkeyLabels('meta+shift+r', mac: false), ['Win', 'Shift', 'R']);
  });

  testWidgets('diff view shows marks, line numbers and expandable folds', (tester) async {
    int? expanded;
    await tester.pumpWidget(
      _app(
        SizedBox(
          height: 300,
          child: RqDiffView(
            rows: const [
              RqDiffRow(RqDiffKind.fold, '0', foldCount: 4),
              RqDiffRow(RqDiffKind.removed, '"name": "Ada"', oldNo: 5),
              RqDiffRow(RqDiffKind.added, '"name": "Grace"', newNo: 5),
              RqDiffRow(RqDiffKind.same, '}', oldNo: 6, newNo: 6),
            ],
            onExpand: (i) => expanded = i,
          ),
        ),
      ),
    );
    expect(find.text('−'), findsOneWidget);
    expect(find.text('+'), findsOneWidget);
    expect(find.text('"name": "Grace"'), findsOneWidget);
    await tester.tap(find.text('4 unchanged lines'));
    expect(expanded, 0);
  });

  testWidgets('stat bar shows passed, failed and total', (tester) async {
    await tester.pumpWidget(
      _app(
        RqStatBar(
          passed: 2,
          failed: 1,
          total: '214 ms',
          note: 'Iteration 1 of 1',
          progress: 1,
          trailing: [RqButton(label: 'Copy JSON', onPressed: () {})],
        ),
      ),
    );
    expect(find.textContaining('passed'), findsOneWidget);
    expect(find.textContaining('214 ms'), findsOneWidget);
    expect(find.text('Copy JSON'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('code document indexes lines and folds like the line-based version', () {
    const text = '{\r\n  "a": [\n    1,\n    "}"\n  ],\n  "b": {}\n}';
    final doc = RqCodeDocument.build(text, foldable: true);
    final lines = text.split('\n').map((l) => l.replaceAll('\r', '')).toList();
    expect(doc.lineCount, lines.length);
    expect([for (var i = 0; i < doc.lineCount; i++) doc.line(i)], lines);
    expect({for (final i in doc.foldStarts) i: doc.foldEnd(i)}, computeFoldRanges(lines));
    expect(doc.longestLine, '  "a": ['.length + 1); // the \r counts toward width
    expect(RqCodeDocument.build('').lineCount, 1);
  });

  testWidgets('RqLogo keeps the R proportions and is labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const Center(child: RqLogo(size: 40, tile: false))));
    final size = tester.getSize(find.byType(CustomPaint).last);
    expect(size.height, 40);
    expect(size.width, closeTo(40 * 318 / 424, 0.01));
    await tester.pumpWidget(_app(const Center(child: RqLogo(size: 40))));
    expect(tester.getSize(find.byType(CustomPaint).last), const Size.square(40));
    expect(find.bySemanticsLabel('Reqly'), findsOneWidget);
    handle.dispose();
  });
}
