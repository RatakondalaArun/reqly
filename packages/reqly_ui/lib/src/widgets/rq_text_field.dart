import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// A [TextEditingController] that colours `{{name}}` references: known names
/// in the variable colour, unknown ones in the warning colour.
class RqVariableController extends TextEditingController {
  RqVariableController({super.text, this.isKnown});

  /// Returns whether a variable name resolves. Null treats every name as known.
  bool Function(String name)? isKnown;

  static final RegExp _ref = RegExp(r'\{\{\s*([^{}\s][^{}]*?)\s*\}\}');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final c = RqColors.of(context);
    final source = text;
    if (!source.contains('{{') || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _ref.allMatches(source)) {
      if (m.start > last) spans.add(TextSpan(text: source.substring(last, m.start)));
      final name = m.group(1)!;
      final known = name.startsWith(r'$') || (isKnown?.call(name) ?? true);
      final color = known ? c.variable : c.variableMissing;
      spans.add(
        TextSpan(
          text: m.group(0),
          style: TextStyle(color: color, backgroundColor: color.withValues(alpha: 0.12)),
        ),
      );
      last = m.end;
    }
    if (last < source.length) spans.add(TextSpan(text: source.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}

/// Single-line input in Reqly style. Pass [mono] for anything typed as part
/// of a request (URLs, header values).
class RqTextField extends StatelessWidget {
  const RqTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.hint,
    this.onChanged,
    this.onSubmitted,
    this.mono = false,
    this.obscure = false,
    this.autofocus = false,
    this.height = RqSize.control,
    this.prefix,
    this.suffix,
    this.semanticLabel,
    this.borderless = false,
    this.maxLines = 1,
    this.readOnly = false,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool mono;
  final bool obscure;
  final bool autofocus;
  final double height;
  final Widget? prefix;
  final Widget? suffix;
  final String? semanticLabel;

  /// For cells inside a table: no fill and no border until focused.
  final bool borderless;
  final int? maxLines;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final style = mono ? t.code : t.body;
    OutlineInputBorder b(Color color) => OutlineInputBorder(
      borderRadius: RqRadius.mAll,
      borderSide: BorderSide(color: color),
    );
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      obscureText: obscure,
      readOnly: readOnly,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      maxLines: obscure ? 1 : maxLines,
      style: style,
      cursorWidth: 1.5,
      cursorHeight: style.fontSize! + 4,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: style.copyWith(color: c.faint),
        filled: !borderless,
        fillColor: c.raised,
        isDense: true,
        prefixIcon: prefix,
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: suffix,
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        contentPadding: EdgeInsets.symmetric(
          horizontal: RqSpace.m,
          vertical: maxLines == 1 ? (height - style.fontSize! * 1.45) / 2 - 1 : RqSpace.m,
        ),
        border: borderless ? b(Colors.transparent) : b(c.line),
        enabledBorder: borderless ? b(Colors.transparent) : b(c.line),
        focusedBorder: b(c.accent),
      ),
    );
    return Semantics(
      label: semanticLabel ?? hint,
      textField: true,
      child: maxLines == 1 ? SizedBox(height: height, child: field) : field,
    );
  }
}
