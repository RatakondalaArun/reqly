/// Fractional sort keys: strings that sort by plain string comparison, where a
/// new key can always be made between two others. Moving one item writes only
/// that item's key.
///
/// Keys use the digits `0-9a-z` (base 36) and never end in `0`, so there is
/// always room between two keys. Legacy keys ('m', the schema default) are
/// valid keys.
abstract final class SortKeys {
  static const _digits = '0123456789abcdefghijklmnopqrstuvwxyz';
  static const _base = 36;

  /// The key for the first item of an empty list.
  static const String initial = 'm';

  /// A key strictly between [before] and [after]. Null means "no bound": with
  /// both null the result is [initial]. Throws if [before] >= [after].
  static String between(String? before, String? after) {
    if (before == null && after == null) return initial;
    final a = before ?? '';
    final b = after;
    if (b != null && a.compareTo(b) >= 0) {
      throw ArgumentError('before ($before) must sort before after ($after)');
    }
    final out = StringBuffer();
    var i = 0;
    var upperOpen = b == null; // true once the result is already below b
    while (true) {
      final lo = i < a.length ? _digits.indexOf(a[i]) : 0;
      final hi = upperOpen ? _base : (i < b!.length ? _digits.indexOf(b[i]) : 0);
      if (hi - lo > 1) {
        out.write(_digits[(lo + hi) ~/ 2]);
        return out.toString();
      }
      // No room at this position: keep the lower digit and go one deeper.
      out.write(_digits[lo]);
      if (hi > lo) upperOpen = true;
      i++;
    }
  }

  /// [count] increasing keys after [after] (or from the start).
  static List<String> sequence(int count, {String? after}) {
    final out = <String>[];
    var prev = after;
    for (var i = 0; i < count; i++) {
      prev = between(prev, null);
      out.add(prev);
    }
    return out;
  }
}
