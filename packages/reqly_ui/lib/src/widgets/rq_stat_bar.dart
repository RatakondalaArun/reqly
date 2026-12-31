import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// A run summary: passed, failed, total time, a note, trailing actions and a
/// thin progress line ([progress] 0–1, null hides it).
class RqStatBar extends StatelessWidget {
  const RqStatBar({
    super.key,
    required this.passed,
    required this.failed,
    required this.total,
    this.note,
    this.progress,
    this.trailing = const [],
  });

  final int passed;
  final int failed;

  /// Total time, already formatted.
  final String total;
  final String? note;
  final double? progress;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    Widget stat(String value, String label, Color color) => Padding(
      padding: const EdgeInsets.only(right: RqSpace.xl),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: value,
              style: t.bodyStrong.copyWith(color: color, fontSize: 15),
            ),
            TextSpan(text: ' $label', style: t.caption),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
          child: Row(
            children: [
              stat('$passed', 'passed', c.success),
              stat('$failed', 'failed', failed > 0 ? c.danger : c.muted),
              stat(total, 'total', c.text),
              if (note != null)
                Flexible(
                  child: Text(note!, style: t.caption, overflow: TextOverflow.ellipsis),
                ),
              const Spacer(),
              ...trailing,
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child: progress == null
              ? ColoredBox(color: c.line)
              : LinearProgressIndicator(
                  value: progress!.clamp(0, 1),
                  minHeight: 2,
                  backgroundColor: c.line,
                  color: failed > 0 ? c.danger : c.success,
                ),
        ),
      ],
    );
  }
}
