import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_button.dart';

enum RqReportTone { ok, warn, bad }

/// One line of an [RqCompatReport]: what, and what was done about it.
@immutable
class RqReportRow {
  const RqReportRow(this.tone, this.text, {this.note});

  final RqReportTone tone;
  final String text;
  final String? note;
}

/// A compatibility report: a coloured dot, the text and a note per row.
class RqCompatReport extends StatelessWidget {
  const RqCompatReport({super.key, required this.rows});

  final List<RqReportRow> rows;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in rows)
          Container(
            padding: const EdgeInsets.symmetric(vertical: RqSpace.s),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: switch (r.tone) {
                        RqReportTone.ok => c.success,
                        RqReportTone.warn => c.warning,
                        RqReportTone.bad => c.danger,
                      },
                    ),
                  ),
                ),
                const SizedBox(width: RqSpace.m),
                Expanded(child: Text(r.text, style: t.body)),
                if (r.note != null) ...[
                  const SizedBox(width: RqSpace.m),
                  Flexible(
                    child: Text(
                      r.note!,
                      style: t.caption.copyWith(color: c.faint),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// A dashed box to choose a file, with an optional "paste its text" link.
class RqFileDropZone extends StatelessWidget {
  const RqFileDropZone({super.key, required this.onChoose, this.onPaste, required this.detail});

  final VoidCallback onChoose;
  final VoidCallback? onPaste;

  /// The formats and size limit, shown under the actions.
  final String detail;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return CustomPaint(
      painter: _DashedBorder(c.lineStrong),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.xl, vertical: RqSpace.xxl),
        decoration: BoxDecoration(color: c.raised, borderRadius: RqRadius.lAll),
        child: Column(
          children: [
            Icon(Icons.upload_file_outlined, size: 22, color: c.muted),
            const SizedBox(height: RqSpace.m),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: RqSpace.s,
              children: [
                RqButton(label: 'Choose a file…', variant: RqButtonVariant.primary, onPressed: onChoose),
                if (onPaste != null)
                  RqButton(label: 'Paste its text', variant: RqButtonVariant.ghost, onPressed: onPaste),
              ],
            ),
            const SizedBox(height: RqSpace.m),
            Text(detail, style: t.caption, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(RqRadius.l)));
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
