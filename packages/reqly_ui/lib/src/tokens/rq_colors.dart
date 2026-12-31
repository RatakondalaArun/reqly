import 'package:material_ui/material_ui.dart';

/// Reqly colour tokens. Read with `RqColors.of(context)`.
@immutable
class RqColors extends ThemeExtension<RqColors> {
  const RqColors({
    required this.bg,
    required this.panel,
    required this.raised,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.methodGet,
    required this.methodPost,
    required this.methodPut,
    required this.methodPatch,
    required this.methodDelete,
    required this.methodHead,
    required this.methodOptions,
    required this.syntaxKey,
    required this.syntaxString,
    required this.syntaxNumber,
    required this.syntaxBool,
    required this.syntaxPunct,
    required this.variable,
    required this.variableMissing,
  });

  static const RqColors dark = RqColors(
    bg: Color(0xFF0C0E11),
    panel: Color(0xFF111418),
    raised: Color(0xFF181C21),
    line: Color(0xFF22272E),
    lineStrong: Color(0xFF2E343C),
    text: Color(0xFFE6E8EB),
    muted: Color(0xFF9AA2AD),
    faint: Color(0xFF7D858F),
    accent: Color(0xFF8EA6FF),
    onAccent: Color(0xFF0C0E11),
    accentSoft: Color(0x248EA6FF),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    info: Color(0xFF60A5FA),
    methodGet: Color(0xFF4ADE80),
    methodPost: Color(0xFFFBBF24),
    methodPut: Color(0xFF60A5FA),
    methodPatch: Color(0xFFC084FC),
    methodDelete: Color(0xFFF87171),
    methodHead: Color(0xFF9AA2AD),
    methodOptions: Color(0xFF2DD4BF),
    syntaxKey: Color(0xFF8EA6FF),
    syntaxString: Color(0xFF86EFAC),
    syntaxNumber: Color(0xFFFCD34D),
    syntaxBool: Color(0xFFD8B4FE),
    syntaxPunct: Color(0xFF9AA2AD),
    variable: Color(0xFF8EA6FF),
    variableMissing: Color(0xFFF87171),
  );

  static const RqColors light = RqColors(
    bg: Color(0xFFF3F4F6),
    panel: Color(0xFFFFFFFF),
    raised: Color(0xFFF6F7F9),
    line: Color(0xFFE3E6EA),
    lineStrong: Color(0xFFCDD2D9),
    text: Color(0xFF14171B),
    muted: Color(0xFF59616C),
    faint: Color(0xFF68707A),
    accent: Color(0xFF3550D8),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0x1A3550D8),
    success: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    danger: Color(0xFFB91C1C),
    info: Color(0xFF1D4ED8),
    methodGet: Color(0xFF15803D),
    methodPost: Color(0xFFB45309),
    methodPut: Color(0xFF1D4ED8),
    methodPatch: Color(0xFF7E22CE),
    methodDelete: Color(0xFFB91C1C),
    methodHead: Color(0xFF4B5563),
    methodOptions: Color(0xFF0F766E),
    syntaxKey: Color(0xFF3550D8),
    syntaxString: Color(0xFF15803D),
    syntaxNumber: Color(0xFFB45309),
    syntaxBool: Color(0xFF7E22CE),
    syntaxPunct: Color(0xFF59616C),
    variable: Color(0xFF3550D8),
    variableMissing: Color(0xFFB91C1C),
  );

  final Color bg;
  final Color panel;
  final Color raised;
  final Color line;
  final Color lineStrong;
  final Color text;
  final Color muted;
  final Color faint;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color methodGet;
  final Color methodPost;
  final Color methodPut;
  final Color methodPatch;
  final Color methodDelete;
  final Color methodHead;
  final Color methodOptions;
  final Color syntaxKey;
  final Color syntaxString;
  final Color syntaxNumber;
  final Color syntaxBool;
  final Color syntaxPunct;
  final Color variable;
  final Color variableMissing;

  static RqColors of(BuildContext context) =>
      Theme.of(context).extension<RqColors>() ?? (Theme.of(context).brightness == Brightness.dark ? dark : light);

  /// Colour for an HTTP method name such as `GET`.
  Color method(String name) => switch (name.toUpperCase()) {
    'GET' => methodGet,
    'POST' => methodPost,
    'PUT' => methodPut,
    'PATCH' => methodPatch,
    'DELETE' => methodDelete,
    'HEAD' => methodHead,
    'OPTIONS' => methodOptions,
    _ => muted,
  };

  /// Colour for an HTTP status code.
  Color status(int code) {
    if (code >= 500) return danger;
    if (code >= 400) return warning;
    if (code >= 300) return info;
    if (code >= 200) return success;
    return muted;
  }

  @override
  RqColors copyWith({Color? accent, Color? onAccent}) => RqColors(
    bg: bg,
    panel: panel,
    raised: raised,
    line: line,
    lineStrong: lineStrong,
    text: text,
    muted: muted,
    faint: faint,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentSoft: accentSoft,
    success: success,
    warning: warning,
    danger: danger,
    info: info,
    methodGet: methodGet,
    methodPost: methodPost,
    methodPut: methodPut,
    methodPatch: methodPatch,
    methodDelete: methodDelete,
    methodHead: methodHead,
    methodOptions: methodOptions,
    syntaxKey: syntaxKey,
    syntaxString: syntaxString,
    syntaxNumber: syntaxNumber,
    syntaxBool: syntaxBool,
    syntaxPunct: syntaxPunct,
    variable: variable,
    variableMissing: variableMissing,
  );

  @override
  RqColors lerp(RqColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return RqColors(
      bg: l(bg, other.bg),
      panel: l(panel, other.panel),
      raised: l(raised, other.raised),
      line: l(line, other.line),
      lineStrong: l(lineStrong, other.lineStrong),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentSoft: l(accentSoft, other.accentSoft),
      success: l(success, other.success),
      warning: l(warning, other.warning),
      danger: l(danger, other.danger),
      info: l(info, other.info),
      methodGet: l(methodGet, other.methodGet),
      methodPost: l(methodPost, other.methodPost),
      methodPut: l(methodPut, other.methodPut),
      methodPatch: l(methodPatch, other.methodPatch),
      methodDelete: l(methodDelete, other.methodDelete),
      methodHead: l(methodHead, other.methodHead),
      methodOptions: l(methodOptions, other.methodOptions),
      syntaxKey: l(syntaxKey, other.syntaxKey),
      syntaxString: l(syntaxString, other.syntaxString),
      syntaxNumber: l(syntaxNumber, other.syntaxNumber),
      syntaxBool: l(syntaxBool, other.syntaxBool),
      syntaxPunct: l(syntaxPunct, other.syntaxPunct),
      variable: l(variable, other.variable),
      variableMissing: l(variableMissing, other.variableMissing),
    );
  }
}
