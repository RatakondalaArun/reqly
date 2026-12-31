import 'package:meta/meta.dart';

import '../util/ids.dart';
import 'json.dart';

/// One row of a key/value editor: a query parameter, header or form field.
@immutable
class KeyValue {
  KeyValue({String? id, this.key = '', this.value = '', this.enabled = true, this.description}) : id = id ?? newId();

  factory KeyValue.fromJson(Map<String, Object?> json) => KeyValue(
    id: json.str('id'),
    key: json.str('key') ?? '',
    value: json.str('value') ?? '',
    enabled: json.boolean('enabled') ?? true,
    description: json.str('description'),
  );

  final String id;
  final String key;
  final String value;
  final bool enabled;
  final String? description;

  /// True when both key and value are empty (the trailing "add" row).
  bool get isBlank => key.isEmpty && value.isEmpty;

  KeyValue copyWith({String? key, String? value, bool? enabled, String? description}) => KeyValue(
    id: id,
    key: key ?? this.key,
    value: value ?? this.value,
    enabled: enabled ?? this.enabled,
    description: description ?? this.description,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'key': key,
    'value': value,
    'enabled': enabled,
    if (description != null) 'description': description,
  };

  @override
  bool operator ==(Object other) =>
      other is KeyValue &&
      other.id == id &&
      other.key == key &&
      other.value == value &&
      other.enabled == enabled &&
      other.description == description;

  @override
  int get hashCode => Object.hash(id, key, value, enabled, description);

  @override
  String toString() => 'KeyValue($key: $value${enabled ? '' : ', off'})';
}
