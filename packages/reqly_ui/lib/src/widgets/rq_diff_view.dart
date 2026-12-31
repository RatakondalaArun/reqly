import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

enum RqDiffKind { same, added, removed, fold }

/// One row of a unified diff. A [RqDiffKind.fold] row stands for
/// [foldCount] unchanged lines and expands when tapped.
@immutable
class RqDiffRow {
  const RqDiffRow(this.kind, this.text, {this.oldNo, this.newNo, this.foldCount = 0});

  final RqDiffKind kind;
  final String text;
  final int? oldNo;
  final int? newNo;
  final int foldCount;
}

/// A virtualized unified diff with old and new line numbers and +/- marks.
class RqDiffView extends StatelessWidget {
  const RqDiffView({super.key, required this.rows, this.onExpand});

  final List<RqDiffRow> rows;

  /// Called with the index of a fold row the user tapped.
  final ValueChanged<int>? onExpand;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final mono = t.code.copyWith(fontSize: 12, height: 1.0);
    final gutter = mono.copyWith(color: c.faint);
    final addBg = c.success.withValues(alpha: 0.10);
    final delBg = c.danger.withValues(alpha: 0.09);
    return Container(
      decoration: BoxDecoration(
        borderRadius: RqRadius.mAll,
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListView.builder(
        itemCount: rows.length,
        itemExtent: 22,
        itemBuilder: (context, i) {
          final r = rows[i];
          if (r.kind == RqDiffKind.fold) {
            return Semantics(
              button: true,
              label: 'Show ${r.foldCount} unchanged lines',
              child: InkWell(
                onTap: onExpand == null ? null : () => onExpand!(i),
                child: Container(
                  color: c.raised,
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.unfold_more, size: 14, color: c.muted),
                      const SizedBox(width: RqSpace.xs),
                      Text('${r.foldCount} unchanged line${r.foldCount == 1 ? '' : 's'}', style: t.caption),
                    ],
                  ),
                ),
              ),
            );
          }
          final (bg, mark, markColor) = switch (r.kind) {
            RqDiffKind.added => (addBg, '+', c.success),
            RqDiffKind.removed => (delBg, '−', c.danger),
            _ => (Colors.transparent, ' ', c.faint),
          };
          return Semantics(
            label: switch (r.kind) {
              RqDiffKind.added => 'Added, new line ${r.newNo}: ${r.text}',
              RqDiffKind.removed => 'Removed, old line ${r.oldNo}: ${r.text}',
              _ => 'Line ${r.newNo}: ${r.text}',
            },
            excludeSemantics: true,
            child: Container(
              color: bg,
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text('${r.oldNo ?? ''}', style: gutter, textAlign: TextAlign.right),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text('${r.newNo ?? ''}', style: gutter, textAlign: TextAlign.right),
                  ),
                  SizedBox(
                    width: 20,
                    child: Text(
                      mark,
                      style: mono.copyWith(color: markColor),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Expanded(
                    child: Text(r.text, style: mono, maxLines: 1, overflow: TextOverflow.clip, softWrap: false),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
