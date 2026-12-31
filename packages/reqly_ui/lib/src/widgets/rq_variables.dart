import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_text_field.dart';

/// One name offered by [RqVariableAutocomplete].
@immutable
class RqVariableOption {
  const RqVariableOption(this.name, {this.scope = '', this.value = ''});

  final String name;

  /// Where it is defined, such as `env` or `folder`.
  final String scope;

  /// The value to show; pass secrets already masked.
  final String value;
}

/// The [RenderEditable] inside [root], for caret and hit positions.
RenderEditable? _findEditable(RenderObject? root) {
  if (root == null) return null;
  if (root is RenderEditable) return root;
  RenderEditable? found;
  root.visitChildren((child) => found ??= _findEditable(child));
  return found;
}

/// Shows a list of variable names while the caret is right after `{{` and a
/// partial name. ↑/↓ choose, Enter or Tab inserts `{{name}}`, Esc closes.
/// Wrap the text field; [focusNode] must be the field's node.
class RqVariableAutocomplete extends StatefulWidget {
  const RqVariableAutocomplete({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.options,
    required this.onInserted,
    required this.child,
    this.maxOptions = 8,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Every name available now. Called as the user types.
  final List<RqVariableOption> Function() options;

  /// Called with the new text after an insertion (the field's own onChanged
  /// does not fire for it).
  final ValueChanged<String> onInserted;
  final Widget child;
  final int maxOptions;

  @override
  State<RqVariableAutocomplete> createState() => _RqVariableAutocompleteState();
}

class _RqVariableAutocompleteState extends State<RqVariableAutocomplete> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  List<RqVariableOption> _matches = const [];
  int _start = -1;
  int _highlight = 0;
  double _dx = 0;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_update);
    widget.focusNode.addListener(_update);
  }

  @override
  void didUpdateWidget(RqVariableAutocomplete old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_update);
      widget.controller.addListener(_update);
    }
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_update);
      widget.focusNode.addListener(_update);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_update);
    widget.focusNode.removeListener(_update);
    super.dispose();
  }

  /// The partial name being typed and where its `{{` starts, or null.
  (String, int)? _partial() {
    final value = widget.controller.value;
    final sel = value.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final before = value.text.substring(0, sel.baseOffset.clamp(0, value.text.length));
    final open = before.lastIndexOf('{{');
    if (open < 0) return null;
    final partial = before.substring(open + 2);
    if (partial.contains(RegExp(r'[{}\s]'))) return null;
    return (partial, open);
  }

  void _update() {
    if (!mounted) return;
    final p = widget.focusNode.hasFocus ? _partial() : null;
    if (p == null) {
      _dismissed = false;
      return _close();
    }
    if (_dismissed && p.$2 == _start) return;
    _dismissed = false;
    final q = p.$1.toLowerCase();
    final all = widget.options().where((o) => o.name.toLowerCase().contains(q)).toList()
      ..sort((a, b) {
        final pa = a.name.toLowerCase().startsWith(q) ? 0 : 1;
        final pb = b.name.toLowerCase().startsWith(q) ? 0 : 1;
        return pa != pb ? pa - pb : a.name.compareTo(b.name);
      });
    final matches = all.take(widget.maxOptions).toList();
    // An exact, complete name needs no list.
    if (matches.isEmpty || (matches.length == 1 && matches.single.name == p.$1 && _closedAfter(p.$2))) {
      return _close();
    }
    setState(() {
      if (_start != p.$2) _highlight = 0;
      _start = p.$2;
      _matches = matches;
      _highlight = _highlight.clamp(0, matches.length - 1);
      _dx = _caretX(p.$2);
    });
    if (!_portal.isShowing) _portal.show();
  }

  bool _closedAfter(int start) {
    final text = widget.controller.text;
    final caret = widget.controller.selection.baseOffset;
    return caret >= 0 && text.startsWith('}}', caret);
  }

  double _caretX(int offset) {
    final box = context.findRenderObject() as RenderBox?;
    final editable = _findEditable(box);
    if (box == null || editable == null || !editable.attached) return 0;
    final rect = editable.getLocalRectForCaret(TextPosition(offset: offset));
    final x = box.globalToLocal(editable.localToGlobal(rect.topLeft)).dx;
    return x.clamp(0, (box.size.width - 200).clamp(0, double.infinity));
  }

  void _close() {
    if (_portal.isShowing) _portal.hide();
    _start = _dismissed ? _start : -1;
  }

  void _insert(RqVariableOption option) {
    final value = widget.controller.value;
    final caret = value.selection.baseOffset;
    final after = value.text.substring(caret);
    final hasClose = after.startsWith('}}');
    final text = '${value.text.substring(0, _start)}{{${option.name}}}${hasClose ? after.substring(2) : after}';
    final at = _start + option.name.length + 4;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
    _close();
    widget.onInserted(text);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!_portal.isShowing || e is KeyUpEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      setState(() => _highlight = (_highlight + 1) % _matches.length);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      setState(() => _highlight = (_highlight - 1 + _matches.length) % _matches.length);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab) {
      _insert(_matches[_highlight]);
    } else if (key == LogicalKeyboardKey.escape) {
      _dismissed = true;
      _close();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) => CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomLeft,
            offset: Offset(_dx, 4),
            showWhenUnlinked: false,
            child: Align(
              alignment: Alignment.topLeft,
              child: TextFieldTapRegion(
                child: _OptionList(
                  options: _matches,
                  highlight: _highlight,
                  onHover: (i) => setState(() => _highlight = i),
                  onPick: _insert,
                ),
              ),
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _OptionList extends StatelessWidget {
  const _OptionList({required this.options, required this.highlight, required this.onHover, required this.onPick});

  final List<RqVariableOption> options;
  final int highlight;
  final ValueChanged<int> onHover;
  final ValueChanged<RqVariableOption> onPick;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Container(
        width: 360,
        padding: const EdgeInsets.all(RqSpace.xs),
        decoration: BoxDecoration(
          color: c.panel,
          borderRadius: RqRadius.mAll,
          border: Border.all(color: c.line),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 28, offset: const Offset(0, 8)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < options.length; i++)
              MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => onHover(i),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(options[i]),
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
                    decoration: BoxDecoration(color: i == highlight ? c.accentSoft : null, borderRadius: RqRadius.sAll),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(options[i].name, style: t.code, overflow: TextOverflow.ellipsis, maxLines: 1),
                        ),
                        const SizedBox(width: RqSpace.s),
                        Text(options[i].scope.toUpperCase(), style: t.label),
                        const SizedBox(width: RqSpace.m),
                        SizedBox(
                          width: 110,
                          child: Text(
                            options[i].value,
                            style: t.code.copyWith(color: c.muted, fontSize: 11.5),
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Container(
              margin: const EdgeInsets.only(top: RqSpace.xs),
              padding: const EdgeInsets.fromLTRB(RqSpace.s, RqSpace.s, RqSpace.s, 2),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: Text('↑↓ choose · ↵ or ⇥ insert · esc close', style: t.caption.copyWith(fontSize: 11)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [describe]'s card when the pointer rests on a `{{name}}` in the
/// text field inside [child].
class RqVariableHover extends StatefulWidget {
  const RqVariableHover({super.key, required this.controller, required this.describe, required this.child});

  final TextEditingController controller;

  /// The card for a name, or null for none.
  final Widget? Function(String name) describe;
  final Widget child;

  @override
  State<RqVariableHover> createState() => _RqVariableHoverState();
}

class _RqVariableHoverState extends State<RqVariableHover> {
  final _portal = OverlayPortalController();
  Timer? _timer;
  String? _name;
  int _refStart = -1;
  Offset _at = Offset.zero;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _hide() {
    _timer?.cancel();
    _refStart = -1;
    if (_portal.isShowing) _portal.hide();
  }

  void _onHover(PointerHoverEvent e) {
    final editable = _findEditable(context.findRenderObject());
    if (editable == null || !editable.attached) return _hide();
    final local = editable.globalToLocal(e.position);
    final text = widget.controller.text;
    for (final m in RqVariableController.refPattern.allMatches(text)) {
      final boxes = editable.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end));
      final box = boxes.where((b) => b.toRect().inflate(1).contains(local)).firstOrNull;
      if (box == null) continue;
      if (m.start == _refStart) return;
      _hide();
      _refStart = m.start;
      final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
      _at = overlay.globalToLocal(editable.localToGlobal(Offset(box.left, box.bottom + 6)));
      _name = m.group(1);
      _timer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _refStart == m.start) setState(_portal.show);
      });
      return;
    }
    _hide();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: _onHover,
      onExit: (_) => _hide(),
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) {
          final card = _name == null ? null : widget.describe(_name!);
          if (card == null) return const SizedBox.shrink();
          return Positioned(
            left: _at.dx,
            top: _at.dy,
            child: IgnorePointer(child: card),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// One line of an [RqVariableCard].
@immutable
class RqVariableCardRow {
  const RqVariableCardRow(this.scope, this.value);

  final String scope;
  final String value;
}

/// A dark card describing a variable: its winning value and scope, then the
/// values it overrides. With no [winner], says the name is not defined.
class RqVariableCard extends StatelessWidget {
  const RqVariableCard({super.key, required this.name, this.winner, this.overrides = const [], this.note});

  final String name;
  final RqVariableCardRow? winner;
  final List<RqVariableCardRow> overrides;

  /// Shown at the bottom, such as "Secret: value hidden".
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    const fg = Colors.white;
    const dim = Color(0xFF9AA2AD);
    final label = t.label.copyWith(color: dim);
    final mono = t.code.copyWith(color: fg);
    return Material(
      type: MaterialType.transparency,
      child: Container(
        constraints: const BoxConstraints(minWidth: 200, maxWidth: 320),
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.s + 2),
        decoration: BoxDecoration(
          color: const Color(0xFF14171B),
          borderRadius: RqRadius.mAll,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 24, offset: const Offset(0, 8)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (winner == null) ...[
              Text(name, style: mono),
              const SizedBox(height: 2),
              Text('Not defined in any scope.', style: t.caption.copyWith(color: const Color(0xFFF5B060))),
            ] else ...[
              Text('${name.toUpperCase()} · ${winner!.scope.toUpperCase()}', style: label),
              const SizedBox(height: 2),
              Text(winner!.value, style: mono, maxLines: 3, overflow: TextOverflow.ellipsis),
              if (overrides.isNotEmpty) ...[
                const SizedBox(height: RqSpace.s),
                Text('OVERRIDES', style: label),
                for (final o in overrides)
                  Text(
                    '${o.scope}: ${o.value}',
                    style: t.caption.copyWith(color: const Color(0xFFC9CED6)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ],
            if (note != null) ...[
              const SizedBox(height: RqSpace.s),
              Text(note!, style: t.caption.copyWith(color: dim)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Named colours for environments, in the order new ones get them.
const rqSwatchNames = ['green', 'amber', 'red', 'blue', 'purple', 'teal'];

/// The colour for a swatch name; unknown names are neutral.
Color rqSwatchColor(BuildContext context, String? name) {
  final c = RqColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (name) {
    'green' => dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
    'amber' => dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
    'red' => dark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
    'blue' => dark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
    'purple' => dark ? const Color(0xFFC084FC) : const Color(0xFF7E22CE),
    'teal' => dark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
    _ => c.faint,
  };
}

/// A small filled circle; [outlined] draws only the ring.
class RqColorDot extends StatelessWidget {
  const RqColorDot({super.key, required this.color, this.size = 8, this.outlined = false});

  final Color color;
  final double size;
  final bool outlined;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: outlined ? null : color,
      border: outlined ? Border.all(color: color, width: 1.5) : null,
    ),
  );
}
