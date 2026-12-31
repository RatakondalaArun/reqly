import 'dart:convert';

import '../../http/path_params.dart';
import '../../http/url_query.dart';
import '../../model/auth_config.dart';
import '../../model/http_method.dart';
import '../../model/key_value.dart';
import '../../model/request_body.dart';
import '../../model/request_spec.dart';
import '../../model/variable.dart';
import '../bundle.dart';
import '../compat.dart';

/// How operations are put into folders.
enum OpenApiGrouping { tags, paths }

/// OpenAPI 3.0 and 3.1, already decoded from JSON or YAML. One request per
/// operation under `{{base_url}}`; each server becomes an environment.
/// Only local `$ref`s are followed; nothing is fetched.
class OpenApiImporter {
  OpenApiImporter._(this._doc, this._grouping);

  final Map<String, Object?> _doc;
  final OpenApiGrouping _grouping;
  final _counter = ImportCounter();
  final _remoteRefs = <String>{};
  int _brokenRefs = 0;
  int _cookieParams = 0;
  final _unsupportedSecurity = <String, int>{};
  final _secretNames = <String>{};

  static const _methods = ['get', 'put', 'post', 'delete', 'options', 'head', 'patch', 'trace'];
  static const _maxExampleDepth = 6;

  static Bundle parse(Map<String, Object?> doc, {OpenApiGrouping grouping = OpenApiGrouping.tags}) {
    final version = '${doc['openapi']}';
    if (!version.startsWith('3.')) {
      throw ImportException('OpenAPI $version is not supported. Reqly reads OpenAPI 3.0 and 3.1.');
    }
    return OpenApiImporter._(doc, grouping)._run(version);
  }

  Bundle _run(String version) {
    final info = _map(_doc['info']) ?? const {};
    final title = _str(info['title']) ?? 'API';
    final paths = _map(_doc['paths']) ?? const {};
    final rootSecurity = _security(_doc['security']);

    // Folder name -> requests, in first-seen order (declared tags first).
    final groups = <String, List<RequestSpec>>{
      if (_grouping == OpenApiGrouping.tags)
        for (final t in _list(_doc['tags']))
          if (_str(_map(t)?['name']) case final n?) n: [],
    };
    final ungrouped = <RequestSpec>[];
    var operations = 0;
    var skippedTrace = 0;

    for (final MapEntry(key: path, value: rawItem) in paths.entries) {
      final item = _resolve(rawItem, 'paths.$path');
      if (item == null) continue;
      final shared = _list(item['parameters']);
      for (final method in _methods) {
        final op = _resolve(item[method], 'paths.$path.$method');
        if (op == null) continue;
        final at = 'paths.$path.$method';
        if (method == 'trace') {
          skippedTrace++;
          continue;
        }
        _counter.request(at);
        operations++;
        final spec = _operation(path, method, op, shared, at, rootSecurity);
        final group = switch (_grouping) {
          OpenApiGrouping.tags => _str(_list(op['tags']).firstOrNull),
          OpenApiGrouping.paths => path.split('/').where((s) => s.isNotEmpty).firstOrNull,
        };
        if (group == null) {
          ungrouped.add(spec);
        } else {
          (groups[group] ??= []).add(spec);
        }
      }
    }

    final environments = _environments();
    final root = BundleFolder(
      name: title,
      description: _str(info['description']),
      auth: rootSecurity ?? const InheritAuth(),
      folders: [
        for (final MapEntry(:key, :value) in groups.entries)
          if (value.isNotEmpty) BundleFolder(name: key, requests: value),
      ],
      requests: ungrouped,
    );
    final serverCount = _list(_doc['servers']).length;
    return Bundle(
      format: BundleFormat.openApi,
      formatLabel: 'OpenAPI $version',
      name: title,
      folders: [root],
      environments: environments,
      issues: [
        CompatIssue(IssueSeverity.info, '$operations operations in ${root.folders.length} folders', note: 'imported'),
        CompatIssue(
          IssueSeverity.info,
          serverCount == 0
              ? 'No servers: one environment with an empty base_url'
              : '$serverCount ${serverCount == 1 ? 'server' : 'servers'} as environments: ${environments.map((e) => e.name).join(', ')}',
          note: 'imported',
        ),
        if (root.auth is! InheritAuth)
          CompatIssue(IssueSeverity.info, '${_authName(root.auth)} auth on the API folder', note: 'imported'),
        if (_secretNames.isNotEmpty)
          CompatIssue(
            IssueSeverity.warning,
            'Credentials ${_secretNames.map((n) => '{{$n}}').join(', ')}',
            note: 'added as empty secrets; fill them in',
          ),
        for (final MapEntry(:key, :value) in _unsupportedSecurity.entries)
          CompatIssue(
            IssueSeverity.unsupported,
            '$key security on $value ${value == 1 ? 'operation' : 'operations'}',
            note: 'unsupported, set to No auth',
          ),
        if (_cookieParams > 0)
          CompatIssue(IssueSeverity.warning, '$_cookieParams cookie parameters', note: 'added as a Cookie header'),
        if (skippedTrace > 0) CompatIssue(IssueSeverity.unsupported, '$skippedTrace TRACE operations', note: 'skipped'),
        if (_remoteRefs.isNotEmpty)
          CompatIssue(
            IssueSeverity.unsupported,
            '${_remoteRefs.length} remote \$ref${_remoteRefs.length == 1 ? '' : 's'} (${_remoteRefs.take(2).join(', ')}${_remoteRefs.length > 2 ? '…' : ''})',
            note: 'not fetched; parts left empty',
          ),
        if (_brokenRefs > 0)
          CompatIssue(IssueSeverity.warning, '$_brokenRefs \$refs that point nowhere', note: 'left empty'),
      ],
    );
  }

  RequestSpec _operation(
    String path,
    String method,
    Map<String, Object?> op,
    List<Object?> shared,
    String at,
    AuthConfig? rootSecurity,
  ) {
    // Operation parameters override path-level ones with the same name and place.
    final params = <String, Map<String, Object?>>{};
    for (final p in [...shared, ..._list(op['parameters'])]) {
      final m = _resolve(p, '$at.parameters');
      if (m == null) continue;
      params['${m['in']}:${m['name']}'] = m;
    }
    final query = <KeyValue>[];
    final headers = <KeyValue>[];
    final pathValues = <KeyValue>[];
    final cookies = <String>[];
    for (final p in params.values) {
      final name = _str(p['name']) ?? '';
      if (name.isEmpty) continue;
      final example = _paramExample(p, '$at.parameters.$name');
      final required = p['required'] == true;
      final description = _str(p['description']);
      switch (_str(p['in'])) {
        case 'query':
          query.add(
            KeyValue(key: name, value: example, enabled: required || example.isNotEmpty, description: description),
          );
        case 'header':
          headers.add(
            KeyValue(key: name, value: example, enabled: required || example.isNotEmpty, description: description),
          );
        case 'path':
          pathValues.add(KeyValue(key: name, value: example, description: description));
        case 'cookie':
          _cookieParams++;
          cookies.add('$name=$example');
      }
    }
    if (cookies.isNotEmpty) headers.add(KeyValue(key: 'Cookie', value: cookies.join('; ')));

    final (body, contentType) = _requestBody(op['requestBody'], '$at.requestBody');
    if (contentType != null && !headers.any((h) => h.key.toLowerCase() == 'content-type')) {
      headers.insert(0, KeyValue(key: 'Content-Type', value: contentType));
    }

    final url = UrlQuery.urlForParams('{{base_url}}$path', query);
    final opSecurity = op.containsKey('security') ? _security(op['security']) ?? const NoAuth() : null;
    return RequestSpec(
      name: _str(op['summary']) ?? _str(op['operationId']) ?? '${method.toUpperCase()} $path',
      description: _str(op['description']),
      method: HttpMethod.tryParse(method.toUpperCase()) ?? HttpMethod.get,
      url: url,
      params: query,
      pathParams: PathParams.sync(url, pathValues),
      headers: headers,
      body: body,
      auth: opSecurity == null || opSecurity == rootSecurity ? const InheritAuth() : opSecurity,
      origin: RequestOrigin.openapi,
      extras: {if (_str(op['operationId']) case final id?) 'openapiOperationId': id},
    );
  }

  (RequestBody, String?) _requestBody(Object? raw, String at) {
    final rb = _resolve(raw, at);
    final content = _map(rb?['content']);
    if (content == null || content.isEmpty) return (const NoBody(), null);
    String? pick(bool Function(String) test) => content.keys.where(test).firstOrNull;
    final type =
        pick((t) => t == 'application/json' || t.endsWith('+json')) ??
        pick((t) => t == 'application/x-www-form-urlencoded') ??
        pick((t) => t == 'multipart/form-data') ??
        pick((t) => t.contains('xml')) ??
        content.keys.first;
    final media = _resolve(content[type], '$at.content') ?? const {};
    final schema = _resolve(media['schema'], '$at.schema');
    Object? example = _mediaExample(media, at);
    if (type.contains('json')) {
      example ??= _exampleFor(schema, 0, {});
      return (JsonBody(const JsonEncoder.withIndent('  ').convert(example)), type);
    }
    if (type == 'application/x-www-form-urlencoded' || type == 'multipart/form-data') {
      final props = _properties(schema);
      if (type == 'application/x-www-form-urlencoded') {
        return (
          FormUrlEncodedBody([
            for (final MapEntry(:key, :value) in props.entries)
              KeyValue(key: key, value: _scalar(_exampleFor(value, 1, {}))),
          ]),
          null,
        );
      }
      return (
        MultipartBody([
          for (final MapEntry(:key, :value) in props.entries)
            if (_str(value['format']) == 'binary' || _str(value['format']) == 'base64')
              MultipartPart(key: key, kind: MultipartKind.file)
            else
              MultipartPart(key: key, value: _scalar(_exampleFor(value, 1, {}))),
        ]),
        null,
      );
    }
    final text = example is String ? example : (example == null ? '' : '$example');
    if (type.contains('xml')) return (XmlBody(text), type);
    return (TextBody(text, contentType: type), type);
  }

  Object? _mediaExample(Map<String, Object?> media, String at) {
    if (media.containsKey('example')) return media['example'];
    final examples = _map(media['examples']);
    if (examples != null && examples.isNotEmpty) {
      final first = _resolve(examples.values.first, '$at.examples');
      if (first != null && first.containsKey('value')) return first['value'];
    }
    return null;
  }

  String _paramExample(Map<String, Object?> p, String at) {
    final media = _mediaExample(p, at);
    if (media != null) return _scalar(media);
    final schema = _resolve(p['schema'], '$at.schema');
    if (schema == null) return '';
    for (final key in ['example', 'default']) {
      if (schema[key] != null) return _scalar(schema[key]);
    }
    if (_list(schema['examples']).firstOrNull case final e?) return _scalar(e);
    if (_list(schema['enum']).firstOrNull case final e?) return _scalar(e);
    return '';
  }

  /// A small example value for [schema]: its own example or default, the
  /// first enum value, or a skeleton by type. Stops at [_maxExampleDepth]
  /// and on reference cycles.
  Object? _exampleFor(Map<String, Object?>? schema, int depth, Set<Map<String, Object?>> seen) {
    if (schema == null || depth > _maxExampleDepth || !seen.add(schema)) return null;
    try {
      if (schema.containsKey('example')) return schema['example'];
      if (_list(schema['examples']).firstOrNull case final e?) return e;
      if (schema.containsKey('default')) return schema['default'];
      if (_list(schema['enum']).firstOrNull case final e?) return e;
      if (schema.containsKey('const')) return schema['const'];
      for (final key in ['oneOf', 'anyOf']) {
        if (_list(schema[key]).firstOrNull case final first?) {
          return _exampleFor(_resolve(first, key), depth + 1, seen);
        }
      }
      if (schema['allOf'] is List) {
        final merged = <String, Object?>{};
        for (final part in _list(schema['allOf'])) {
          final v = _exampleFor(_resolve(part, 'allOf'), depth + 1, seen);
          if (v is Map) merged.addAll(v.cast<String, Object?>());
        }
        return merged;
      }
      var type = schema['type'];
      if (type is List) type = type.firstWhere((t) => t != 'null', orElse: () => 'null');
      type ??= schema.containsKey('properties') ? 'object' : (schema.containsKey('items') ? 'array' : null);
      switch (type) {
        case 'object':
          return {
            for (final MapEntry(:key, :value) in _properties(schema).entries)
              if (_str(value['readOnly']) != 'true') key: _exampleFor(value, depth + 1, seen),
          };
        case 'array':
          final item = _exampleFor(_resolve(schema['items'], 'items'), depth + 1, seen);
          return item == null ? <Object?>[] : [item];
        case 'integer':
          return 0;
        case 'number':
          return 0.0;
        case 'boolean':
          return true;
        case 'string':
          return switch (_str(schema['format'])) {
            'date-time' => '2026-01-01T00:00:00Z',
            'date' => '2026-01-01',
            'uuid' => '00000000-0000-0000-0000-000000000000',
            'email' => 'user@example.com',
            'uri' || 'url' => 'https://example.com',
            _ => 'string',
          };
        default:
          return null;
      }
    } finally {
      seen.remove(schema);
    }
  }

  Map<String, Map<String, Object?>> _properties(Map<String, Object?>? schema) {
    final props = _map(schema?['properties']) ?? const {};
    return {
      for (final MapEntry(:key, :value) in props.entries)
        if (_resolve(value, 'properties.$key') case final s?) key: s,
    };
  }

  /// The auth for a security requirement list, or null when there is none.
  AuthConfig? _security(Object? raw) {
    if (raw is! List) return null;
    if (raw.isEmpty) return const NoAuth();
    final first = _map(raw.first);
    if (first == null || first.isEmpty) return const NoAuth(); // `{}` means optional auth
    final name = first.keys.first;
    final schemes = _map(_map(_doc['components'])?['securitySchemes']) ?? const {};
    final scheme = _resolve(schemes[name], 'components.securitySchemes.$name');
    if (scheme == null) return null;
    switch ((_str(scheme['type']), _str(scheme['scheme'])?.toLowerCase())) {
      case ('http', 'bearer'):
        _secretNames.add('token');
        return const BearerAuth(token: '{{token}}');
      case ('http', 'basic'):
        _secretNames.addAll(['username', 'password']);
        return const BasicAuth(username: '{{username}}', password: '{{password}}');
      case ('apiKey', _) when scheme['in'] == 'header' || scheme['in'] == 'query':
        _secretNames.add('api_key');
        return ApiKeyAuth(
          name: _str(scheme['name']) ?? 'X-API-Key',
          value: '{{api_key}}',
          placement: scheme['in'] == 'query' ? ApiKeyPlacement.query : ApiKeyPlacement.header,
        );
      case (final type, final s):
        final label = switch (type) {
          'oauth2' => 'OAuth 2.0',
          'openIdConnect' => 'OpenID Connect',
          'mutualTLS' => 'Mutual TLS',
          'apiKey' => 'API key in cookie',
          'http' => 'HTTP ${s ?? ''}'.trim(),
          _ => '$type',
        };
        _unsupportedSecurity[label] = (_unsupportedSecurity[label] ?? 0) + 1;
        return const NoAuth();
    }
  }

  List<BundleEnvironment> _environments() {
    final servers = _list(_doc['servers']).map(_map).whereType<Map<String, Object?>>().toList();
    Variable secret(String name) => Variable(key: name, value: '', secret: true);
    final credentials = [for (final n in _secretNames) secret(n)];
    if (servers.isEmpty) {
      return [
        BundleEnvironment(
          name: 'Default',
          variables: [
            Variable(key: 'base_url', value: ''),
            ...credentials,
          ],
        ),
      ];
    }
    final used = <String>{};
    return [
      for (var i = 0; i < servers.length; i++)
        () {
          final s = servers[i];
          var url = _str(s['url']) ?? '';
          final vars = _map(s['variables']) ?? const {};
          url = url.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (m) {
            final def = _map(vars[m.group(1)])?['default'];
            return def == null ? m.group(0)! : '$def';
          });
          if (url.endsWith('/')) url = url.substring(0, url.length - 1);
          var name = _str(s['description'])?.split('\n').first.trim() ?? '';
          if (name.isEmpty || name.length > 40) name = _hostOf(url) ?? 'Server ${i + 1}';
          var unique = name;
          for (var n = 2; !used.add(unique); n++) {
            unique = '$name ($n)';
          }
          return BundleEnvironment(
            name: unique,
            variables: [
              Variable(key: 'base_url', value: url),
              for (final n in _secretNames) secret(n),
            ],
          );
        }(),
    ];
  }

  static String? _hostOf(String url) => RegExp(r'^[a-z]+://([^/:]+)').firstMatch(url)?.group(1);

  /// [raw] as a map, following a local `$ref` chain. Remote refs are recorded
  /// and give null.
  Map<String, Object?>? _resolve(Object? raw, String at) {
    var current = _map(raw);
    final seen = <String>{};
    while (current != null && current[r'$ref'] is String) {
      final ref = current[r'$ref']! as String;
      if (!ref.startsWith('#')) {
        _remoteRefs.add(ref);
        return null;
      }
      if (!seen.add(ref)) return null; // a cycle of pure references
      final target = _pointer(ref);
      if (target == null) {
        _brokenRefs++;
        return null;
      }
      current = target;
    }
    return current;
  }

  Map<String, Object?>? _pointer(String ref) {
    Object? node = _doc;
    for (final raw in ref.substring(1).split('/').where((s) => s.isNotEmpty)) {
      final key = Uri.decodeComponent(raw).replaceAll('~1', '/').replaceAll('~0', '~');
      if (node is Map) {
        node = node[key];
        continue;
      }
      final index = int.tryParse(key);
      if (node is List && index != null && index < node.length) {
        node = node[index];
        continue;
      }
      return null;
    }
    return _map(node);
  }

  static String _authName(AuthConfig a) => switch (a) {
    BasicAuth() => 'Basic',
    BearerAuth() => 'Bearer',
    ApiKeyAuth() => 'API key',
    _ => 'No',
  };
}

Map<String, Object?>? _map(Object? v) => v is Map ? v.cast<String, Object?>() : null;
List<Object?> _list(Object? v) => v is List ? v : const [];
String? _str(Object? v) => v is String ? v : (v is num || v is bool ? '$v' : null);
String _scalar(Object? v) => switch (v) {
  null => '',
  String() => v,
  num() || bool() => '$v',
  _ => jsonEncode(v),
};
