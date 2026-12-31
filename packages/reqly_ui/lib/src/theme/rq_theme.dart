import 'package:material_ui/material_ui.dart';

import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// Text styles. Read with `RqText.of(context)`.
@immutable
class RqText extends ThemeExtension<RqText> {
  const RqText({
    required this.title,
    required this.body,
    required this.bodyStrong,
    required this.caption,
    required this.label,
    required this.code,
    required this.codeSmall,
  });

  factory RqText.from(RqColors c) {
    const sans = TextStyle(fontFamily: RqFonts.sans, package: RqFonts.package, height: 1.35, letterSpacing: 0);
    // Symbols JetBrains Mono lacks, such as ↵, come from the bundled Inter
    // rather than whatever the OS has.
    const mono = TextStyle(
      fontFamily: RqFonts.mono,
      package: RqFonts.package,
      fontFamilyFallback: [RqFonts.sans],
      height: 1.45,
      letterSpacing: 0,
    );
    return RqText(
      title: sans.copyWith(fontSize: 18, fontWeight: FontWeight.w600, color: c.text),
      body: sans.copyWith(fontSize: 13, fontWeight: FontWeight.w400, color: c.text),
      bodyStrong: sans.copyWith(fontSize: 13, fontWeight: FontWeight.w500, color: c.text),
      caption: sans.copyWith(fontSize: 12, fontWeight: FontWeight.w400, color: c.muted),
      label: sans.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: c.faint, letterSpacing: 0.6),
      code: mono.copyWith(fontSize: 12.5, color: c.text),
      codeSmall: mono.copyWith(fontSize: 11.5, color: c.muted),
    );
  }

  final TextStyle title;
  final TextStyle body;
  final TextStyle bodyStrong;
  final TextStyle caption;

  /// Section label. Show it in upper case.
  final TextStyle label;
  final TextStyle code;
  final TextStyle codeSmall;

  static RqText of(BuildContext context) => Theme.of(context).extension<RqText>() ?? RqText.from(RqColors.of(context));

  @override
  RqText copyWith() => this;

  @override
  RqText lerp(RqText? other, double t) {
    if (other == null) return this;
    TextStyle l(TextStyle a, TextStyle b) => TextStyle.lerp(a, b, t)!;
    return RqText(
      title: l(title, other.title),
      body: l(body, other.body),
      bodyStrong: l(bodyStrong, other.bodyStrong),
      caption: l(caption, other.caption),
      label: l(label, other.label),
      code: l(code, other.code),
      codeSmall: l(codeSmall, other.codeSmall),
    );
  }
}

/// Builds Material 3 themes from Reqly tokens.
abstract final class RqTheme {
  static ThemeData light() => build(Brightness.light);

  static ThemeData dark() => build(Brightness.dark);

  static ThemeData build(Brightness brightness) {
    final c = brightness == Brightness.dark ? RqColors.dark : RqColors.light;
    final t = RqText.from(c);
    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      secondary: c.accent,
      onSecondary: c.onAccent,
      error: c.danger,
      onError: c.onAccent,
      surface: c.panel,
      onSurface: c.text,
      onSurfaceVariant: c.muted,
      surfaceContainerLowest: c.bg,
      surfaceContainerLow: c.bg,
      surfaceContainer: c.panel,
      surfaceContainerHigh: c.raised,
      surfaceContainerHighest: c.raised,
      outline: c.lineStrong,
      outlineVariant: c.line,
    );
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: RqRadius.mAll,
      borderSide: BorderSide(color: color),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.panel,
      dividerColor: c.line,
      fontFamily: RqFonts.sans,
      package: RqFonts.package,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      splashFactory: NoSplash.splashFactory,
      hoverColor: c.text.withValues(alpha: 0.05),
      focusColor: c.accent.withValues(alpha: 0.12),
      highlightColor: Colors.transparent,
      textTheme: TextTheme(
        titleLarge: t.title,
        titleMedium: t.bodyStrong.copyWith(fontSize: 15),
        bodyLarge: t.body,
        bodyMedium: t.body,
        bodySmall: t.caption,
        labelLarge: t.bodyStrong,
        labelMedium: t.caption,
        labelSmall: t.label,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.28),
      ),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: c.raised,
        hintStyle: t.body.copyWith(color: c.faint),
        contentPadding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.m),
        border: border(c.line),
        enabledBorder: border(c.line),
        focusedBorder: border(c.accent),
        errorBorder: border(c.danger),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: c.raised,
          borderRadius: RqRadius.sAll,
          border: Border.all(color: c.lineStrong),
        ),
        textStyle: t.caption.copyWith(color: c.text),
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.xs),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        thumbColor: WidgetStatePropertyAll(c.lineStrong),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.raised,
        textStyle: t.body,
        shape: RoundedRectangleBorder(
          borderRadius: RqRadius.lAll,
          side: BorderSide(color: c.lineStrong),
        ),
        elevation: 8,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.panel,
        shape: RoundedRectangleBorder(
          borderRadius: RqRadius.xlAll,
          side: BorderSide(color: c.lineStrong),
        ),
      ),
      extensions: [c, t],
    );
  }
}
