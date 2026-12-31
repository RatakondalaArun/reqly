import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// One entry of an [showRqMenu] menu.
sealed class RqMenuEntry {
  const RqMenuEntry();
}

class RqMenuItem extends RqMenuEntry {
  const RqMenuItem(
    this.label,
    this.onSelected, {
    this.shortcut,
    this.icon,
    this.leading,
    this.checked = false,
    this.danger = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onSelected;

  /// Shown on the right, such as `F2` or `⌘D`. Display only.
  final String? shortcut;
  final IconData? icon;

  /// Drawn in place of [icon], such as a colour dot.
  final Widget? leading;

  /// Shows a check mark on the right.
  final bool checked;
  final bool danger;
  final bool enabled;
}

class RqMenuDivider extends RqMenuEntry {
  const RqMenuDivider();
}

/// A section heading inside a menu.
class RqMenuLabel extends RqMenuEntry {
  const RqMenuLabel(this.text);

  final String text;
}

/// Opens a compact menu at [position] (global coordinates), such as the
/// pointer for a right-click. Arrow keys, Enter and Esc work.
Future<void> showRqMenu(BuildContext context, Offset position, List<RqMenuEntry> entries) async {
  final c = RqColors.of(context);
  final t = RqText.of(context);
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final local = overlay.globalToLocal(position);
  VoidCallback? chosen;
  await showMenu<void>(
    context: context,
    position: RelativeRect.fromRect(local & Size.zero, Offset.zero & overlay.size),
    color: c.panel,
    elevation: 8,
    constraints: const BoxConstraints(minWidth: 200, maxWidth: 280),
    shape: RoundedRectangleBorder(
      borderRadius: RqRadius.lAll,
      side: BorderSide(color: c.line),
    ),
    menuPadding: const EdgeInsets.all(RqSpace.xs),
    items: [
      for (final e in entries)
        switch (e) {
          RqMenuDivider() => const PopupMenuDivider(height: 9),
          RqMenuLabel(:final text) => PopupMenuItem<void>(
            enabled: false,
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            child: Text(text.toUpperCase(), style: t.label),
          ),
          RqMenuItem() => PopupMenuItem<void>(
            enabled: e.enabled,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            onTap: () => chosen = e.onSelected,
            child: Row(
              children: [
                if (e.leading != null) ...[
                  SizedBox(width: 15, child: Center(child: e.leading)),
                  const SizedBox(width: RqSpace.s),
                ] else if (e.icon != null) ...[
                  Icon(e.icon, size: 15, color: e.danger ? c.danger : c.muted),
                  const SizedBox(width: RqSpace.s),
                ],
                Expanded(
                  child: Text(
                    e.label,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      fontSize: 12.5,
                      color: !e.enabled ? c.faint : (e.danger ? c.danger : c.text),
                    ),
                  ),
                ),
                if (e.shortcut != null) ...[
                  const SizedBox(width: RqSpace.l),
                  Text(e.shortcut!, style: t.caption.copyWith(color: c.faint, fontSize: 11)),
                ],
                if (e.checked) ...[const SizedBox(width: RqSpace.s), Icon(Icons.check, size: 14, color: c.accent)],
              ],
            ),
          ),
        },
    ],
  );
  // Run after the menu route is gone, so the action can open dialogs.
  chosen?.call();
}
