import 'dart:convert';

import '../../model/request_body.dart';
import '../../model/request_spec.dart';
import '../../model/variable.dart';

/// A credential typed into a JSON body, such as `"password": "hunter2"`.
class SecretField {
  const SecretField(this.key, this.value);

  final String key;
  final String value;

  /// A variable name for it: `login_password` for `password`.
  String get suggestedName {
    final clean = key.replaceAll(RegExp('[^A-Za-z0-9_]'), '_').toLowerCase();
    return clean == 'password' ? 'login_password' : clean;
  }
}

abstract final class SecretFields {
  static final _names = RegExp(
    r'^(password|passwd|pwd|secret|client_secret|api_?key|access_?token|refresh_?token|token)$',
    caseSensitive: false,
  );

  /// The first top-level JSON field that looks like a credential and holds a
  /// literal value (not already a `{{variable}}`), or null.
  static SecretField? find(RequestSpec spec) {
    final body = spec.body;
    if (body is! JsonBody) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(body.text);
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    for (final MapEntry(:key, :value) in decoded.entries) {
      if (key is String && value is String && value.isNotEmpty && _names.hasMatch(key) && !value.contains('{{')) {
        return SecretField(key, value);
      }
    }
    return null;
  }

  /// [spec] with [field]'s value replaced by `{{name}}` in the body and a
  /// request secret variable [name] holding the value. Body formatting is kept.
  static RequestSpec moveToVariable(RequestSpec spec, SecretField field, String name) {
    final body = spec.body as JsonBody;
    final pattern = RegExp(
      '("${RegExp.escape(field.key)}"\\s*:\\s*)"${RegExp.escape(jsonEncode(field.value).substring(1, jsonEncode(field.value).length - 1))}"',
    );
    final text = body.text.replaceFirstMapped(pattern, (m) => '${m.group(1)}"{{$name}}"');
    return spec.copyWith(
      body: JsonBody(text),
      variables: [
        ...spec.variables.where((v) => v.key != name),
        Variable(key: name, value: field.value, secret: true),
      ],
    );
  }
}
