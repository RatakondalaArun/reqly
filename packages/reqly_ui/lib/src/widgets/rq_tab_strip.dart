import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';
import 'rq_button.dart';
import 'rq_focus.dart';

@immutable
class RqTabItem {
  const RqTabItem({
    required this.id,
    required this.title,
    required this.method,
    this.dirty = false,
    this.italic = false,
  });

  final String id;
  final String title;
  final String method;

  /// Shows a dot: the tab has unsaved changes.
  final bool dirty;

  /// For quick (unsaved) requests.
  final bool italic;
}

/// Horizontal request tabs with close buttons and a trailing + button.
class RqTabStrip extends StatelessWidget {
  const RqTabStrip({
    super.key,
    required this.tabs,
    required this.activeId,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
    this.newTooltip = 'New request',
  });

  final List<RqTabItem> tabs;
  final String? activeId;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onClose;
  final VoidCallback onNew;
  final String newTooltip;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    return Container(
      height: RqSize.tabBar,
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Flexible(
            child: ListView(
              scrollDirection: Axis.horizontal,
              shrinkWrap: true,
              children: [
                for (final tab in tabs)
                  _Tab(
                    item: tab,
                    active: tab.id == activeId,
                    onTap: () => onSelect(tab.id),
                    onClose: () => onClose(tab.id),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.xs),
            child: RqIconButton(icon: Icons.add, tooltip: newTooltip, onPressed: onNew),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  const _Tab({required this.item, required this.active, required this.onTap, required this.onClose});

  final RqTabItem item;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final item = widget.item;
    return Semantics(
      selected: widget.active,
      button: true,
      label: '${item.method} ${item.title}${item.dirty ? ', unsaved' : ''}',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          onTap: widget.onTap,
          onTertiaryTapUp: (_) => widget.onClose(),
          child: RqFocusRing(
            focused: _focus,
            radius: BorderRadius.zero,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 220, minWidth: 120),
              padding: const EdgeInsets.only(left: RqSpace.l, right: RqSpace.s),
              decoration: BoxDecoration(
                color: widget.active ? c.panel : (_hover ? c.panel.withValues(alpha: 0.5) : Colors.transparent),
                border: Border(
                  right: BorderSide(color: c.line),
                  top: BorderSide(color: widget.active ? c.accent : Colors.transparent, width: 2),
                ),
              ),
              child: Row(
                children: [
                  RqMethodBadge(item.method, width: null, fontSize: 10.5),
                  const SizedBox(width: RqSpace.s),
                  Flexible(
                    child: Text(
                      item.title,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: t.body.copyWith(
                        fontSize: 12.5,
                        color: widget.active ? c.text : c.muted,
                        fontStyle: item.italic ? FontStyle.italic : FontStyle.normal,
                      ),
                    ),
                  ),
                  const SizedBox(width: RqSpace.m),
                  SizedBox(
                    width: 22,
                    child: item.dirty && !_hover
                        ? Center(
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(color: c.muted, shape: BoxShape.circle),
                            ),
                          )
                        : (_hover || widget.active)
                        ? RqIconButton(icon: Icons.close, tooltip: 'Close tab', size: 22, onPressed: widget.onClose)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
