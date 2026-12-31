import 'package:flutter/widgets.dart';

/// Spacing scale.
abstract final class RqSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 6;
  static const double m = 8;
  static const double l = 12;
  static const double xl = 16;
  static const double xxl = 20;
  static const double xxxl = 28;
}

/// Corner radii.
abstract final class RqRadius {
  static const double s = 4;
  static const double m = 6;
  static const double l = 8;
  static const double xl = 12;

  static const BorderRadius sAll = BorderRadius.all(Radius.circular(s));
  static const BorderRadius mAll = BorderRadius.all(Radius.circular(m));
  static const BorderRadius lAll = BorderRadius.all(Radius.circular(l));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
}

/// Control heights and fixed layout sizes.
abstract final class RqSize {
  static const double controlCompact = 28;
  static const double control = 32;
  static const double controlLarge = 38;
  static const double sidebar = 256;
  static const double titleBar = 40;
  static const double tabBar = 36;
  static const double statusBar = 24;

  /// Below this width the request and response panes stack.
  static const double stackBreakpoint = 1100;
}

/// Durations for motion.
abstract final class RqMotion {
  /// True when the system asks for less motion. The app sets it from
  /// [MediaQueryData.disableAnimations]; every duration below is then zero.
  static bool reduced = false;

  static Duration get fast => reduced ? Duration.zero : const Duration(milliseconds: 120);
  static Duration get normal => reduced ? Duration.zero : const Duration(milliseconds: 180);
}

/// Font families bundled with reqly_ui.
abstract final class RqFonts {
  static const String package = 'reqly_ui';
  static const String sans = 'Inter';
  static const String mono = 'JetBrainsMono';
}
