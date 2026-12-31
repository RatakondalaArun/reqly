import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';
import 'rq_button.dart';

/// Row in the sidebar tree: folder or request.
class RqTreeRow extends StatefulWidget {
  const RqTreeRow({
    super.key,
    required this.label,
    this.depth = 0,
    this.method,
    this.icon,
    this.expanded,
    this.selected = false,
    this.onTap,
    this.onToggle,
    this.trailing,
    this.italic = false,
  });

  final String label;
  final int depth;
  final String? method;
  final IconData? icon;

  /// Null for leaves; true or false for folders.
  final bool? expanded;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onToggle;
  final Widget? trailing;
  final bool italic;

  @override
  State<RqTreeRow> createState() => _RqTreeRowState();
}

class _RqTreeRowState extends State<RqTreeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Semantics(
      button: true,
      selected: widget.selected,
      expanded: widget.expanded,
      label: widget.method == null ? widget.label : '${widget.method} ${widget.label}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap ?? widget.onToggle,
          child: Container(
            height: 28,
            margin: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            padding: EdgeInsets.only(left: RqSpace.s + widget.depth * 14.0, right: RqSpace.xs),
            decoration: BoxDecoration(
              color: widget.selected ? c.accentSoft : (_hover ? c.text.withValues(alpha: 0.05) : Colors.transparent),
              borderRadius: RqRadius.mAll,
            ),
            child: Row(
              children: [
                if (widget.expanded != null)
                  GestureDetector(
                    onTap: widget.onToggle,
                    child: Icon(
                      widget.expanded! ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                      size: 16,
                      color: c.faint,
                    ),
                  )
                else
                  const SizedBox(width: 4),
                const SizedBox(width: RqSpace.xs),
                if (widget.method != null)
                  RqMethodBadge(widget.method!, width: 40, fontSize: 10.5)
                else if (widget.icon != null) ...[
                  Icon(widget.icon, size: 15, color: c.muted),
                  const SizedBox(width: RqSpace.s),
                ],
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      fontSize: 12.5,
                      color: widget.selected ? c.text : c.muted,
                      fontStyle: widget.italic ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ),
                if (widget.trailing != null && _hover) widget.trailing!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Centered message for empty panels.
class RqEmptyState extends StatelessWidget {
  const RqEmptyState({super.key, required this.title, this.message, this.icon, this.actions = const []});

  final String title;
  final String? message;
  final IconData? icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(RqSpace.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 28, color: c.faint), const SizedBox(height: RqSpace.l)],
              Text(title, style: t.bodyStrong.copyWith(fontSize: 14), textAlign: TextAlign.center),
              if (message != null) ...[
                const SizedBox(height: RqSpace.s),
                Text(message!, style: t.caption, textAlign: TextAlign.center),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: RqSpace.xl),
                Wrap(spacing: RqSpace.m, runSpacing: RqSpace.m, alignment: WrapAlignment.center, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog frame: title, body, actions.
class RqDialog extends StatelessWidget {
  const RqDialog({super.key, required this.title, required this.child, this.actions = const [], this.width = 460});

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Dialog(
      backgroundColor: c.panel,
      insetPadding: const EdgeInsets.all(RqSpace.xxl),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(RqSpace.xxl, RqSpace.l, RqSpace.m, RqSpace.l),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: t.bodyStrong.copyWith(fontSize: 15))),
                  RqIconButton(icon: Icons.close, tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Divider(height: 1, color: c.line),
            Flexible(
              child: SingleChildScrollView(padding: const EdgeInsets.all(RqSpace.xxl), child: child),
            ),
            if (actions.isNotEmpty) ...[
              Divider(height: 1, color: c.line),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.xxl, vertical: RqSpace.l),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: RqSpace.m),
                      actions[i],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Inline notice bar (warning about TLS off, unresolved variables…).
class RqBanner extends StatelessWidget {
  const RqBanner({super.key, required this.message, this.color, this.icon = Icons.info_outline, this.action});

  final String message;
  final Color? color;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final fg = color ?? c.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.l, vertical: RqSpace.s),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.25))),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: RqSpace.s),
          Expanded(
            child: Text(message, style: t.caption.copyWith(color: fg)),
          ),
          ?action,
        ],
      ),
    );
  }
}
