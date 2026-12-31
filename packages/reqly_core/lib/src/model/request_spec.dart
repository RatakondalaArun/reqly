import 'package:meta/meta.dart';

import '../chaining/extractor.dart';
import '../util/ids.dart';
import 'auth_config.dart';
import 'http_method.dart';
import 'json.dart';
import 'key_value.dart';
import 'request_body.dart';
import 'request_settings.dart';
import 'variable.dart';

/// Where a request came from. Kept so exporters can tell imported API
/// definitions from requests written by hand.
enum RequestOrigin { manual, curl, postman, openapi, history }

/// The one model for every request: quick, saved or imported.
///
/// Configuration only; results live in `ExecutionOutcome`.
@immutable
class RequestSpec {
  RequestSpec({
    String? id,
    this.name = '',
    this.description,
    this.method = HttpMethod.get,
    this.url = '',
    this.params = const [],
    this.pathParams = const [],
    this.headers = const [],
    this.body = const NoBody(),
    this.auth = const InheritAuth(),
    this.variables = const [],
    this.settings = const RequestSettings(),
    this.collectionId,
    this.origin = RequestOrigin.manual,
    this.extras = const {},
    this.tags = const [],
    this.favorite = false,
    this.extractors = const [],
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? DateTime.now().toUtc(),
       updatedAt = updatedAt ?? createdAt ?? DateTime.now().toUtc();

  factory RequestSpec.fromJson(Map<String, Object?> json) {
    DateTime? time(String key) {
      final ms = json.integer(key);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
    }

    return RequestSpec(
      id: json.str('id'),
      name: json.str('name') ?? '',
      description: json.str('description'),
      method: HttpMethod.parse(json.str('method') ?? 'GET'),
      url: json.str('url') ?? '',
      params: json.mapList('params').map(KeyValue.fromJson).toList(),
      pathParams: json.mapList('pathParams').map(KeyValue.fromJson).toList(),
      headers: json.mapList('headers').map(KeyValue.fromJson).toList(),
      body: RequestBody.fromJson(json.obj('body')),
      auth: AuthConfig.fromJson(json.obj('auth')),
      variables: json.mapList('variables').map(Variable.fromJson).toList(),
      settings: RequestSettings.fromJson(json.obj('settings')),
      collectionId: json.str('collectionId'),
      origin: RequestOrigin.values.asNameMap()[json.str('origin')] ?? RequestOrigin.manual,
      extras: json.obj('extras') ?? const <String, Object?>{},
      tags: json.strList('tags'),
      favorite: json.boolean('favorite') ?? false,
      extractors: json.mapList('extractors').map(Extractor.fromJson).toList(),
      createdAt: time('createdAt'),
      updatedAt: time('updatedAt'),
    );
  }

  final String id;
  final String name;
  final String? description;
  final HttpMethod method;

  /// Raw URL as typed. May contain `{{variables}}`. Its query string is kept
  /// in step with [params] by the editor (see `UrlQuery`).
  final String url;
  final List<KeyValue> params;

  /// Values for `:name` / `{name}` path segments, one row per name, kept in
  /// step with [url] by the editor (see `PathParams`).
  final List<KeyValue> pathParams;
  final List<KeyValue> headers;
  final RequestBody body;
  final AuthConfig auth;

  /// Request-local variables, the highest-precedence scope.
  final List<Variable> variables;
  final RequestSettings settings;

  /// Null for quick requests and for requests at a project's root.
  final String? collectionId;
  final RequestOrigin origin;

  /// Imported data Reqly does not support, kept verbatim for round-trips.
  final Map<String, Object?> extras;
  final List<String> tags;
  final bool favorite;

  /// Rules that copy values from the response into variables after a send.
  final List<Extractor> extractors;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// A short name for tabs: [name], else the URL's last path segment.
  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    final noQuery = url.split('?').first;
    final path = noQuery.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://[^/]*'), '');
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.isNotEmpty) return segments.last;
    final host = noQuery.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
    return host.isEmpty ? 'New request' : host;
  }

  RequestSpec copyWith({
    String? id,
    String? name,
    String? description,
    HttpMethod? method,
    String? url,
    List<KeyValue>? params,
    List<KeyValue>? pathParams,
    List<KeyValue>? headers,
    RequestBody? body,
    AuthConfig? auth,
    List<Variable>? variables,
    RequestSettings? settings,
    String? collectionId,
    bool clearCollection = false,
    RequestOrigin? origin,
    Map<String, Object?>? extras,
    List<String>? tags,
    bool? favorite,
    List<Extractor>? extractors,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => RequestSpec(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    method: method ?? this.method,
    url: url ?? this.url,
    params: params ?? this.params,
    pathParams: pathParams ?? this.pathParams,
    headers: headers ?? this.headers,
    body: body ?? this.body,
    auth: auth ?? this.auth,
    variables: variables ?? this.variables,
    settings: settings ?? this.settings,
    collectionId: clearCollection ? null : (collectionId ?? this.collectionId),
    origin: origin ?? this.origin,
    extras: extras ?? this.extras,
    tags: tags ?? this.tags,
    favorite: favorite ?? this.favorite,
    extractors: extractors ?? this.extractors,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// JSON form. Secret request-local variable values are left out unless
  /// [includeSecrets] is true.
  Map<String, Object?> toJson({bool includeSecrets = false}) => {
    'id': id,
    'name': name,
    if (description != null) 'description': description,
    'method': method.label,
    'url': url,
    'params': [for (final p in params) p.toJson()],
    if (pathParams.isNotEmpty) 'pathParams': [for (final p in pathParams) p.toJson()],
    'headers': [for (final h in headers) h.toJson()],
    'body': body.toJson(),
    'auth': auth.toJson(),
    'variables': [for (final v in variables) v.toJson(includeSecrets: includeSecrets)],
    'settings': settings.toJson(),
    if (collectionId != null) 'collectionId': collectionId,
    'origin': origin.name,
    if (extras.isNotEmpty) 'extras': extras,
    if (tags.isNotEmpty) 'tags': tags,
    'favorite': favorite,
    if (extractors.isNotEmpty) 'extractors': [for (final e in extractors) e.toJson()],
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
  };

  /// True when the parts a user edits are the same in both (ignores id,
  /// timestamps and collection).
  bool sameContentAs(RequestSpec other) {
    Map<String, Object?> content(RequestSpec s) {
      final json = s.toJson(includeSecrets: true)
        ..remove('id')
        ..remove('createdAt')
        ..remove('updatedAt')
        ..remove('collectionId');
      return json;
    }

    return _deepEquals(content(this), content(other));
  }

  @override
  String toString() => 'RequestSpec(${method.label} $url)';
}

bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
