import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// A [TextEditingController] that colours `{{name}}` references: known names
/// in the variable colour, unknown ones in the warning colour. With
/// [pathParams] on, `:name` and `{name}` path segments are coloured too.
class RqVariableController extends TextEditingController {
  RqVariableController({super.text, this.isKnown, this.pathParams = false});

  /// Returns whether a variable name resolves. Null treats every name as known.
  bool Function(String name)? isKnown;

  /// Colours URL path variables (`/users/:id`, `/users/{id}`).
  final bool pathParams;

  /// A `{{name}}` reference; group 1 is the name.
  static final RegExp refPattern = RegExp(r'\{\{\s*([^{}\s][^{}]*?)\s*\}\}');
  static final RegExp _path = RegExp(
    r'(?<=[^/]/)(?::[A-Za-z_][A-Za-z0-9_\-]*|\{[A-Za-z_][A-Za-z0-9_\-]*\})(?=[/.;?#]|$)',
  );

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final c = RqColors.of(context);
    final source = text;
    final hasPath = pathParams && (source.contains('/:') || source.contains('/{'));
    if ((!source.contains('{{') && !hasPath) || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final marks = <(int, int, Color)>[];
    for (final m in refPattern.allMatches(source)) {
      final name = m.group(1)!;
      final known = name.startsWith(r'$') || (isKnown?.call(name) ?? true);
      marks.add((m.start, m.end, known ? c.variable : c.variableMissing));
    }
    if (hasPath) {
      final queryAt = source.indexOf(RegExp('[?#]'));
      for (final m in _path.allMatches(source)) {
        if (queryAt >= 0 && m.start > queryAt) break;
        if (marks.any((r) => m.start < r.$2 && r.$1 < m.end)) continue;
        marks.add((m.start, m.end, c.accent));
      }
      marks.sort((a, b) => a.$1.compareTo(b.$1));
    }
    final spans = <TextSpan>[];
    var last = 0;
    for (final (start, end, color) in marks) {
      if (start > last) spans.add(TextSpan(text: source.substring(last, start)));
      spans.add(
        TextSpan(
          text: source.substring(start, end),
          style: TextStyle(color: color, backgroundColor: color.withValues(alpha: 0.12)),
        ),
      );
      last = end;
    }
    if (last < source.length) spans.add(TextSpan(text: source.substring(last)));
    return TextSpan(style: style, children: spans);
  }
}

/// Single-line input in Reqly style. Pass [mono] for anything typed as part
/// of a request (URLs, header values).
class RqTextField extends StatefulWidget {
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
    this.focusOutline = true,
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

  /// Draws the accent border on focus. Turn off when a parent shows focus.
  final bool focusOutline;

  @override
  State<RqTextField> createState() => _RqTextFieldState();
}

class _RqTextFieldState extends State<RqTextField> {
  FocusNode? _own;
  bool _focused = false;
  bool _hover = false;

  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(RqTextField old) {
    super.didUpdateWidget(old);
    final before = old.focusNode ?? _own;
    if (before != _focus) {
      before?.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
  }

  void _onFocus() {
    if (mounted && _focus.hasFocus != _focused) setState(() => _focused = _focus.hasFocus);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final w = widget;
    final single = w.maxLines == 1 || w.obscure;
    final base = w.mono ? t.code : t.body;

    if (!single) {
      OutlineInputBorder b(Color color) => OutlineInputBorder(
        borderRadius: RqRadius.mAll,
        borderSide: BorderSide(color: color),
      );
      return Semantics(
        label: w.semanticLabel ?? w.hint,
        textField: true,
        child: TextField(
          controller: w.controller,
          focusNode: _focus,
          autofocus: w.autofocus,
          readOnly: w.readOnly,
          onChanged: w.onChanged,
          maxLines: w.maxLines,
          expands: w.maxLines == null,
          textAlignVertical: TextAlignVertical.top,
          style: base,
          cursorWidth: 1.5,
          decoration: InputDecoration(
            hintText: w.hint,
            hintStyle: base.copyWith(color: c.faint),
            filled: !w.borderless,
            fillColor: c.raised,
            isDense: true,
            contentPadding: const EdgeInsets.all(RqSpace.m),
            border: b(w.borderless ? Colors.transparent : c.line),
            enabledBorder: b(w.borderless ? Colors.transparent : c.line),
            focusedBorder: b(w.focusOutline ? c.accent : (w.borderless ? Colors.transparent : c.line)),
          ),
        ),
      );
    }

    // Single line: the box is drawn here and a collapsed field is centred in
    // it, so text sits exactly in the middle at every height and font.
    final style = base.copyWith(height: 1.25, leadingDistribution: TextLeadingDistribution.even);
    final borderColor = _focused && w.focusOutline
        ? c.accent
        : (w.borderless ? (_hover && !w.readOnly ? c.line : Colors.transparent) : c.line);
    return Semantics(
      label: w.semanticLabel ?? w.hint,
      textField: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: _focus.requestFocus,
          child: AnimatedContainer(
            duration: RqMotion.fast,
            height: w.height,
            decoration: BoxDecoration(
              color: w.borderless ? Colors.transparent : c.raised,
              borderRadius: RqRadius.mAll,
              border: Border.all(color: borderColor),
            ),
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m - 1),
            child: Row(
              children: [
                if (w.prefix != null) w.prefix!,
                Expanded(
                  child: TextField(
                    controller: w.controller,
                    focusNode: _focus,
                    autofocus: w.autofocus,
                    obscureText: w.obscure,
                    readOnly: w.readOnly,
                    onChanged: w.onChanged,
                    onSubmitted: w.onSubmitted,
                    style: style,
                    cursorWidth: 1.5,
                    cursorHeight: style.fontSize! + 3,
                    // Every border state is cleared: the app theme's
                    // inputDecorationTheme would otherwise draw a second box.
                    decoration: InputDecoration(
                      hintText: w.hint,
                      hintStyle: style.copyWith(color: c.faint),
                      isCollapsed: true,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (w.suffix != null) w.suffix!,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
