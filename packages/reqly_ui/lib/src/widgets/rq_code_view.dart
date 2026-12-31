import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

enum RqCodeLanguage { plain, json, xml }

/// Token kinds produced by [highlightLine].
enum RqTokenKind { plain, key, string, number, boolean, punct, tag }

/// Splits one line into coloured runs. Line-local, so it works on any
/// visible slice of a large document.
List<(String, RqTokenKind)> highlightLine(String line, RqCodeLanguage lang) {
  if (lang == RqCodeLanguage.plain || line.isEmpty) return [(line, RqTokenKind.plain)];
  if (lang == RqCodeLanguage.xml) {
    final out = <(String, RqTokenKind)>[];
    var last = 0;
    for (final m in RegExp(r'<[^>]*>').allMatches(line)) {
      if (m.start > last) out.add((line.substring(last, m.start), RqTokenKind.plain));
      out.add((m.group(0)!, RqTokenKind.tag));
      last = m.end;
    }
    if (last < line.length) out.add((line.substring(last), RqTokenKind.plain));
    return out;
  }
  final out = <(String, RqTokenKind)>[];
  final re = RegExp(r'("(?:[^"\\]|\\.)*")(\s*:)?|(-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|(true|false|null)|([{}\[\],:])');
  var last = 0;
  for (final m in re.allMatches(line)) {
    if (m.start > last) out.add((line.substring(last, m.start), RqTokenKind.plain));
    if (m.group(1) != null) {
      final isKey = m.group(2) != null;
      out.add((m.group(1)!, isKey ? RqTokenKind.key : RqTokenKind.string));
      if (isKey) out.add((m.group(2)!, RqTokenKind.punct));
    } else if (m.group(3) != null) {
      out.add((m.group(3)!, RqTokenKind.number));
    } else if (m.group(4) != null) {
      out.add((m.group(4)!, RqTokenKind.boolean));
    } else {
      out.add((m.group(5)!, RqTokenKind.punct));
    }
    last = m.end;
  }
  if (last < line.length) out.add((line.substring(last), RqTokenKind.plain));
  return out;
}

/// Read-only, virtualized code view with line numbers and highlighting.
/// Only visible lines are laid out, so multi-megabyte bodies stay smooth.
class RqCodeView extends StatefulWidget {
  const RqCodeView({
    super.key,
    required this.text,
    this.language = RqCodeLanguage.plain,
    this.wrap = false,
    this.lineNumbers = true,
  });

  final String text;
  final RqCodeLanguage language;
  final bool wrap;
  final bool lineNumbers;

  @override
  State<RqCodeView> createState() => _RqCodeViewState();
}

class _RqCodeViewState extends State<RqCodeView> {
  late List<String> _lines = _split(widget.text);
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  static List<String> _split(String s) => s.split('\n');

  @override
  void didUpdateWidget(RqCodeView old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _lines = _split(widget.text);
  }

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final style = t.code;
    final lineHeight = style.fontSize! * style.height!;
    final gutter = widget.lineNumbers ? (('${_lines.length}'.length * 8.0) + 20) : 0.0;
    Color colorFor(RqTokenKind k) => switch (k) {
      RqTokenKind.plain => c.text,
      RqTokenKind.key => c.syntaxKey,
      RqTokenKind.string => c.syntaxString,
      RqTokenKind.number => c.syntaxNumber,
      RqTokenKind.boolean => c.syntaxBool,
      RqTokenKind.punct => c.syntaxPunct,
      RqTokenKind.tag => c.syntaxKey,
    };

    Widget line(int i) {
      final runs = highlightLine(_lines[i], widget.language);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.lineNumbers)
            SizedBox(
              width: gutter,
              child: Padding(
                padding: const EdgeInsets.only(right: RqSpace.l),
                child: SelectionContainer.disabled(
                  child: Text(
                    '${i + 1}',
                    textAlign: TextAlign.right,
                    style: style.copyWith(color: c.faint),
                  ),
                ),
              ),
            ),
          Flexible(
            fit: widget.wrap ? FlexFit.tight : FlexFit.loose,
            child: Text.rich(
              TextSpan(
                children: [
                  for (final (s, k) in runs)
                    TextSpan(
                      text: s,
                      style: TextStyle(color: colorFor(k)),
                    ),
                ],
              ),
              style: style,
              softWrap: widget.wrap,
            ),
          ),
        ],
      );
    }

    final list = ListView.builder(
      controller: _vertical,
      padding: const EdgeInsets.symmetric(vertical: RqSpace.m),
      itemCount: _lines.length,
      itemExtent: widget.wrap ? null : lineHeight,
      itemBuilder: (context, i) => line(i),
    );

    final body = widget.wrap
        ? list
        : LayoutBuilder(
            builder: (context, box) {
              var longest = 0;
              for (final l in _lines) {
                if (l.length > longest) longest = l.length;
              }
              final charWidth = style.fontSize! * 0.6;
              final width = (gutter + longest * charWidth + RqSpace.xxl).clamp(box.maxWidth, 200000.0);
              return Scrollbar(
                controller: _horizontal,
                child: SingleChildScrollView(
                  controller: _horizontal,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(width: width, height: box.maxHeight, child: list),
                ),
              );
            },
          );

    return SelectionArea(
      child: Scrollbar(controller: _vertical, child: body),
    );
  }
}
