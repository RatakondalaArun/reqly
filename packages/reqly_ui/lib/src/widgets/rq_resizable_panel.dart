import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// A panel with a draggable right edge, such as the sidebar.
///
/// The parent owns [width]. While dragging the panel resizes itself and
/// reports the final width once, through [onResized], so a drag does not
/// rebuild the whole window on every frame. Arrow keys on the focused edge
/// move it by 16 px (48 with Shift); double-clicking it restores
/// [defaultWidth]. Dragging it narrower than [collapseBelow] calls
/// [onCollapse], for hiding the panel.
class RqResizablePanel extends StatefulWidget {
  const RqResizablePanel({
    super.key,
    required this.width,
    required this.child,
    this.minWidth = 200,
    this.maxWidth = 480,
    this.defaultWidth = RqSize.sidebar,
    this.collapseBelow,
    this.onResized,
    this.onCollapse,
    this.semanticLabel = 'Resize sidebar',
  });

  final double width;
  final Widget child;
  final double minWidth;
  final double maxWidth;
  final double defaultWidth;

  /// Raw drag width under which [onCollapse] is called. Null: never.
  final double? collapseBelow;
  final ValueChanged<double>? onResized;
  final VoidCallback? onCollapse;
  final String semanticLabel;

  @override
  State<RqResizablePanel> createState() => _RqResizablePanelState();
}

class _RqResizablePanelState extends State<RqResizablePanel> {
  late double _width = _clamp(widget.width);
  double? _raw; // width the pointer asks for while dragging
  bool _hover = false;
  bool _focus = false;

  double get _max => widget.maxWidth < widget.minWidth ? widget.minWidth : widget.maxWidth;

  double _clamp(double w) => w.clamp(widget.minWidth, _max);

  @override
  void didUpdateWidget(RqResizablePanel old) {
    super.didUpdateWidget(old);
    if (_raw == null) _width = _clamp(widget.width);
  }

  void _commit(double w) {
    setState(() => _width = _clamp(w));
    widget.onResized?.call(_width);
  }

  void _start(DragStartDetails _) => setState(() => _raw = _width);

  void _update(DragUpdateDetails d) {
    final raw = (_raw ?? _width) + d.delta.dx;
    final below = widget.collapseBelow;
    if (below != null && raw < below) {
      setState(() => _raw = null);
      widget.onCollapse?.call();
      return;
    }
    setState(() {
      _raw = raw;
      _width = _clamp(raw);
    });
  }

  void _end([DragEndDetails? _]) {
    if (_raw == null) return;
    setState(() => _raw = null);
    widget.onResized?.call(_width);
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final step = HardwareKeyboard.instance.isShiftPressed ? 48.0 : 16.0;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _commit(_width - step);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
      _commit(_width + step);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final lit = _hover || _focus || _raw != null;
    final handle = Semantics(
      label: widget.semanticLabel,
      slider: true,
      value: '${_width.round()} pixels',
      increasedValue: '${_clamp(_width + 16).round()} pixels',
      decreasedValue: '${_clamp(_width - 16).round()} pixels',
      onIncrease: () => _commit(_width + 16),
      onDecrease: () => _commit(_width - 16),
      child: Focus(
        onKeyEvent: _key,
        onFocusChange: (v) => setState(() => _focus = v),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _start,
            onHorizontalDragUpdate: _update,
            onHorizontalDragEnd: _end,
            onHorizontalDragCancel: _end,
            onDoubleTap: () => _commit(widget.defaultWidth),
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(width: _focus ? 3 : 2, color: lit ? c.accent : Colors.transparent),
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      width: _width,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          Positioned(right: 0, top: 0, bottom: 0, width: 6, child: handle),
        ],
      ),
    );
  }
}
