/// A small, safe subset of JSONPath: `$`, `.key`, `['key']`, `["key"]` and
/// `[0]`. Nothing is evaluated: no filters, wildcards or expressions.
abstract final class JsonPathLite {
  /// Splits [path] into keys (String) and indexes (int). Throws
  /// [FormatException] for anything outside the subset.
  static List<Object> parse(String path) {
    var p = path.trim();
    if (p.startsWith(r'$')) {
      p = p.substring(1);
    } else if (p.isNotEmpty && !p.startsWith('.') && !p.startsWith('[')) {
      p = '.$p'; // `data.token` is accepted as `$.data.token`
    }
    final out = <Object>[];
    var i = 0;
    while (i < p.length) {
      final c = p[i];
      if (c == '.') {
        final start = ++i;
        while (i < p.length && p[i] != '.' && p[i] != '[') {
          i++;
        }
        final key = p.substring(start, i);
        if (key.isEmpty) throw FormatException('Empty key in $path');
        if (key == '*' || key.startsWith('.')) throw FormatException('Wildcards are not supported: $path');
        out.add(key);
      } else if (c == '[') {
        final end = p.indexOf(']', i);
        if (end < 0) throw FormatException('Missing ] in $path');
        final inner = p.substring(i + 1, end).trim();
        i = end + 1;
        if (inner.length >= 2 &&
            ((inner.startsWith("'") && inner.endsWith("'")) || (inner.startsWith('"') && inner.endsWith('"')))) {
          out.add(inner.substring(1, inner.length - 1));
        } else if (int.tryParse(inner) case final n? when n >= 0) {
          out.add(n);
        } else {
          throw FormatException('Only [index] and [\'key\'] are supported: $path');
        }
      } else {
        throw FormatException('Unexpected "$c" in $path');
      }
    }
    return out;
  }

  /// The value at [path] in [document], or [missing] when a step is absent.
  static Object? read(Object? document, String path) {
    Object? node = document;
    for (final step in parse(path)) {
      if (step is String && node is Map && node.containsKey(step)) {
        node = node[step];
      } else if (step is int && node is List && step < node.length) {
        node = node[step];
      } else {
        return missing;
      }
    }
    return node;
  }

  static const Object missing = _Missing();
}

class _Missing {
  const _Missing();
}
