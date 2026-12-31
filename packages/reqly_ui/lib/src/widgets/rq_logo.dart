import 'package:material_ui/material_ui.dart';

/// The Reqly logo: a solid R with a round counter, the same shape as
/// `design/logo/reqly-mark.svg`.
///
/// With [tile] (the default) it is the app icon: a white R on the indigo
/// tile. Without it, the R alone in [color] (the theme accent by default).
class RqLogo extends StatelessWidget {
  const RqLogo({super.key, this.size = 16, this.tile = true, this.color});

  /// Height in logical pixels. A tile is square; a bare R is narrower.
  final double size;
  final bool tile;
  final Color? color;

  static const box = Rect.fromLTWH(362, 300, 318, 424);

  /// The app icon gradient, top left to bottom right.
  static const gradient = [Color(0xFF5A73F5), Color(0xFF2A3CB4)];

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Reqly',
    child: CustomPaint(
      size: tile ? Size.square(size) : Size(size * box.width / box.height, size),
      painter: _LogoPainter(tile: tile, color: color ?? Theme.of(context).colorScheme.primary),
    ),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter({required this.tile, required this.color});

  final bool tile;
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
    if (!tile) {
      const box = RqLogo.box;
      canvas
        ..scale(size.height / box.height)
        ..translate(-box.left, -box.top)
        ..drawPath(_r, Paint()..color = color);
      return;
    }
    // As reqly-icon-flat.svg: the tile fills the box, the R at 1.2x its
    // icon size, centred.
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.width * 0.2245)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: RqLogo.gradient,
        ).createShader(rect),
    );
    final s = size.width / 976; // the flat tile spans 24..1000 of 1024
    canvas
      ..scale(s)
      ..translate(-24, -24)
      ..translate(512, 512)
      ..scale(1.2)
      ..translate(-512, -512)
      ..drawPath(_r, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.color != color || old.tile != tile;
}
