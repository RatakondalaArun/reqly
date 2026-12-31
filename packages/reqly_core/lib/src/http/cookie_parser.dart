import 'dart:io';

import '../model/response.dart';

/// Parses `Set-Cookie` header values. Malformed values are kept by name and
/// value where possible instead of failing the whole response.
List<ResponseCookie> parseSetCookies(Iterable<String> values) => [
  for (final v in values)
    if (_parse(v) case final cookie?) cookie,
];

ResponseCookie? _parse(String header) {
  final parts = header.split(';');
  final first = parts.first;
  final eq = first.indexOf('=');
  if (eq <= 0) return null;
  final name = first.substring(0, eq).trim();
  final value = first.substring(eq + 1).trim();
  String? domain;
  String? path;
  DateTime? expires;
  int? maxAge;
  var httpOnly = false;
  var secure = false;
  String? sameSite;
  for (final raw in parts.skip(1)) {
    final attr = raw.trim();
    final i = attr.indexOf('=');
    final key = (i < 0 ? attr : attr.substring(0, i)).trim().toLowerCase();
    final val = i < 0 ? '' : attr.substring(i + 1).trim();
    switch (key) {
      case 'domain':
        domain = val;
      case 'path':
        path = val;
      case 'expires':
        try {
          expires = HttpDate.parse(val);
        } on Object {
          expires = null;
        }
      case 'max-age':
        maxAge = int.tryParse(val);
      case 'httponly':
        httpOnly = true;
      case 'secure':
        secure = true;
      case 'samesite':
        sameSite = val;
    }
  }
  return ResponseCookie(
    name: name,
    value: value,
    domain: domain,
    path: path,
    expires: expires,
    maxAge: maxAge,
    httpOnly: httpOnly,
    secure: secure,
    sameSite: sameSite,
  );
}
