import 'package:material_ui/material_ui.dart';

/// The Reqly mark: a solid R with a round counter, the same shape as
/// `design/logo/reqly-mark.svg`. [color] defaults to the theme accent.
class RqLogo extends StatelessWidget {
  const RqLogo({super.key, this.size = 16, this.color});

  /// Height in logical pixels; the width follows the R's proportions.
  final double size;
  final Color? color;

  static const _box = Rect.fromLTWH(362, 300, 318, 424);

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Reqly',
    child: CustomPaint(
      size: Size(size * _box.width / _box.height, size),
      painter: _LogoPainter(color ?? Theme.of(context).colorScheme.primary),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.color);

  final Color color;

  /// The R on the 1024 grid of the SVG, counter cut out.
  static final Path _r = Path()
    ..fillType = PathFillType.evenOdd
    ..moveTo(362, 300)
    ..lineTo(540, 300)
    ..arcToPoint(const Offset(586, 572), radius: const Radius.circular(140))
    ..lineTo(680, 724)
    ..lineTo(558, 724)
    ..lineTo(474, 580)
    ..lineTo(474, 724)
    ..lineTo(362, 724)
    ..close()
    ..addOval(Rect.fromCircle(center: const Offset(530, 440), radius: 48));

  @override
  void paint(Canvas canvas, Size size) {
    const box = RqLogo._box;
    canvas
      ..scale(size.height / box.height)
      ..translate(-box.left, -box.top)
      ..drawPath(
        _r,
        Paint()
          ..color = color
          ..isAntiAlias = true,
      );
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.color != color;
}
