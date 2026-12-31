import '../model/variable.dart';

/// The text form of a variable list for bulk editing: one `name: value` per
/// line, `#` in front of disabled ones. Secret values are shown as `••••`;
/// keeping `••••` keeps the stored value.
abstract final class BulkVariables {
  static const secretPlaceholder = '••••';

  static String format(List<Variable> vars) => [
    for (final v in vars)
      if (v.key.trim().isNotEmpty)
        '${v.enabled ? '' : '# '}${v.key}: ${v.secret ? secretPlaceholder : (v.value ?? '')}',
  ].join('\n');

  /// Parses [text] against [existing]: variables keep their id, type and
  /// (for an unchanged `••••`) secret value. New names are text variables.
  /// Blank lines are skipped; a line without `:` is a name with an empty value.
  static List<Variable> parse(String text, List<Variable> existing) {
    final byKey = {for (final v in existing) v.key: v};
    final out = <Variable>[];
    final seen = <String>{};
    for (final raw in text.split('\n')) {
      var line = raw.trim();
      if (line.isEmpty) continue;
      var enabled = true;
      if (line.startsWith('#')) {
        enabled = false;
        line = line.substring(1).trim();
        if (line.isEmpty) continue;
      }
      final colon = line.indexOf(':');
      final key = (colon < 0 ? line : line.substring(0, colon)).trim();
      final value = colon < 0 ? '' : line.substring(colon + 1).trim();
      if (key.isEmpty || !seen.add(key)) continue;
      final old = byKey[key];
      if (old == null) {
        out.add(Variable(key: key, value: value, enabled: enabled));
      } else if (old.secret && value == secretPlaceholder) {
        out.add(old.copyWith(enabled: enabled));
      } else {
        out.add(old.copyWith(value: value, enabled: enabled));
      }
    }
    return out;
  }
}
