import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_button.dart';
import 'rq_focus.dart';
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
    // Alt+Enter opens the variable card (RqVariableHover), not a completion.
    if (HardwareKeyboard.instance.isAltPressed) return KeyEventResult.ignored;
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

/// What a card builder gets: how to close the card, and whether it was opened
/// from the keyboard (then its field takes focus).
@immutable
class RqVariableCardContext {
  const RqVariableCardContext({required this.close, this.focus = false});

  final VoidCallback close;
  final bool focus;
}

/// Builds the card for a `{{name}}`, or null for none.
typedef RqVariableDescriber = Widget? Function(String name, RqVariableCardContext card);

/// Gives every [RqVariableHover] below it a card builder, so fields deep in
/// a form (key-value cells, auth fields) show the same card as the URL bar.
class RqVariableCards extends InheritedWidget {
  const RqVariableCards({super.key, required this.describe, required super.child});

  final RqVariableDescriber describe;

  static RqVariableDescriber? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RqVariableCards>()?.describe;

  @override
  bool updateShouldNotify(RqVariableCards old) => old.describe != describe;
}

/// Shows a card when the pointer rests on a `{{name}}` in the text field
/// inside [child], or when the caret is in one and ⌥↵ (Alt+Enter) is pressed.
/// The card stays open while the pointer is on it or it has focus; Esc or a
/// click elsewhere closes it. [describe] falls back to the nearest
/// [RqVariableCards]; with neither, [child] is returned as it is.
class RqVariableHover extends StatefulWidget {
  const RqVariableHover({super.key, required this.controller, this.describe, this.enabled = true, required this.child});

  final TextEditingController controller;
  final RqVariableDescriber? describe;

  /// False while the text is hidden (a masked secret field): no card.
  final bool enabled;
  final Widget child;

  @override
  State<RqVariableHover> createState() => _RqVariableHoverState();
}

class _RqVariableHoverState extends State<RqVariableHover> {
  static const _cardWidth = 340.0;

  final _portal = OverlayPortalController();
  final _tapGroup = Object();
  Timer? _timer;
  String? _name;
  int _refStart = -1;
  Offset _at = Offset.zero;
  bool _inCard = false;
  bool _cardFocused = false;
  bool _byKeyboard = false;
  FocusNode? _returnFocus;

  @override
  void didUpdateWidget(RqVariableHover old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && _portal.isShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _close();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  RqVariableDescriber? get _describe => widget.describe ?? RqVariableCards.maybeOf(context);

  void _close({bool restoreFocus = false}) {
    _timer?.cancel();
    _refStart = -1;
    _inCard = false;
    _cardFocused = false;
    if (_portal.isShowing) setState(_portal.hide);
    if (restoreFocus) _returnFocus?.requestFocus();
    _returnFocus = null;
  }

  /// Closes soon, unless the pointer reaches the card or the card has focus.
  void _closeSoon() {
    if (!_portal.isShowing) return _close();
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      if (mounted && !_inCard && !_cardFocused) _close();
    });
  }

  /// Where the card goes for the reference at [m]: under it, kept inside the
  /// overlay.
  bool _place(RenderEditable editable, RegExpMatch m) {
    final boxes = editable.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end));
    if (boxes.isEmpty) return false;
    final box = boxes.first;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final at = overlay.globalToLocal(editable.localToGlobal(Offset(box.left, box.bottom + 6)));
    final maxX = overlay.size.width - _cardWidth - RqSpace.s;
    _at = Offset(at.dx.clamp(RqSpace.s, maxX < RqSpace.s ? RqSpace.s : maxX), at.dy);
    _refStart = m.start;
    _name = m.group(1);
    return true;
  }

  void _onHover(PointerHoverEvent e) {
    if (!widget.enabled) return;
    if (_byKeyboard && _portal.isShowing) return;
    final editable = _findEditable(context.findRenderObject());
    if (editable == null || !editable.attached) return _closeSoon();
    final local = editable.globalToLocal(e.position);
    for (final m in RqVariableController.refPattern.allMatches(widget.controller.text)) {
      final boxes = editable.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end));
      if (!boxes.any((b) => b.toRect().inflate(1).contains(local))) continue;
      if (m.start == _refStart) {
        _timer?.cancel();
        return;
      }
      if (_cardFocused) return; // typing in another card: leave it open
      _close();
      if (!_place(editable, m)) return;
      _byKeyboard = false;
      final start = m.start;
      _timer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _refStart == start) setState(_portal.show);
      });
      return;
    }
    if (_portal.isShowing) {
      _closeSoon();
    } else {
      _close();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (!widget.enabled || e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    if (!HardwareKeyboard.instance.isAltPressed) return KeyEventResult.ignored;
    final caret = widget.controller.selection.baseOffset;
    final editable = _findEditable(context.findRenderObject());
    if (caret < 0 || editable == null) return KeyEventResult.ignored;
    for (final m in RqVariableController.refPattern.allMatches(widget.controller.text)) {
      if (caret < m.start || caret > m.end) continue;
      _close();
      if (!_place(editable, m)) return KeyEventResult.ignored;
      _byKeyboard = true;
      _returnFocus = FocusManager.instance.primaryFocus;
      setState(_portal.show);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final describe = _describe;
    if (describe == null) return widget.child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: _onHover,
        onExit: (_) => _closeSoon(),
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: (context) {
            final name = _name;
            final card = name == null
                ? null
                : describe(name, RqVariableCardContext(close: () => _close(restoreFocus: true), focus: _byKeyboard));
            if (card == null) return const SizedBox.shrink();
            return Positioned(
              left: _at.dx,
              top: _at.dy,
              child: TapRegion(
                groupId: _tapGroup,
                onTapOutside: (_) => _close(),
                child: MouseRegion(
                  onEnter: (_) {
                    _inCard = true;
                    _timer?.cancel();
                  },
                  onExit: (_) {
                    _inCard = false;
                    _closeSoon();
                  },
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onFocusChange: (v) => _cardFocused = v,
                    onKeyEvent: (node, e) {
                      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                        _close(restoreFocus: true);
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: SizedBox(width: _cardWidth, child: card),
                  ),
                ),
              ),
            );
          },
          child: widget.child,
        ),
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

/// A dark card for a variable: its winning value and scope, then the values
/// it overrides. With no [winner], says the name is not defined.
///
/// With [onSave], the value can be changed in place: Enter or Save calls it
/// with the new text, and the returned line (such as "Saved to Staging.")
/// shows under the field. A [secret] value is never put in the field: it
/// starts empty and hidden, and only a new value is saved. With no [winner]
/// and [onAdd], the name can be added to one of [addTargets].
class RqVariableCard extends StatefulWidget {
  const RqVariableCard({
    super.key,
    required this.name,
    this.winner,
    this.overrides = const [],
    this.note,
    this.secret = false,
    this.onSave,
    this.addTargets = const [],
    this.onAdd,
    this.onClose,
    this.autofocus = false,
  });

  final String name;
  final RqVariableCardRow? winner;
  final List<RqVariableCardRow> overrides;

  /// Shown at the bottom, such as "Secret: value hidden".
  final String? note;
  final bool secret;

  /// Saves a new value; returns the line to show, such as "Saved to Staging.".
  final Future<String> Function(String value)? onSave;

  /// Scope names an undefined variable can be added to.
  final List<String> addTargets;

  /// Adds the variable to `addTargets[target]`; returns the line to show.
  final Future<String> Function(int target, String value)? onAdd;
  final VoidCallback? onClose;
  final bool autofocus;

  @override
  State<RqVariableCard> createState() => _RqVariableCardState();
}

class _RqVariableCardState extends State<RqVariableCard> {
  late final _field = TextEditingController(text: widget.secret ? '' : (widget.winner?.value ?? ''));
  final _focus = FocusNode(debugLabel: 'variable value');
  int _target = 0;

  @override
  void initState() {
    super.initState();
    // Opened from the keyboard: the field takes focus from the text field the
    // caret was in (autofocus would not, as that field already has it).
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  String? _status;
  bool _busy = false;

  bool get _adding => widget.winner == null && widget.onAdd != null && widget.addTargets.isNotEmpty;
  bool get _editable => (widget.winner != null && widget.onSave != null) || _adding;

  @override
  void didUpdateWidget(RqVariableCard old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name || old.secret != widget.secret) {
      _field.text = widget.secret ? '' : (widget.winner?.value ?? '');
      _status = null;
      return;
    }
    // After a save the stored value comes back; show it unless being edited.
    if (!widget.secret && old.winner?.value != widget.winner?.value && _status != null) {
      _field.text = widget.winner?.value ?? '';
    }
    if (_target >= widget.addTargets.length) _target = 0;
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_editable) return;
    final value = _field.text;
    if (widget.secret && value.isEmpty) return;
    setState(() => _busy = true);
    final message = _adding ? await widget.onAdd!(_target, value) : await widget.onSave!(value);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = message;
      if (widget.secret) _field.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    const d = RqColors.dark;
    final label = t.label.copyWith(color: d.muted);
    final mono = t.code.copyWith(color: d.text);
    final winner = widget.winner;
    final title = winner == null
        ? widget.name
        : '${widget.name.toUpperCase()} · ${winner.scope.toUpperCase()}${widget.secret ? ' · SECRET' : ''}';
    // The card is built under the field it describes, so a key it leaves
    // alone reaches that field's shortcuts (Enter sends in the URL bar). Enter
    // is handled here: it saves from the value field and presses a focused
    // button or chip.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          container: true,
          label: 'Variable ${widget.name}',
          child: Container(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 340),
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: winner == null ? mono : label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.onClose != null)
                      Theme(
                        data: RqTheme.build(Brightness.dark),
                        child: RqIconButton(icon: Icons.close, tooltip: 'Close', size: 22, onPressed: widget.onClose),
                      ),
                  ],
                ),
                if (winner == null) ...[
                  const SizedBox(height: 2),
                  Text(
                    _adding ? 'Not defined in any scope. Add it:' : 'Not defined in any scope.',
                    style: t.caption.copyWith(color: const Color(0xFFF5B060)),
                  ),
                ] else if (!_editable) ...[
                  const SizedBox(height: 2),
                  Text(winner.value, style: mono, maxLines: 3, overflow: TextOverflow.ellipsis),
                ],
                if (_editable) ...[
                  const SizedBox(height: RqSpace.s),
                  Theme(
                    data: RqTheme.build(Brightness.dark),
                    child: RqTextField(
                      controller: _field,
                      mono: true,
                      focusNode: _focus,
                      obscure: widget.secret,
                      height: RqSize.controlCompact + 2,
                      hint: widget.secret ? '${winner?.value ?? '••••'}  type a new value' : 'Value',
                      semanticLabel: 'Value of ${widget.name}',
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  if (_adding) ...[
                    const SizedBox(height: RqSpace.s),
                    Text('Add to', style: t.caption.copyWith(color: d.muted, fontSize: 11)),
                    const SizedBox(height: RqSpace.xs),
                    Wrap(
                      spacing: RqSpace.xs,
                      runSpacing: RqSpace.xs,
                      children: [
                        for (var i = 0; i < widget.addTargets.length; i++)
                          _TargetChip(
                            label: widget.addTargets[i],
                            selected: i == _target,
                            onTap: () => setState(() => _target = i),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: RqSpace.s),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _adding ? '↵ adds' : (widget.secret ? '↵ saves a new value' : '↵ saves · Esc closes'),
                          style: t.caption.copyWith(color: d.muted, fontSize: 11.5),
                        ),
                      ),
                      Theme(
                        data: RqTheme.build(Brightness.dark),
                        child: RqButton(
                          label: _adding ? 'Add' : 'Save',
                          variant: RqButtonVariant.primary,
                          size: RqButtonSize.compact,
                          onPressed: _busy ? null : _submit,
                        ),
                      ),
                    ],
                  ),
                ],
                if (widget.overrides.isNotEmpty) ...[
                  const SizedBox(height: RqSpace.s),
                  Text('OVERRIDES', style: label),
                  for (final o in widget.overrides)
                    Text(
                      '${o.scope}: ${o.value}',
                      style: t.caption.copyWith(color: const Color(0xFFC9CED6)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
                if (widget.note != null) ...[
                  const SizedBox(height: RqSpace.s),
                  Text(widget.note!, style: t.caption.copyWith(color: d.muted)),
                ],
                if (_status != null) ...[
                  const SizedBox(height: RqSpace.s),
                  Semantics(
                    liveRegion: true,
                    child: Text(_status!, style: t.caption.copyWith(color: d.success)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e.logicalKey != LogicalKeyboardKey.enter && e.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent) {
      final focused = FocusManager.instance.primaryFocus;
      if (focused == _focus) {
        _submit();
      } else if (focused?.context != null) {
        Actions.maybeInvoke(focused!.context!, const ActivateIntent());
      }
    }
    return KeyEventResult.handled;
  }
}

class _TargetChip extends StatelessWidget {
  const _TargetChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const d = RqColors.dark;
    final t = RqText.of(context);
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => onTap())},
        child: Builder(
          builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return GestureDetector(
              onTap: onTap,
              child: RqFocusRing(
                focused: focused,
                radius: RqRadius.sAll,
                child: Container(
                  // Only as wide as the label: no alignment, which would fill the row.
                  padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: RqSpace.xs),
                  decoration: BoxDecoration(
                    color: selected ? d.accent.withValues(alpha: 0.16) : Colors.transparent,
                    borderRadius: RqRadius.sAll,
                    border: Border.all(color: selected ? d.accent : d.lineStrong),
                  ),
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      style: t.caption.copyWith(fontSize: 11.5, color: selected ? d.text : const Color(0xFFC9CED6)),
                    ),
                  ),
                ),
              ),
            );
          },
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
