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

/// Finds foldable ranges: a `{` or `[` whose match is on a later line.
/// Returns start line to end line (0-based). Brackets inside JSON strings
/// are ignored. Runs in one pass over the text.
Map<int, int> computeFoldRanges(List<String> lines) {
  final folds = <int, int>{};
  final stack = <int>[];
  var inString = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    var escaped = false;
    for (var j = 0; j < line.length; j++) {
      final ch = line.codeUnitAt(j);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C) {
          escaped = true;
        } else if (ch == 0x22) {
          inString = false;
        }
        continue;
      }
      switch (ch) {
        case 0x22:
          inString = true;
        case 0x7B || 0x5B:
          stack.add(i);
        case 0x7D || 0x5D:
          if (stack.isNotEmpty) {
            final open = stack.removeLast();
            if (open != i && (folds[open] ?? -1) < i) folds[open] = i;
          }
      }
    }
    // JSON strings never span lines; recover from malformed input.
    inString = false;
  }
  return folds;
}

/// Lets a parent fold or unfold every range of an [RqCodeView].
class RqCodeFoldController extends ChangeNotifier {
  bool? _pending;

  /// Folds every range except the outermost one.
  void collapseAll() {
    _pending = true;
    notifyListeners();
  }

  void expandAll() {
    _pending = false;
    notifyListeners();
  }
}

/// Read-only, virtualized code view with line numbers, highlighting and
/// folding of `{}` / `[]` blocks. Only visible lines are laid out, so
/// multi-megabyte bodies stay smooth.
class RqCodeView extends StatefulWidget {
  const RqCodeView({
    super.key,
    required this.text,
    this.language = RqCodeLanguage.plain,
    this.wrap = false,
    this.lineNumbers = true,
    this.foldable = true,
    this.foldController,
  });

  final String text;
  final RqCodeLanguage language;
  final bool wrap;
  final bool lineNumbers;

  /// Shows fold arrows in the gutter for JSON.
  final bool foldable;
  final RqCodeFoldController? foldController;

  @override
  State<RqCodeView> createState() => _RqCodeViewState();
}

class _RqCodeViewState extends State<RqCodeView> {
  late List<String> _lines;
  Map<int, int> _folds = const {};
  final Set<int> _collapsed = {};
  late List<int> _visible;
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  bool get _canFold => widget.foldable && widget.language == RqCodeLanguage.json;

  @override
  void initState() {
    super.initState();
    _parse();
    widget.foldController?.addListener(_onFoldCommand);
  }

  void _parse() {
    _lines = widget.text.split('\n');
    _folds = _canFold ? computeFoldRanges(_lines) : const {};
    _collapsed.clear();
    _rebuildVisible();
  }

  void _rebuildVisible() {
    final out = <int>[];
    var i = 0;
    while (i < _lines.length) {
      out.add(i);
      final end = _collapsed.contains(i) ? _folds[i] : null;
      i = end == null ? i + 1 : end + 1;
    }
    _visible = out;
  }

  void _toggle(int line) {
    setState(() {
      if (!_collapsed.remove(line)) _collapsed.add(line);
      _rebuildVisible();
    });
  }

  void _onFoldCommand() {
    final pending = widget.foldController?._pending;
    if (pending == null) return;
    setState(() {
      _collapsed.clear();
      if (pending) {
        // Keep the outermost block open so the top-level keys stay visible.
        final outer = _folds.isEmpty ? null : _folds.keys.reduce((a, b) => a < b ? a : b);
        _collapsed.addAll(_folds.keys.where((k) => k != outer));
      }
      _rebuildVisible();
    });
  }

  @override
  void didUpdateWidget(RqCodeView old) {
    super.didUpdateWidget(old);
    if (old.foldController != widget.foldController) {
      old.foldController?.removeListener(_onFoldCommand);
      widget.foldController?.addListener(_onFoldCommand);
    }
    if (old.text != widget.text || old.language != widget.language || old.foldable != widget.foldable) _parse();
  }

  @override
  void dispose() {
    widget.foldController?.removeListener(_onFoldCommand);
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
    final numbers = widget.lineNumbers ? ('${_lines.length}'.length * 8.0) + 12 : 0.0;
    final foldWidth = _folds.isEmpty ? 0.0 : 16.0;
    final gutter = numbers + foldWidth + RqSpace.s;
    Color colorFor(RqTokenKind k) => switch (k) {
      RqTokenKind.plain => c.text,
      RqTokenKind.key => c.syntaxKey,
      RqTokenKind.string => c.syntaxString,
      RqTokenKind.number => c.syntaxNumber,
      RqTokenKind.boolean => c.syntaxBool,
      RqTokenKind.punct => c.syntaxPunct,
      RqTokenKind.tag => c.syntaxKey,
    };
    List<TextSpan> spans(String text) => [
      for (final (s, k) in highlightLine(text, widget.language))
        TextSpan(
          text: s,
          style: TextStyle(color: colorFor(k)),
        ),
    ];

    Widget line(int i) {
      final end = _folds[i];
      final collapsed = end != null && _collapsed.contains(i);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionContainer.disabled(
            child: SizedBox(
              width: gutter,
              height: lineHeight,
              child: Row(
                children: [
                  if (widget.lineNumbers)
                    SizedBox(
                      width: numbers,
                      child: Text(
                        '${i + 1}',
                        textAlign: TextAlign.right,
                        style: style.copyWith(color: c.faint),
                      ),
                    ),
                  if (foldWidth > 0)
                    SizedBox(
                      width: foldWidth,
                      child: end == null
                          ? null
                          : Semantics(
                              button: true,
                              label: collapsed
                                  ? 'Unfold lines ${i + 1} to ${end + 1}'
                                  : 'Fold lines ${i + 1} to ${end + 1}',
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _toggle(i),
                                  child: Icon(
                                    collapsed ? Icons.chevron_right : Icons.expand_more,
                                    size: 14,
                                    color: c.faint,
                                  ),
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            ),
          ),
          Flexible(
            fit: widget.wrap ? FlexFit.tight : FlexFit.loose,
            child: Text.rich(
              TextSpan(
                children: [
                  ...spans(_lines[i]),
                  if (collapsed) ...[
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => _toggle(i),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: RqSpace.xs),
                            padding: const EdgeInsets.symmetric(horizontal: RqSpace.xs),
                            decoration: BoxDecoration(color: c.accentSoft, borderRadius: RqRadius.sAll),
                            child: Text(
                              '${end - i - 1} lines',
                              style: t.codeSmall.copyWith(color: c.accent, fontSize: 11, height: 1.3),
                            ),
                          ),
                        ),
                      ),
                    ),
                    ...spans(_lines[end].trimLeft()),
                  ],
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
      itemCount: _visible.length,
      itemExtent: widget.wrap ? null : lineHeight,
      itemBuilder: (context, i) => line(_visible[i]),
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
