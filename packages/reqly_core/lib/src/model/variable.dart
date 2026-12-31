import 'package:meta/meta.dart';

import '../util/ids.dart';
import 'json.dart';

/// A named value usable as `{{key}}`. When [secret] is true, [value] is not
/// persisted with the rest of the data; it lives in the OS keychain.
@immutable
class Variable {
  Variable({String? id, required this.key, this.value, this.enabled = true, this.secret = false, this.description})
    : id = id ?? newId();

  factory Variable.fromJson(Map<String, Object?> json) => Variable(
    id: json.str('id'),
    key: json.str('key') ?? '',
    value: json.str('value'),
    enabled: json.boolean('enabled') ?? true,
    secret: json.boolean('secret') ?? false,
    description: json.str('description'),
  );

  final String id;
  final String key;
  final String? value;
  final bool enabled;
  final bool secret;
  final String? description;

  Variable copyWith({String? key, String? value, bool? enabled, bool? secret, String? description}) => Variable(
    id: id,
    key: key ?? this.key,
    value: value ?? this.value,
    enabled: enabled ?? this.enabled,
    secret: secret ?? this.secret,
    description: description ?? this.description,
  );

  /// JSON form. Secret values are left out unless [includeSecrets] is true.
  Map<String, Object?> toJson({bool includeSecrets = false}) => {
    'id': id,
    'key': key,
    if (!secret || includeSecrets) 'value': value,
    'enabled': enabled,
    'secret': secret,
    if (description != null) 'description': description,
  };

  @override
  bool operator ==(Object other) =>
      other is Variable &&
      other.id == id &&
      other.key == key &&
      other.value == value &&
      other.enabled == enabled &&
      other.secret == secret &&
      other.description == description;

  @override
  int get hashCode => Object.hash(id, key, value, enabled, secret, description);
}
