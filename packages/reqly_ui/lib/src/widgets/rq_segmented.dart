import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_focus.dart';

@immutable
class RqSegment<T> {
  const RqSegment(this.value, this.label, {this.icon, this.tooltip, this.badge});

  final T value;
  final String label;
  final IconData? icon;
  final String? tooltip;

  /// Small count after the label, for example the number of headers.
  final String? badge;
}

/// Compact pill selector (a radio group). Used for the theme selector.
class RqSegmented<T> extends StatelessWidget {
  const RqSegmented({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.iconOnly = false,
    this.semanticLabel,
    this.expand = false,
  });

  final List<RqSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final bool iconOnly;
  final String? semanticLabel;

  /// Fills the available width with equal segments; labels shrink with an
  /// ellipsis.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Semantics(
      label: semanticLabel,
      container: true,
      child: Container(
        height: RqSize.controlCompact,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: RqRadius.mAll,
          border: Border.all(color: c.line),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (final s in segments)
              _wrap(
                _SegmentButton(
                  selected: s.value == value,
                  tooltip: s.tooltip ?? s.label,
                  onTap: () => onChanged(s.value),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.icon != null) Icon(s.icon, size: 14, color: s.value == value ? c.text : c.muted),
                      if (s.icon != null && !iconOnly) const SizedBox(width: RqSpace.xs),
                      if (!iconOnly)
                        Flexible(
                          child: Text(
                            s.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption.copyWith(
                              color: s.value == value ? c.text : c.muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _wrap(Widget child) => expand ? Expanded(child: child) : child;
}

class _SegmentButton extends StatefulWidget {
  const _SegmentButton({required this.selected, required this.tooltip, required this.onTap, required this.child});

  final bool selected;
  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_SegmentButton> createState() => _SegmentButtonState();
}

class _SegmentButtonState extends State<_SegmentButton> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: widget.selected,
        button: true,
        label: widget.tooltip,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
          child: GestureDetector(
            onTap: widget.onTap,
            child: RqFocusRing(
              focused: _focus,
              radius: RqRadius.sAll,
              child: AnimatedContainer(
                duration: RqMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.selected ? c.panel : Colors.transparent,
                  borderRadius: RqRadius.sAll,
                  border: Border.all(color: widget.selected ? c.lineStrong : Colors.transparent),
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Underlined text tabs for panel sections (Params, Headers, Body…).
class RqUnderlineTabs<T> extends StatelessWidget {
  const RqUnderlineTabs({super.key, required this.tabs, required this.value, required this.onChanged, this.trailing});

  final List<RqSegment<T>> tabs;
  final T value;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Container(
      height: RqSize.tabBar,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in tabs)
                    _UnderlineTab(
                      selected: tab.value == value,
                      onTap: () => onChanged(tab.value),
                      label: tab.label,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            tab.label,
                            style: t.bodyStrong.copyWith(fontSize: 12.5, color: tab.value == value ? c.text : c.muted),
                          ),
                          if (tab.badge != null) ...[
                            const SizedBox(width: RqSpace.xs),
                            Text(tab.badge!, style: t.caption.copyWith(fontSize: 11, color: c.faint)),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _UnderlineTab extends StatefulWidget {
  const _UnderlineTab({required this.selected, required this.onTap, required this.label, required this.child});

  final bool selected;
  final VoidCallback onTap;
  final String label;
  final Widget child;

  @override
  State<_UnderlineTab> createState() => _UnderlineTabState();
}

class _UnderlineTabState extends State<_UnderlineTab> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    return Semantics(
      selected: widget.selected,
      button: true,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: RqFocusRing(
            focused: _focus,
            radius: RqRadius.sAll,
            child: Container(
              margin: const EdgeInsets.only(right: RqSpace.xl),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(width: 2, color: widget.selected ? c.accent : Colors.transparent)),
              ),
              alignment: Alignment.center,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
