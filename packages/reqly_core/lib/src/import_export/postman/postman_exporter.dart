import 'dart:convert';

import '../../http/url_query.dart';
import '../../model/auth_config.dart';
import '../../model/key_value.dart';
import '../../model/request_body.dart';
import '../../model/request_spec.dart';
import '../../model/variable.dart';
import '../../util/ids.dart';
import '../bundle.dart';
import 'postman_importer.dart' show postmanEventsKey;

/// Postman Collection v2.1. Kept Postman scripts go back out; tags and
/// request variables (which Postman requests do not have) do not.
abstract final class PostmanCollectionExporter {
  static const schema = 'https://schema.getpostman.com/json/collection/v2.1.0/collection.json';

  /// What the format loses, for the Export dialog.
  static const losses = 'Tags, favourites and extract rules are lost; request variables are not exported';

  /// A bundle with one top-level folder and nothing else becomes that
  /// collection; otherwise the bundle is the collection.
  static String export(Bundle bundle, {bool includeSecrets = false}) {
    final single = bundle.folders.length == 1 && bundle.requests.isEmpty ? bundle.folders.single : null;
    final root = single ?? BundleFolder(name: bundle.name, folders: bundle.folders, requests: bundle.requests);

    Map<String, Object?>? auth(AuthConfig a) => switch (a) {
      InheritAuth() => null,
      NoAuth() => {'type': 'noauth'},
      BasicAuth(:final username, :final password) => {
        'type': 'basic',
        'basic': [_kv('username', username), _kv('password', password)],
      },
      BearerAuth(:final token) => {
        'type': 'bearer',
        'bearer': [_kv('token', token)],
      },
      ApiKeyAuth(:final name, :final value, :final placement) => {
        'type': 'apikey',
        'apikey': [
          _kv('key', name),
          _kv('value', value),
          _kv('in', placement == ApiKeyPlacement.query ? 'query' : 'header'),
        ],
      },
    };

    List<Map<String, Object?>> variables(List<Variable> vars) => [
      for (final v in vars)
        {
          'key': v.key,
          'value': v.secret && !includeSecrets ? '' : (v.value ?? ''),
          if (v.secret) 'type': 'secret',
          if (!v.enabled) 'disabled': true,
        },
    ];

    Map<String, Object?> request(RequestSpec r) {
      final (base, _) = UrlQuery.split(r.url);
      final events = r.extras[postmanEventsKey];
      return {
        'name': r.displayName,
        if (events is List && events.isNotEmpty) 'event': events,
        'request': {
          'method': r.method.label,
          'header': [for (final h in r.headers) _row(h)],
          if (_body(r.body) case final b?) 'body': b,
          'url': {
            'raw': r.url,
            if (r.params.isNotEmpty) 'query': [for (final p in r.params) _row(p)],
            if (r.pathParams.isNotEmpty)
              'variable': [
                for (final p in r.pathParams) {'key': p.key, 'value': p.value},
              ],
            // Postman also reads these parts; raw alone is enough to rebuild them.
            ..._urlParts(base),
          },
          if (auth(r.auth) case final a?) 'auth': a,
          if (r.description != null) 'description': r.description,
        },
      };
    }

    Map<String, Object?> folder(BundleFolder f) => {
      'name': f.name,
      if (f.description != null) 'description': f.description,
      if (auth(f.auth) case final a?) 'auth': a,
      if (f.variables.isNotEmpty) 'variable': variables(f.variables),
      'item': [for (final c in f.folders) folder(c), for (final r in f.requests) request(r)],
    };

    final body = folder(root);
    return const JsonEncoder.withIndent('  ').convert({
      'info': {
        '_postman_id': newRandomUuid(),
        'name': root.name,
        if (root.description != null) 'description': root.description,
        'schema': schema,
      },
      'item': body['item'],
      if (body['auth'] != null) 'auth': body['auth'],
      if (body['variable'] != null) 'variable': body['variable'],
    });
  }

  static Map<String, Object?> _kv(String key, String value) => {'key': key, 'value': value, 'type': 'string'};

  static Map<String, Object?> _row(KeyValue kv) => {
    'key': kv.key,
    'value': kv.value,
    if (!kv.enabled) 'disabled': true,
    if (kv.description != null) 'description': kv.description,
  };

  static Map<String, Object?> _urlParts(String base) {
    final m = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://([^/]*)(.*)$').firstMatch(base);
    if (m == null) return {};
    final hostPort = m.group(2)!;
    final colon = hostPort.lastIndexOf(':');
    final host = colon > 0 && !hostPort.contains('}}', colon) ? hostPort.substring(0, colon) : hostPort;
    final port = colon > 0 && host != hostPort ? hostPort.substring(colon + 1) : null;
    return {
      'protocol': m.group(1),
      'host': host.split('.'),
      if (port != null) 'port': port,
      'path': m.group(3)!.split('/').where((s) => s.isNotEmpty).toList(),
    };
  }

  static Map<String, Object?>? _body(RequestBody body) => switch (body) {
    NoBody() => null,
    JsonBody(:final text) => _raw(text, 'json'),
    XmlBody(:final text) => _raw(text, 'xml'),
    TextBody(:final text, :final contentType) => _raw(text, switch (contentType) {
      'text/html' => 'html',
      'application/javascript' => 'javascript',
      _ => 'text',
    }),
    FormUrlEncodedBody(:final fields) => {
      'mode': 'urlencoded',
      'urlencoded': [for (final f in fields) _row(f)],
    },
    MultipartBody(:final parts) => {
      'mode': 'formdata',
      'formdata': [
        for (final p in parts)
          {
            'key': p.key,
            if (p.kind == MultipartKind.file) ...{
              'type': 'file',
              'src': p.filePaths.length == 1 ? p.filePaths.single : p.filePaths,
            } else ...{
              'type': 'text',
              'value': p.value,
            },
            if (p.contentType != null) 'contentType': p.contentType,
            if (!p.enabled) 'disabled': true,
          },
      ],
    },
  };

  static Map<String, Object?> _raw(String text, String language) => {
    'mode': 'raw',
    'raw': text,
    'options': {
      'raw': {'language': language},
    },
  };
}

/// One environment as a Postman environment file.
abstract final class PostmanEnvironmentExporter {
  static String export(BundleEnvironment env, {bool includeSecrets = false}) =>
      const JsonEncoder.withIndent('  ').convert({
        'id': newRandomUuid(),
        'name': env.name,
        'values': [
          for (final v in env.variables)
            {
              'key': v.key,
              'value': v.secret && !includeSecrets ? '' : (v.value ?? ''),
              'type': v.secret ? 'secret' : 'default',
              'enabled': v.enabled,
            },
        ],
        '_postman_variable_scope': 'environment',
      });
}
