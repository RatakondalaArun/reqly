import 'package:meta/meta.dart';

import '../util/ids.dart';
import 'json.dart';
import 'key_value.dart';

/// The body of a request. Each variant knows its default `Content-Type`.
@immutable
sealed class RequestBody {
  const RequestBody();

  factory RequestBody.fromJson(Map<String, Object?>? json) {
    if (json == null) return const NoBody();
    switch (json.str('type')) {
      case 'json':
        return JsonBody(json.str('text') ?? '');
      case 'text':
        return TextBody(json.str('text') ?? '', contentType: json.str('contentType'));
      case 'xml':
        return XmlBody(json.str('text') ?? '');
      case 'form':
        return FormUrlEncodedBody(json.mapList('fields').map(KeyValue.fromJson).toList());
      case 'multipart':
        return MultipartBody(json.mapList('parts').map(MultipartPart.fromJson).toList());
      default:
        return const NoBody();
    }
  }

  /// Short machine name, also the `type` field in JSON.
  String get type;

  /// The `Content-Type` sent when the user has not set one.
  String? get defaultContentType;

  Map<String, Object?> toJson();
}

final class NoBody extends RequestBody {
  const NoBody();

  @override
  String get type => 'none';

  @override
  String? get defaultContentType => null;

  @override
  Map<String, Object?> toJson() => {'type': type};

  @override
  bool operator ==(Object other) => other is NoBody;

  @override
  int get hashCode => 0;
}

final class JsonBody extends RequestBody {
  const JsonBody(this.text);

  final String text;

  @override
  String get type => 'json';

  @override
  String get defaultContentType => 'application/json';

  @override
  Map<String, Object?> toJson() => {'type': type, 'text': text};

  @override
  bool operator ==(Object other) => other is JsonBody && other.text == text;

  @override
  int get hashCode => Object.hash(type, text);
}

final class TextBody extends RequestBody {
  const TextBody(this.text, {this.contentType});

  final String text;

  /// Overrides the default `text/plain` when set.
  final String? contentType;

  @override
  String get type => 'text';

  @override
  String get defaultContentType => contentType ?? 'text/plain; charset=utf-8';

  @override
  Map<String, Object?> toJson() => {'type': type, 'text': text, if (contentType != null) 'contentType': contentType};

  @override
  bool operator ==(Object other) => other is TextBody && other.text == text && other.contentType == contentType;

  @override
  int get hashCode => Object.hash(type, text, contentType);
}

final class XmlBody extends RequestBody {
  const XmlBody(this.text);

  final String text;

  @override
  String get type => 'xml';

  @override
  String get defaultContentType => 'application/xml';

  @override
  Map<String, Object?> toJson() => {'type': type, 'text': text};

  @override
  bool operator ==(Object other) => other is XmlBody && other.text == text;

  @override
  int get hashCode => Object.hash(type, text);
}

final class FormUrlEncodedBody extends RequestBody {
  const FormUrlEncodedBody(this.fields);

  final List<KeyValue> fields;

  @override
  String get type => 'form';

  @override
  String get defaultContentType => 'application/x-www-form-urlencoded';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'fields': [for (final f in fields) f.toJson()],
  };

  @override
  bool operator ==(Object other) => other is FormUrlEncodedBody && _listEquals(other.fields, fields);

  @override
  int get hashCode => Object.hash(type, Object.hashAll(fields));
}

final class MultipartBody extends RequestBody {
  const MultipartBody(this.parts);

  final List<MultipartPart> parts;

  @override
  String get type => 'multipart';

  /// The boundary is chosen when the body is encoded.
  @override
  String get defaultContentType => 'multipart/form-data';

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'parts': [for (final p in parts) p.toJson()],
  };

  @override
  bool operator ==(Object other) => other is MultipartBody && _listEquals(other.parts, parts);

  @override
  int get hashCode => Object.hash(type, Object.hashAll(parts));
}

enum MultipartKind { text, file }

/// One field of a multipart body: a text value or one or more files.
@immutable
class MultipartPart {
  MultipartPart({
    String? id,
    required this.key,
    this.kind = MultipartKind.text,
    this.value = '',
    this.filePaths = const [],
    this.contentType,
    this.enabled = true,
  }) : id = id ?? newId();

  factory MultipartPart.fromJson(Map<String, Object?> json) => MultipartPart(
    id: json.str('id'),
    key: json.str('key') ?? '',
    kind: json.str('kind') == 'file' ? MultipartKind.file : MultipartKind.text,
    value: json.str('value') ?? '',
    filePaths: json.strList('filePaths'),
    contentType: json.str('contentType'),
    enabled: json.boolean('enabled') ?? true,
  );

  final String id;
  final String key;
  final MultipartKind kind;
  final String value;
  final List<String> filePaths;
  final String? contentType;
  final bool enabled;

  Map<String, Object?> toJson() => {
    'id': id,
    'key': key,
    'kind': kind.name,
    'value': value,
    if (filePaths.isNotEmpty) 'filePaths': filePaths,
    if (contentType != null) 'contentType': contentType,
    'enabled': enabled,
  };

  @override
  bool operator ==(Object other) =>
      other is MultipartPart &&
      other.id == id &&
      other.key == key &&
      other.kind == kind &&
      other.value == value &&
      _listEquals(other.filePaths, filePaths) &&
      other.contentType == contentType &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, key, kind, value, Object.hashAll(filePaths), contentType, enabled);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
