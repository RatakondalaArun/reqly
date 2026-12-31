import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/rq_colors.dart';

/// Two panes with a draggable divider. [fraction] is the first pane's share.
class RqSplitPane extends StatefulWidget {
  const RqSplitPane({
    super.key,
    required this.first,
    required this.second,
    this.axis = Axis.horizontal,
    this.initialFraction = 0.5,
    this.minFirst = 240,
    this.minSecond = 240,
    this.onFractionChanged,
  });

  final Widget first;
  final Widget second;
  final Axis axis;
  final double initialFraction;
  final double minFirst;
  final double minSecond;
  final ValueChanged<double>? onFractionChanged;

  @override
  State<RqSplitPane> createState() => _RqSplitPaneState();
}

class _RqSplitPaneState extends State<RqSplitPane> {
  late double _fraction = widget.initialFraction;
  bool _hover = false;
  bool _drag = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final horizontal = widget.axis == Axis.horizontal;
    return LayoutBuilder(
      builder: (context, box) {
        final total = horizontal ? box.maxWidth : box.maxHeight;
        const handle = 1.0;
        final avail = (total - handle).clamp(0.0, double.infinity);
        double clampFraction(double f) {
          if (avail <= widget.minFirst + widget.minSecond) return 0.5;
          final lo = widget.minFirst / avail;
          final hi = 1 - widget.minSecond / avail;
          return f.clamp(lo, hi);
        }

        final f = clampFraction(_fraction);
        final firstSize = avail * f;

        void move(double delta) {
          if (avail <= 0) return;
          setState(() => _fraction = clampFraction(f + delta / avail));
          widget.onFractionChanged?.call(_fraction);
        }

        final divider = Semantics(
          label: 'Resize panes',
          slider: true,
          child: Focus(
            onKeyEvent: (node, e) {
              if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
              final dec = horizontal ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp;
              final inc = horizontal ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowDown;
              if (e.logicalKey == dec) {
                move(-24);
                return KeyEventResult.handled;
              }
              if (e.logicalKey == inc) {
                move(24);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: MouseRegion(
              cursor: horizontal ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => setState(() => _drag = true),
                onPanEnd: (_) => setState(() => _drag = false),
                onPanUpdate: (d) => move(horizontal ? d.delta.dx : d.delta.dy),
                onDoubleTap: () {
                  setState(() => _fraction = 0.5);
                  widget.onFractionChanged?.call(0.5);
                },
                child: SizedBox(
                  width: horizontal ? 7 : double.infinity,
                  height: horizontal ? double.infinity : 7,
                  child: Center(
                    child: Container(
                      width: horizontal ? (_hover || _drag ? 2 : 1) : double.infinity,
                      height: horizontal ? double.infinity : (_hover || _drag ? 2 : 1),
                      color: _hover || _drag ? c.accent : c.line,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final children = <Widget>[
          SizedBox(width: horizontal ? firstSize : null, height: horizontal ? null : firstSize, child: widget.first),
          Expanded(child: widget.second),
        ];
        return Stack(
          children: [
            Flex(direction: widget.axis, children: children),
            Positioned(
              left: horizontal ? firstSize - 3 : 0,
              right: horizontal ? null : 0,
              top: horizontal ? 0 : firstSize - 3,
              bottom: horizontal ? 0 : null,
              child: divider,
            ),
          ],
        );
      },
    );
  }
}
