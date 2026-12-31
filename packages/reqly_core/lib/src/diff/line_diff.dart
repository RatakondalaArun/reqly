import 'dart:convert';

import 'package:meta/meta.dart';

enum DiffKind { same, added, removed }

@immutable
class DiffLine {
  const DiffLine(this.kind, this.text, {this.oldNo, this.newNo});

  final DiffKind kind;
  final String text;

  /// 1-based line numbers; null on the side the line is not in.
  final int? oldNo;
  final int? newNo;

  @override
  bool operator ==(Object other) =>
      other is DiffLine && other.kind == kind && other.text == text && other.oldNo == oldNo && other.newNo == newNo;

  @override
  int get hashCode => Object.hash(kind, text, oldNo, newNo);

  @override
  String toString() =>
      '${switch (kind) {
        DiffKind.same => ' ',
        DiffKind.added => '+',
        DiffKind.removed => '-',
      }}$text';
}

/// A run of unchanged lines folded away in [LineDiff.hunks].
@immutable
class DiffFold {
  const DiffFold(this.lines);

  final List<DiffLine> lines;
  int get count => lines.length;
}

class DiffTooLarge implements Exception {
  const DiffTooLarge(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

abstract final class LineDiff {
  static const int maxLines = 50000;

  /// Myers diff on lines. Throws [DiffTooLarge] above [maxLines] on either
  /// side, or when the edit distance makes the diff too costly.
  static List<DiffLine> diff(String oldText, String newText, {int maxEdits = 20000}) {
    final a = _lines(oldText);
    final b = _lines(newText);
    if (a.length > maxLines || b.length > maxLines) {
      throw const DiffTooLarge('Too many lines to compare (over 50,000).');
    }
    // Trim the common prefix and suffix: cheap and the usual case.
    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      endA--;
      endB--;
    }
    final out = <DiffLine>[for (var i = 0; i < start; i++) DiffLine(DiffKind.same, a[i], oldNo: i + 1, newNo: i + 1)];
    out.addAll(_myers(a, b, start, endA, start, endB, maxEdits));
    for (var i = 0; i < a.length - endA; i++) {
      out.add(DiffLine(DiffKind.same, a[endA + i], oldNo: endA + i + 1, newNo: endB + i + 1));
    }
    return out;
  }

  static List<String> _lines(String s) {
    if (s.isEmpty) return const [];
    final lines = const LineSplitter().convert(s);
    return lines;
  }

  static List<DiffLine> _myers(List<String> a, List<String> b, int a0, int a1, int b0, int b1, int maxEdits) {
    final n = a1 - a0;
    final m = b1 - b0;
    if (n == 0 && m == 0) return const [];
    final max = n + m;
    final offset = max;
    var v = List<int>.filled(2 * max + 2, 0);
    final trace = <List<int>>[];
    var found = false;
    for (var d = 0; d <= max; d++) {
      if (d > maxEdits) throw const DiffTooLarge('The responses differ too much to compare line by line.');
      trace.add(List<int>.of(v));
      for (var k = -d; k <= d; k += 2) {
        int x;
        if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1])) {
          x = v[offset + k + 1];
        } else {
          x = v[offset + k - 1] + 1;
        }
        var y = x - k;
        while (x < n && y < m && a[a0 + x] == b[b0 + y]) {
          x++;
          y++;
        }
        v[offset + k] = x;
        if (x >= n && y >= m) {
          found = true;
          break;
        }
      }
      if (found) break;
    }
    // Backtrack.
    final edits = <DiffLine>[];
    var x = n;
    var y = m;
    for (var d = trace.length - 1; d >= 0; d--) {
      v = trace[d];
      final k = x - y;
      final int prevK;
      if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1])) {
        prevK = k + 1;
      } else {
        prevK = k - 1;
      }
      final prevX = d == 0 ? 0 : v[offset + prevK];
      final prevY = prevX - prevK;
      while (x > prevX && y > prevY) {
        edits.add(DiffLine(DiffKind.same, a[a0 + x - 1], oldNo: a0 + x, newNo: b0 + y));
        x--;
        y--;
      }
      if (d > 0) {
        if (x == prevX) {
          edits.add(DiffLine(DiffKind.added, b[b0 + y - 1], newNo: b0 + y));
        } else {
          edits.add(DiffLine(DiffKind.removed, a[a0 + x - 1], oldNo: a0 + x));
        }
      }
      x = prevX;
      y = prevY;
    }
    return edits.reversed.toList();
  }

  /// [lines] with unchanged runs longer than `2 * context` folded into a
  /// [DiffFold], keeping [context] lines around each change.
  static List<Object> hunks(List<DiffLine> lines, {int context = 3}) {
    final out = <Object>[];
    var i = 0;
    while (i < lines.length) {
      if (lines[i].kind != DiffKind.same) {
        out.add(lines[i++]);
        continue;
      }
      var j = i;
      while (j < lines.length && lines[j].kind == DiffKind.same) {
        j++;
      }
      final run = lines.sublist(i, j);
      final lead = i == 0 ? 0 : context;
      final trail = j == lines.length ? 0 : context;
      if (run.length > lead + trail + 1) {
        out.addAll(run.take(lead));
        out.add(DiffFold(run.sublist(lead, run.length - trail)));
        out.addAll(run.skip(run.length - trail));
      } else {
        out.addAll(run);
      }
      i = j;
    }
    return out;
  }

  /// Counts of added and removed lines.
  static (int added, int removed) stats(List<DiffLine> lines) =>
      (lines.where((l) => l.kind == DiffKind.added).length, lines.where((l) => l.kind == DiffKind.removed).length);
}

/// Pretty-prints [text] when it is JSON, optionally with object keys sorted,
/// so key order alone shows no change. Returns null when not JSON.
String? canonicalJson(String text, {bool sortKeys = false}) {
  final trimmed = text.trimLeft();
  if (!(trimmed.startsWith('{') || trimmed.startsWith('['))) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return null;
  }
  Object? sort(Object? v) => switch (v) {
    Map() => {for (final k in (v.keys.map((k) => '$k').toList()..sort())) k: sort(v[k])},
    List() => [for (final e in v) sort(e)],
    _ => v,
  };
  return const JsonEncoder.withIndent('  ').convert(sortKeys ? sort(decoded) : decoded);
}

/// Header differences: names compared without case.
@immutable
class HeaderChange {
  const HeaderChange(this.name, this.before, this.after);

  final String name;
  final String? before;
  final String? after;

  bool get added => before == null;
  bool get removed => after == null;
}

List<HeaderChange> diffHeaders(List<(String, String)> before, List<(String, String)> after) {
  Map<String, String> map(List<(String, String)> hs) {
    final m = <String, String>{};
    for (final (k, v) in hs) {
      final key = k.toLowerCase();
      m[key] = m.containsKey(key) ? '${m[key]}, $v' : v;
    }
    return m;
  }

  final a = map(before);
  final b = map(after);
  final names = {...a.keys, ...b.keys}.toList()..sort();
  return [
    for (final n in names)
      if (a[n] != b[n]) HeaderChange(n, a[n], b[n]),
  ];
}
