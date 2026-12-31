import 'package:meta/meta.dart';

import 'json.dart';

/// How a request authenticates. [InheritAuth] defers to the enclosing
/// collection or folder; a quick request with nothing to inherit sends none.
@immutable
sealed class AuthConfig {
  const AuthConfig();

  factory AuthConfig.fromJson(Map<String, Object?>? json) {
    if (json == null) return const InheritAuth();
    switch (json.str('type')) {
      case 'none':
        return const NoAuth();
      case 'basic':
        return BasicAuth(username: json.str('username') ?? '', password: json.str('password') ?? '');
      case 'bearer':
        return BearerAuth(token: json.str('token') ?? '', prefix: json.str('prefix') ?? 'Bearer');
      case 'apikey':
        return ApiKeyAuth(
          name: json.str('name') ?? '',
          value: json.str('value') ?? '',
          placement: json.str('placement') == 'query' ? ApiKeyPlacement.query : ApiKeyPlacement.header,
        );
      default:
        return const InheritAuth();
    }
  }

  String get type;

  Map<String, Object?> toJson();
}

final class InheritAuth extends AuthConfig {
  const InheritAuth();

  @override
  String get type => 'inherit';

  @override
  Map<String, Object?> toJson() => {'type': type};

  @override
  bool operator ==(Object other) => other is InheritAuth;

  @override
  int get hashCode => 1;
}

final class NoAuth extends AuthConfig {
  const NoAuth();

  @override
  String get type => 'none';

  @override
  Map<String, Object?> toJson() => {'type': type};

  @override
  bool operator ==(Object other) => other is NoAuth;

  @override
  int get hashCode => 2;
}

final class BasicAuth extends AuthConfig {
  const BasicAuth({required this.username, required this.password});

  final String username;
  final String password;

  @override
  String get type => 'basic';

  @override
  Map<String, Object?> toJson() => {'type': type, 'username': username, 'password': password};

  @override
  bool operator ==(Object other) => other is BasicAuth && other.username == username && other.password == password;

  @override
  int get hashCode => Object.hash(type, username, password);
}

final class BearerAuth extends AuthConfig {
  const BearerAuth({required this.token, this.prefix = 'Bearer'});

  final String token;
  final String prefix;

  @override
  String get type => 'bearer';

  @override
  Map<String, Object?> toJson() => {'type': type, 'token': token, 'prefix': prefix};

  @override
  bool operator ==(Object other) => other is BearerAuth && other.token == token && other.prefix == prefix;

  @override
  int get hashCode => Object.hash(type, token, prefix);
}

enum ApiKeyPlacement { header, query }

final class ApiKeyAuth extends AuthConfig {
  const ApiKeyAuth({required this.name, required this.value, this.placement = ApiKeyPlacement.header});

  final String name;
  final String value;
  final ApiKeyPlacement placement;

  @override
  String get type => 'apikey';

  @override
  Map<String, Object?> toJson() => {'type': type, 'name': name, 'value': value, 'placement': placement.name};

  @override
  bool operator ==(Object other) =>
      other is ApiKeyAuth && other.name == name && other.value == value && other.placement == placement;

  @override
  int get hashCode => Object.hash(type, name, value, placement);
}
