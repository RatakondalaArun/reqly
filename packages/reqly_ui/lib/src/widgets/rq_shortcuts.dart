import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';

/// One shortcut: what it does and its keys, such as `⌘K`.
@immutable
class RqShortcut {
  const RqShortcut(this.label, this.keys);

  final String label;
  final String keys;
}

@immutable
class RqShortcutGroup {
  const RqShortcutGroup(this.title, this.shortcuts);

  final String title;
  final List<RqShortcut> shortcuts;
}

/// Shortcuts in titled groups, two columns per group.
class RqShortcutSheet extends StatelessWidget {
  const RqShortcutSheet({super.key, required this.groups});

  final List<RqShortcutGroup> groups;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    Widget cell(RqShortcut s) => Container(
      padding: const EdgeInsets.symmetric(vertical: RqSpace.xs + 1),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(s.label, style: t.body, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: RqSpace.s),
          // Ctrl+Shift+… labels are long: shrink them rather than overflow.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: RqKbd(s.keys)),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: RqSpace.m, bottom: RqSpace.xs),
            child: Text(g.title.toUpperCase(), style: t.label),
          ),
          for (var i = 0; i < g.shortcuts.length; i += 2)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cell(g.shortcuts[i])),
                const SizedBox(width: RqSpace.xxl),
                Expanded(child: i + 1 < g.shortcuts.length ? cell(g.shortcuts[i + 1]) : const SizedBox()),
              ],
            ),
        ],
      ],
    );
  }
}
