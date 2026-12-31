import '../model/key_value.dart';

/// Keeps a raw URL and its parameter list in step. Works on raw text, so
/// `{{variables}}` and existing percent-escapes survive untouched.
abstract final class UrlQuery {
  /// Splits [url] into the part before `?` and the raw query (without `?`).
  /// A `#fragment` is dropped from the query and kept on neither side.
  static (String base, String query) split(String url) {
    final hash = url.indexOf('#');
    final noFragment = hash < 0 ? url : url.substring(0, hash);
    final q = noFragment.indexOf('?');
    if (q < 0) return (noFragment, '');
    return (noFragment.substring(0, q), noFragment.substring(q + 1));
  }

  /// Parses a raw query string into enabled rows. Values stay as written.
  static List<KeyValue> parse(String query) {
    if (query.isEmpty) return [];
    return [
      for (final pair in query.split('&'))
        if (pair.isNotEmpty)
          () {
            final eq = pair.indexOf('=');
            return eq < 0 ? KeyValue(key: pair) : KeyValue(key: pair.substring(0, eq), value: pair.substring(eq + 1));
          }(),
    ];
  }

  /// Builds a URL from [base] and the enabled, non-blank [params].
  static String build(String base, List<KeyValue> params) {
    final parts = [
      for (final p in params)
        if (p.enabled && !p.isBlank) p.value.isEmpty && p.key.isNotEmpty ? p.key : '${p.key}=${p.value}',
    ];
    return parts.isEmpty ? base : '$base?${parts.join('&')}';
  }

  /// The params after the user edited the URL to [url]: rows parsed from the
  /// new query, reusing ids of matching rows, plus previously disabled rows.
  static List<KeyValue> paramsForUrl(String url, List<KeyValue> previous) {
    final (_, query) = split(url);
    final parsed = parse(query);
    final enabledOld = previous.where((p) => p.enabled && !p.isBlank).toList();
    final result = <KeyValue>[];
    for (var i = 0; i < parsed.length; i++) {
      final row = parsed[i];
      final reuse = i < enabledOld.length ? enabledOld[i] : null;
      result.add(reuse == null ? row : reuse.copyWith(key: row.key, value: row.value));
    }
    result.addAll(previous.where((p) => !p.enabled && !p.isBlank));
    return result;
  }

  /// The URL after the user edited the param rows to [params].
  static String urlForParams(String url, List<KeyValue> params) {
    final (base, _) = split(url);
    return build(base, params);
  }
}
