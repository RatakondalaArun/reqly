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

  /// Simple subsequence-aware filter: every word must occur somewhere.
  static bool matches(RqPaletteItem item, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final hay = '${item.label} ${item.detail ?? ''} ${item.method ?? ''} ${item.section} ${item.keywords}'
        .toLowerCase();
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }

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

  List<RqPaletteItem> get _visible {
    final q = _controller.text;
    final lead = widget.leadingFor?.call(q);
    return [?lead, if (lead == null || q.length < 200) ...widget.items.where((i) => RqCommandPalette.matches(i, q))];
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
  const _PaletteRow({required this.item, required this.selected, required this.onTap, required this.onHover});

  final RqPaletteItem item;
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
                Flexible(
                  child: Text(item.label, style: t.body, maxLines: 1, overflow: TextOverflow.ellipsis),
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
                if (item.shortcut != null) RqKbd(item.shortcut!),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
