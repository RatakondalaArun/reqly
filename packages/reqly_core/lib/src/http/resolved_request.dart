import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../model/http_method.dart';
import '../model/request_settings.dart';

/// A request body ready to send.
@immutable
sealed class BodyPayload {
  const BodyPayload();
}

final class EmptyPayload extends BodyPayload {
  const EmptyPayload();
}

final class BytesPayload extends BodyPayload {
  const BytesPayload(this.bytes);

  final Uint8List bytes;
}

/// A multipart body. Files are streamed from disk when sent.
final class MultipartPayload extends BodyPayload {
  const MultipartPayload(this.boundary, this.fields);

  final String boundary;
  final List<MultipartField> fields;
}

@immutable
class MultipartField {
  const MultipartField.text(this.name, String this.value) : filePath = null, contentType = null;

  const MultipartField.file(this.name, String this.filePath, {this.contentType}) : value = null;

  final String name;
  final String? value;
  final String? filePath;
  final String? contentType;
}

/// A fully concrete request: no variables, auth applied, body encoded.
@immutable
class ResolvedRequest {
  const ResolvedRequest({
    required this.method,
    required this.uri,
    required this.headers,
    required this.body,
    required this.settings,
    this.warnings = const [],
  });

  final HttpMethod method;
  final Uri uri;

  /// Headers in send order. Names keep the user's casing.
  final List<(String, String)> headers;
  final BodyPayload body;
  final EffectiveSettings settings;

  /// Non-fatal problems found while resolving, such as unresolved variables.
  final List<String> warnings;

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final (k, v) in headers) {
      if (k.toLowerCase() == lower) return v;
    }
    return null;
  }
}
