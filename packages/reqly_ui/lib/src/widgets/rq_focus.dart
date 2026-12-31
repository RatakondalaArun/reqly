import 'package:material_ui/material_ui.dart';

import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// The keyboard focus indicator: a 2 px accent outline drawn over [child], so
/// showing it never moves anything. Every focusable Reqly control uses it.
class RqFocusRing extends StatelessWidget {
  const RqFocusRing({super.key, required this.focused, required this.child, this.radius = RqRadius.mAll});

  final bool focused;
  final Widget child;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: focused
        ? BoxDecoration(
            border: Border.all(color: RqColors.of(context).accent, width: 2),
            borderRadius: radius,
          )
        : const BoxDecoration(),
    child: child,
  );
}
