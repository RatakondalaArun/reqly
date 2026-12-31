import '../model/key_value.dart';
import 'url_query.dart';

/// Path variables: `:name` or `{name}` segments in a URL path, as in
/// `/users/:id` or `/users/{id}/posts`. `{{name}}` is a variable, not a path
/// variable, and the host and port are never scanned.
abstract final class PathParams {
  /// Matches a path variable that starts a segment and ends at `/`, `.`,
  /// `;`, or the end of the path. Group 1 or 2 is the name.
  static final RegExp pattern = RegExp(
    r'(?<=/)(?::([A-Za-z_][A-Za-z0-9_\-]*)|\{([A-Za-z_][A-Za-z0-9_\-]*)\})(?=[/.;]|$)',
  );

  /// Index where the path starts in [url] (before `?` / `#`), or -1.
  static int pathStart(String url) {
    var i = 0;
    final scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').firstMatch(url);
    if (scheme != null) i = scheme.end;
    // Skip `{{...}}` in the authority, so `{{base}}/x` works.
    while (i < url.length) {
      if (url.startsWith('{{', i)) {
        final close = url.indexOf('}}', i + 2);
        if (close < 0) return -1;
        i = close + 2;
        continue;
      }
      if (url[i] == '/') return i;
      if (url[i] == '?' || url[i] == '#') return -1;
      i++;
    }
    return -1;
  }

  /// Path variable matches in [url], in order.
  static Iterable<({int start, int end, String name})> find(String url) sync* {
    final start = pathStart(url);
    if (start < 0) return;
    final (base, _) = UrlQuery.split(url);
    final path = base.substring(start);
    for (final m in pattern.allMatches(path)) {
      yield (start: start + m.start, end: start + m.end, name: m.group(1) ?? m.group(2)!);
    }
  }

  /// Distinct path variable names in [url], in order of appearance.
  static List<String> names(String url) {
    final seen = <String>[];
    for (final m in find(url)) {
      if (!seen.contains(m.name)) seen.add(m.name);
    }
    return seen;
  }

  /// One row per name in [url], keeping the values (and ids) of [previous]
  /// rows with the same name.
  static List<KeyValue> sync(String url, List<KeyValue> previous) {
    final byKey = {for (final p in previous) p.key: p};
    return [for (final name in names(url)) byKey[name] ?? KeyValue(key: name)];
  }

  /// Replaces each path variable in [url] with `valueFor(name)`. A null
  /// result leaves that segment as written.
  static String apply(String url, String? Function(String name) valueFor) {
    final matches = find(url).toList();
    if (matches.isEmpty) return url;
    final out = StringBuffer();
    var last = 0;
    for (final m in matches) {
      out.write(url.substring(last, m.start));
      out.write(valueFor(m.name) ?? url.substring(m.start, m.end));
      last = m.end;
    }
    out.write(url.substring(last));
    return out.toString();
  }
}
