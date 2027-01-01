import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_focus.dart';

enum RqButtonVariant { primary, secondary, ghost, danger }

enum RqButtonSize { compact, normal, large }

/// Text button with optional leading icon and trailing shortcut hint.
class RqButton extends StatefulWidget {
  const RqButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.variant = RqButtonVariant.secondary,
    this.size = RqButtonSize.normal,
    this.shortcut,
    this.tooltip,
    this.loading = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final RqButtonVariant variant;
  final RqButtonSize size;

  /// Shown dimmed after the label, for example `⌘↵`.
  final String? shortcut;
  final String? tooltip;
  final bool loading;
  final bool expand;

  @override
  State<RqButton> createState() => _RqButtonState();
}

class _RqButtonState extends State<RqButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final enabled = widget.onPressed != null && !widget.loading;
    final (bg, fg, border) = switch (widget.variant) {
      RqButtonVariant.primary => (c.accent, c.onAccent, c.accent),
      RqButtonVariant.secondary => (c.raised, c.text, c.lineStrong),
      RqButtonVariant.ghost => (Colors.transparent, c.muted, Colors.transparent),
      RqButtonVariant.danger => (Colors.transparent, c.danger, c.danger.withValues(alpha: 0.5)),
    };
    final hoverBg = switch (widget.variant) {
      RqButtonVariant.primary => Color.alphaBlend(c.onAccent.withValues(alpha: 0.08), bg),
      RqButtonVariant.danger => c.danger.withValues(alpha: 0.1),
      _ => Color.alphaBlend(c.text.withValues(alpha: 0.06), bg == Colors.transparent ? c.panel : bg),
    };
    final height = switch (widget.size) {
      RqButtonSize.compact => RqSize.controlCompact,
      RqButtonSize.normal => RqSize.control,
      RqButtonSize.large => RqSize.controlLarge,
    };
    final pad = widget.size == RqButtonSize.compact ? RqSpace.m : RqSpace.l;
    final style = t.bodyStrong.copyWith(color: fg);

    Widget content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.loading)
          Padding(
            padding: const EdgeInsets.only(right: RqSpace.s),
            child: SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: fg)),
          )
        else if (widget.icon != null)
          Padding(
            padding: const EdgeInsets.only(right: RqSpace.s),
            child: Icon(widget.icon, size: 15, color: fg),
          ),
        Flexible(
          child: Text(widget.label, style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (widget.shortcut != null) ...[
          const SizedBox(width: RqSpace.m),
          Text(widget.shortcut!, style: t.caption.copyWith(color: fg.withValues(alpha: 0.65))),
        ],
      ],
    );

    content = AnimatedContainer(
      duration: RqMotion.fast,
      height: height,
      padding: EdgeInsets.symmetric(horizontal: pad),
      decoration: BoxDecoration(
        color: enabled && _hover ? hoverBg : bg,
        borderRadius: RqRadius.mAll,
        border: Border.all(color: border),
      ),
      child: content,
    );
    content = RqFocusRing(focused: _focus, child: content);

    content = Opacity(
      opacity: enabled || widget.loading ? 1 : 0.45,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onPressed : null,
          child: content,
        ),
      ),
    );

    content = Semantics(button: true, enabled: enabled, label: widget.label, child: content);
    if (widget.tooltip != null) content = Tooltip(message: widget.tooltip, child: content);
    return content;
  }
}

/// Square icon-only button. Always give a [tooltip]; it is the accessible label.
class RqIconButton extends StatefulWidget {
  const RqIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.size = RqSize.controlCompact,
    this.selected = false,
    this.color,
    this.mirror = false,
  });

  final IconData icon;

  /// Flips the icon left to right, such as a right sidebar icon used for a
  /// left sidebar.
  final bool mirror;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final bool selected;
  final Color? color;

  @override
  State<RqIconButton> createState() => _RqIconButtonState();
}

class _RqIconButtonState extends State<RqIconButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final enabled = widget.onPressed != null;
    final fg = widget.color ?? (widget.selected ? c.text : c.muted);
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        selected: widget.selected,
        child: FocusableActionDetector(
          enabled: enabled,
          mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
          child: GestureDetector(
            onTap: widget.onPressed,
            child: RqFocusRing(
              focused: _focus,
              child: AnimatedContainer(
                duration: RqMotion.fast,
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.selected
                      ? c.text.withValues(alpha: 0.08)
                      : (_hover && enabled ? c.text.withValues(alpha: 0.06) : Colors.transparent),
                  borderRadius: RqRadius.mAll,
                ),
                child: Transform.flip(
                  flipX: widget.mirror,
                  child: Icon(widget.icon, size: 16, color: enabled ? fg : c.faint),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small text that acts as a button, such as the version in the status bar.
/// Underlined on hover; draws a focus ring.
class RqLinkButton extends StatefulWidget {
  const RqLinkButton({super.key, required this.label, required this.onPressed, this.tooltip, this.style});

  final String label;
  final VoidCallback? onPressed;
  final String? tooltip;
  final TextStyle? style;

  @override
  State<RqLinkButton> createState() => _RqLinkButtonState();
}

class _RqLinkButtonState extends State<RqLinkButton> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final base = widget.style ?? RqText.of(context).caption.copyWith(color: c.accent);
    final button = Semantics(
      button: true,
      label: widget.tooltip == null ? widget.label : '${widget.label}, ${widget.tooltip}',
      child: FocusableActionDetector(
        enabled: widget.onPressed != null,
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onPressed?.call())},
        child: GestureDetector(
          onTap: widget.onPressed,
          child: RqFocusRing(
            focused: _focus,
            radius: RqRadius.sAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: RqSpace.xs, vertical: 1),
              child: ExcludeSemantics(
                child: Text(
                  widget.label,
                  style: base.copyWith(decoration: _hover ? TextDecoration.underline : TextDecoration.none),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? button
        : Tooltip(message: widget.tooltip, excludeFromSemantics: true, child: button);
  }
}
