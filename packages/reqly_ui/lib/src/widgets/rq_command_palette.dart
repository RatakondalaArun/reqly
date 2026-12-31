import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';

@immutable
class RqPaletteItem {
  const RqPaletteItem({
    required this.id,
    required this.label,
    required this.onSelect,
    this.detail,
    this.icon,
    this.method,
    this.shortcut,
    this.section = 'Commands',
    this.keywords = '',
    this.context,
    this.starred = false,
    this.tags = const [],
    this.command = true,
    this.searchOnly = false,
  });

  final String id;
  final String label;
  final VoidCallback onSelect;
  final String? detail;
  final IconData? icon;

  /// Shows a method badge instead of an icon (for requests).
  final String? method;
  final String? shortcut;
  final String section;

  /// Extra text matched by the filter but not shown.
  final String keywords;

  /// Right-aligned text, such as the folder and project.
  final String? context;
  final bool starred;

  /// Matched by `#tag` in the query.
  final List<String> tags;

  /// Shown for a `>` query. Requests, folders and history are not commands.
  final bool command;

  /// Hidden until something is typed (history, other projects).
  final bool searchOnly;
}

/// Word-start fuzzy matching for the palette.
abstract final class RqFuzzy {
  static bool _wordStart(String s, int i) {
    if (i == 0) return true;
    final prev = s[i - 1];
    final cur = s[i];
    if (!RegExp('[A-Za-z0-9]').hasMatch(prev)) return true;
    return prev.toLowerCase() == prev && cur.toUpperCase() == cur && cur.toLowerCase() != cur;
  }

  /// Scores [query] against [label]: 0 when it does not match. Letters must
  /// appear in order, each starting a word or following the previous match
  /// (`gu` finds "Get user"); a plain substring also matches, lower.
  /// [hits] receives the matched character indexes.
  static int score(String label, String query, [List<int>? hits]) {
    final q = query.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    if (q.isEmpty) return 1;
    final lower = label.toLowerCase();
    final found = <int>[];
    var qi = 0;
    var consecutive = 0;
    var bonus = 0;
    for (var i = 0; i < label.length && qi < q.length; i++) {
      if (lower[i] != q[qi]) continue;
      final follows = found.isNotEmpty && found.last == i - 1;
      if (follows || _wordStart(label, i)) {
        bonus += follows ? 2 + consecutive++ : 3;
        if (!follows) consecutive = 0;
        found.add(i);
        qi++;
      }
    }
    if (qi == q.length) {
      hits?.addAll(found);
      return 100 + bonus - (label.length ~/ 8) + (found.first == 0 ? 5 : 0);
    }
    final at = lower.indexOf(query.trim().toLowerCase());
    if (at >= 0 && query.trim().isNotEmpty) {
      hits?.addAll([for (var i = at; i < at + query.trim().length; i++) i]);
      return 50 - (label.length ~/ 8);
    }
    return 0;
  }
}

/// Keyboard-first command palette.
///
/// [leadingFor] may return an item to show first, built from the query, such
/// as "Create request from cURL". [onPaste] runs when the user pastes into
/// the field; return true to close the palette (the paste was handled).
class RqCommandPalette extends StatefulWidget {
  const RqCommandPalette({
    super.key,
    required this.items,
    this.leadingFor,
    this.onPaste,
    this.hint = 'Search requests and commands, or paste a cURL command',
  });

  final List<RqPaletteItem> items;
  final RqPaletteItem? Function(String query)? leadingFor;
  final bool Function(String pasted)? onPaste;
  final String hint;

  /// Opens the palette as a modal overlay.
  static Future<void> show(
    BuildContext context, {
    required List<RqPaletteItem> items,
    RqPaletteItem? Function(String query)? leadingFor,
    bool Function(String pasted)? onPaste,
  }) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close command palette',
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: RqMotion.fast,
    pageBuilder: (context, _, _) => RqCommandPalette(items: items, leadingFor: leadingFor, onPaste: onPaste),
    transitionBuilder: (context, anim, _, child) => FadeTransition(opacity: anim, child: child),
  );

  /// Items shown in each section at most, so a long history stays quick.
  static const int sectionLimit = 40;

  /// How well [item] matches [query]; 0 hides it. `#tag` words must be tags
  /// of the item; a leading `>` keeps commands only.
  static int rank(RqPaletteItem item, String query, [List<int>? hits]) {
    var q = query.trim();
    if (q.startsWith('>')) {
      if (!item.command) return 0;
      q = q.substring(1).trim();
    }
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final tagWords = [
      for (final w in words)
        if (w.startsWith('#') && w.length > 1) w.substring(1).toLowerCase(),
    ];
    if (tagWords.isNotEmpty) {
      final tags = item.tags.map((t) => t.toLowerCase()).toList();
      if (!tagWords.every((w) => tags.any((t) => t.startsWith(w)))) return 0;
    }
    final text = words.where((w) => !w.startsWith('#')).join(' ');
    if (text.isEmpty) {
      if (item.searchOnly && tagWords.isEmpty && !query.trim().startsWith('>')) return 0;
      return 1 + (item.starred ? 1 : 0);
    }
    final s = RqFuzzy.score(item.label, text, hits);
    if (s > 0) return s + (item.starred ? 10 : 0);
    final hay =
        '${item.detail ?? ''} ${item.method ?? ''} ${item.context ?? ''} ${item.keywords} ${item.tags.join(' ')}'
            .toLowerCase();
    return text.toLowerCase().split(' ').every(hay.contains) ? 10 + (item.starred ? 10 : 0) : 0;
  }

  /// Back-compat helper: whether [item] is shown for [query].
  static bool matches(RqPaletteItem item, String query) => rank(item, query) > 0;

  @override
  State<RqCommandPalette> createState() => _RqCommandPaletteState();
}

class _PasteIntent extends Intent {
  const _PasteIntent();
}

class _RqCommandPaletteState extends State<RqCommandPalette> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  int _selected = 0;

  final Map<String, List<int>> _hits = {};

  /// Items grouped by section in first-appearance order; best match first
  /// within each section when there is a query.
  List<RqPaletteItem> get _visible {
    final q = _controller.text;
    final lead = widget.leadingFor?.call(q);
    _hits.clear();
    if (lead != null && q.length >= 200) return [lead];
    final sections = <String, List<(RqPaletteItem, int, int)>>{};
    var order = 0;
    for (final item in widget.items) {
      final hits = <int>[];
      final r = RqCommandPalette.rank(item, q, hits);
      if (r == 0) continue;
      if (hits.isNotEmpty) _hits[item.id] = hits;
      (sections[item.section] ??= []).add((item, r, order++));
    }
    final typed = q.trim().isNotEmpty;
    return [
      ?lead,
      for (final list in sections.values)
        ...((typed ? (list..sort((a, b) => b.$2 != a.$2 ? b.$2 - a.$2 : a.$3 - b.$3)) : list)
            .take(RqCommandPalette.sectionLimit)
            .map((e) => e.$1)),
    ];
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _run(RqPaletteItem item) {
    Navigator.of(context).pop();
    item.onSelect();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty || !mounted) return;
    if (widget.onPaste?.call(text) ?? false) {
      Navigator.of(context).pop();
      return;
    }
    final sel = _controller.selection;
    final value = _controller.text;
    final start = sel.isValid ? sel.start : value.length;
    final end = sel.isValid ? sel.end : value.length;
    _controller.value = TextEditingValue(
      text: value.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    setState(() => _selected = 0);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final items = _visible;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _selected = items.isEmpty ? 0 : (_selected + 1) % items.length);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() => _selected = items.isEmpty ? 0 : (_selected - 1 + items.length) % items.length);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (items.isNotEmpty) _run(items[_selected.clamp(0, items.length - 1)]);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final items = _visible;
    final selected = items.isEmpty ? -1 : _selected.clamp(0, items.length - 1);
    String? lastSection;
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.section != lastSection) {
        lastSection = item.section;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.m, RqSpace.l, RqSpace.xs),
            child: Text(item.section.toUpperCase(), style: t.label),
          ),
        );
      }
      rows.add(
        _PaletteRow(
          item: item,
          hits: _hits[item.id] ?? const [],
          selected: i == selected,
          onTap: () => _run(item),
          onHover: () => setState(() => _selected = i),
        ),
      );
    }

    return Align(
      alignment: const Alignment(0, -0.6),
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 620,
          constraints: const BoxConstraints(maxHeight: 440),
          decoration: BoxDecoration(
            color: c.panel,
            borderRadius: RqRadius.xlAll,
            border: Border.all(color: c.lineStrong),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 32, offset: const Offset(0, 12)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Focus(
                onKeyEvent: _onKey,
                child: Shortcuts(
                  shortcuts: const {
                    SingleActivator(LogicalKeyboardKey.keyV, meta: true): _PasteIntent(),
                    SingleActivator(LogicalKeyboardKey.keyV, control: true): _PasteIntent(),
                  },
                  child: Actions(
                    actions: {_PasteIntent: CallbackAction<_PasteIntent>(onInvoke: (_) => _paste())},
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
                      child: Row(
                        children: [
                          Icon(Icons.search, size: 18, color: c.faint),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              autofocus: true,
                              style: t.body.copyWith(fontSize: 14),
                              onChanged: (_) => setState(() => _selected = 0),
                              decoration: InputDecoration(
                                hintText: widget.hint,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: 16),
                              ),
                            ),
                          ),
                          const RqKbd('esc'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: c.line),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(RqSpace.xxl),
                        child: Text('No matches', style: t.caption, textAlign: TextAlign.center),
                      )
                    : ListView(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: RqSpace.s),
                        children: rows,
                      ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.l, vertical: RqSpace.s),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    const RqKbd('↑↓'),
                    const SizedBox(width: RqSpace.xs),
                    Text('move', style: t.caption),
                    const SizedBox(width: RqSpace.l),
                    const RqKbd('↵'),
                    const SizedBox(width: RqSpace.xs),
                    Text('open', style: t.caption),
                    const SizedBox(width: RqSpace.l),
                    Expanded(
                      child: Text(
                        'Paste a cURL command to create a request',
                        style: t.caption.copyWith(color: c.faint),
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.onHover,
    this.hits = const [],
  });

  final RqPaletteItem item;
  final List<int> hits;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (_) {
          if (!selected) onHover();
        },
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 34,
            margin: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            decoration: BoxDecoration(color: selected ? c.accentSoft : Colors.transparent, borderRadius: RqRadius.mAll),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  child: item.method != null
                      ? RqMethodBadge(item.method!, width: null)
                      : Icon(item.icon ?? Icons.bolt_outlined, size: 16, color: selected ? c.accent : c.muted),
                ),
                if (item.starred) ...[
                  Icon(Icons.star_rounded, size: 14, color: c.warning),
                  const SizedBox(width: RqSpace.xs),
                ],
                Flexible(
                  child: Text.rich(
                    _highlight(item.label, hits, t.body, t.body.copyWith(color: c.accent, fontWeight: FontWeight.w700)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (item.detail != null) ...[
                  const SizedBox(width: RqSpace.m),
                  Expanded(
                    child: Text(
                      item.detail!,
                      style: t.caption.copyWith(color: c.faint),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ] else
                  const Spacer(),
                if (item.context != null) ...[
                  const SizedBox(width: RqSpace.m),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      item.context!,
                      style: t.caption.copyWith(color: c.faint),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                if (item.shortcut != null) ...[const SizedBox(width: RqSpace.s), RqKbd(item.shortcut!)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

TextSpan _highlight(String text, List<int> hits, TextStyle base, TextStyle hit) {
  if (hits.isEmpty) return TextSpan(text: text, style: base);
  final set = hits.toSet();
  final spans = <TextSpan>[];
  var i = 0;
  while (i < text.length) {
    final on = set.contains(i);
    var j = i;
    while (j < text.length && set.contains(j) == on) {
      j++;
    }
    spans.add(TextSpan(text: text.substring(i, j), style: on ? hit : base));
    i = j;
  }
  return TextSpan(children: spans);
}
