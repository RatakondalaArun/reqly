/// Splits a shell command line into arguments the way bash and zsh would for
/// the quoting forms people paste: single quotes, double quotes with `\`
/// escapes, ANSI-C `$'...'`, backslash escapes, and line continuations
/// (`\` at line end, or `^` at line end from Windows cmd).
List<String> tokenizeShell(String input) {
  final s = input.replaceAll(RegExp(r'\\\r?\n'), ' ').replaceAll(RegExp(r'\^\r?\n'), ' ');
  final out = <String>[];
  final cur = StringBuffer();
  var has = false;
  var i = 0;
  while (i < s.length) {
    final c = s[i];
    if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
      if (has) {
        out.add(cur.toString());
        cur.clear();
        has = false;
      }
      i++;
      continue;
    }
    has = true;
    if (c == "'") {
      final end = s.indexOf("'", i + 1);
      final stop = end < 0 ? s.length : end;
      cur.write(s.substring(i + 1, stop));
      i = stop + 1;
      continue;
    }
    if (c == r'$' && i + 1 < s.length && s[i + 1] == "'") {
      var j = i + 2;
      while (j < s.length && s[j] != "'") {
        if (s[j] == r'\' && j + 1 < s.length) {
          final n = s[j + 1];
          cur.write(switch (n) {
            'n' => '\n',
            't' => '\t',
            'r' => '\r',
            '0' => '\x00',
            _ => n,
          });
          j += 2;
        } else {
          cur.write(s[j]);
          j++;
        }
      }
      i = j + 1;
      continue;
    }
    if (c == '"') {
      var j = i + 1;
      while (j < s.length && s[j] != '"') {
        if (s[j] == r'\' && j + 1 < s.length && r'"\$`'.contains(s[j + 1])) {
          cur.write(s[j + 1]);
          j += 2;
        } else {
          cur.write(s[j]);
          j++;
        }
      }
      i = j + 1;
      continue;
    }
    if (c == r'\' && i + 1 < s.length) {
      cur.write(s[i + 1]);
      i += 2;
      continue;
    }
    cur.write(c);
    i++;
  }
  if (has) out.add(cur.toString());
  return out;
}
