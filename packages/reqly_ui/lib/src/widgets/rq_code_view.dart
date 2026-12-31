import 'dart:typed_data';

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

/// Text prepared for [RqCodeView]: line offsets and fold ends in typed arrays,
/// so a body with millions of lines costs a few bytes per line rather than one
/// string per line. Pure Dart, so a caller can build it in an isolate.
class RqCodeDocument {
  RqCodeDocument._(this.text, this._starts, this._foldEnd, this.longestLine, this.foldCount);

  /// Splits [text] into lines and, if [foldable], finds `{}` / `[]` ranges.
  factory RqCodeDocument.build(String text, {bool foldable = false}) {
    final starts = <int>[0];
    var longest = 0;
    var last = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        if (i - last > longest) longest = i - last;
        starts.add(i + 1);
        last = i + 1;
      }
    }
    if (text.length - last > longest) longest = text.length - last;
    final lineStarts = Uint32List.fromList(starts);
    final foldEnd = foldable ? _foldEnds(text, lineStarts) : null;
    var folds = 0;
    if (foldEnd != null) {
      for (final e in foldEnd) {
        if (e >= 0) folds++;
      }
    }
    return RqCodeDocument._(text, lineStarts, foldEnd, longest, folds);
  }

  final String text;
  final Uint32List _starts;

  /// For each line, the last line of the block it opens, or -1.
  final Int32List? _foldEnd;
  final int longestLine;
  final int foldCount;

  int get lineCount => _starts.length;

  String line(int i) {
    final start = _starts[i];
    var end = i + 1 < _starts.length ? _starts[i + 1] - 1 : text.length;
    if (end > start && text.codeUnitAt(end - 1) == 0x0D) end--;
    return text.substring(start, end);
  }

  /// The last line of the block line [i] opens, or null.
  int? foldEnd(int i) {
    final e = _foldEnd?[i] ?? -1;
    return e < 0 ? null : e;
  }

  Iterable<int> get foldStarts sync* {
    final ends = _foldEnd;
    if (ends == null) return;
    for (var i = 0; i < ends.length; i++) {
      if (ends[i] >= 0) yield i;
    }
  }

  static Int32List _foldEnds(String text, Uint32List starts) {
    final ends = Int32List(starts.length)..fillRange(0, starts.length, -1);
    final stack = <int>[];
    var line = 0;
    var inString = false;
    var escaped = false;
    for (var j = 0; j < text.length; j++) {
      final ch = text.codeUnitAt(j);
      if (ch == 0x0A) {
        line++;
        // JSON strings never span lines; recover from malformed input.
        inString = false;
        escaped = false;
        continue;
      }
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
          stack.add(line);
        case 0x7D || 0x5D:
          if (stack.isNotEmpty) {
            final open = stack.removeLast();
            if (open != line && ends[open] < line) ends[open] = line;
          }
      }
    }
    return ends;
  }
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
    this.document,
    this.language = RqCodeLanguage.plain,
    this.wrap = false,
    this.lineNumbers = true,
    this.foldable = true,
    this.foldController,
  });

  final String text;

  /// [text] already split, for large bodies prepared off the UI isolate. Must
  /// be built from [text]; when null the view builds it.
  final RqCodeDocument? document;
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
  late RqCodeDocument _doc;
  final Set<int> _collapsed = {};

  /// Visible line numbers while something is folded; null means every line.
  Int32List? _visible;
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
    final given = widget.document;
    _doc = given != null && identical(given.text, widget.text)
        ? given
        : RqCodeDocument.build(widget.text, foldable: _canFold);
    _collapsed.clear();
    _rebuildVisible();
  }

  int get _visibleCount => _visible?.length ?? _doc.lineCount;
  int _lineAt(int i) => _visible?[i] ?? i;

  void _rebuildVisible() {
    if (_collapsed.isEmpty) {
      _visible = null;
      return;
    }
    final out = <int>[];
    var i = 0;
    while (i < _doc.lineCount) {
      out.add(i);
      final end = _collapsed.contains(i) ? _doc.foldEnd(i) : null;
      i = end == null ? i + 1 : end + 1;
    }
    _visible = Int32List.fromList(out);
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
        final starts = _doc.foldStarts.toList();
        final outer = starts.isEmpty ? null : starts.first;
        _collapsed.addAll(starts.where((k) => k != outer));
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
    if (old.text != widget.text ||
        old.document != widget.document ||
        old.language != widget.language ||
        old.foldable != widget.foldable) {
      _parse();
    }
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
    final numbers = widget.lineNumbers ? ('${_doc.lineCount}'.length * 8.0) + 12 : 0.0;
    final foldWidth = _doc.foldCount == 0 ? 0.0 : 16.0;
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
      final end = _doc.foldEnd(i);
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
                  ...spans(_doc.line(i)),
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
                    ...spans(_doc.line(end).trimLeft()),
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
      itemCount: _visibleCount,
      itemExtent: widget.wrap ? null : lineHeight,
      itemBuilder: (context, i) => line(_lineAt(i)),
    );

    final body = widget.wrap
        ? list
        : LayoutBuilder(
            builder: (context, box) {
              final longest = _doc.longestLine;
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
