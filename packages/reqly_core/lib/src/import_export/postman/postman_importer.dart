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

/// Key under [RequestSpec.extras] holding a request's Postman `event` list
/// (pre-request and test scripts). Kept as data, never run.
const postmanEventsKey = 'postmanEvents';

/// Postman Collection v2.0 and v2.1. The collection becomes one top-level
/// folder carrying its variables and auth.
class PostmanImporter {
  PostmanImporter._(this._version);

  final String _version;
  final _counter = ImportCounter();
  int _scripts = 0;
  int _folderScripts = 0;
  int _responses = 0;
  int _secretVars = 0;
  final _unsupportedAuth = <String, int>{};
  final _unsupportedBodies = <String, int>{};
  final _unknownDynamic = <String>{};
  final _issues = <CompatIssue>[];

  static Bundle parse(Map<String, Object?> doc) {
    final info = _map(doc['info']) ?? const {};
    final schema = '${info['schema'] ?? ''}';
    final version = schema.contains('v2.0') ? '2.0' : '2.1';
    return PostmanImporter._(version)._collection(doc, info);
  }

  Bundle _collection(Map<String, Object?> doc, Map<String, Object?> info) {
    final name = _str(info['name']) ?? 'Postman collection';
    _folderScripts += _list(doc['event']).length;
    final root = BundleFolder(
      name: name,
      description: _description(info['description']),
      auth: _auth(doc['auth'], 'auth', folder: true),
      variables: _variables(doc['variable']),
      folders: _folders(_list(doc['item']), 'item', 1),
      requests: _requests(_list(doc['item']), 'item'),
    );
    final issues = <CompatIssue>[
      CompatIssue(IssueSeverity.info, '${root.requestCount} requests, ${root.folderCount} folders', note: 'imported'),
      if (root.auth is! InheritAuth)
        CompatIssue(IssueSeverity.info, '${_authName(root.auth)} auth on the collection', note: 'imported'),
      if (root.variables.isNotEmpty)
        CompatIssue(
          IssueSeverity.info,
          '${root.variables.length} collection variables${_secretVars > 0 ? ' ($_secretVars secret)' : ''}',
          note: 'imported',
        ),
      if (_scripts > 0)
        CompatIssue(IssueSeverity.warning, '$_scripts pre-request / test scripts', note: 'kept, not run'),
      if (_folderScripts > 0)
        CompatIssue(
          IssueSeverity.warning,
          '$_folderScripts scripts on the collection or folders',
          note: 'not kept: folders have no scripts',
        ),
      for (final MapEntry(:key, :value) in _unsupportedAuth.entries)
        CompatIssue(
          IssueSeverity.unsupported,
          '$key auth on $value ${value == 1 ? 'item' : 'items'}',
          note: 'unsupported, set to No auth',
        ),
      for (final MapEntry(:key, :value) in _unsupportedBodies.entries)
        CompatIssue(
          IssueSeverity.unsupported,
          '$key body on $value ${value == 1 ? 'request' : 'requests'}',
          note: _bodyNote(key),
        ),
      if (_unknownDynamic.isNotEmpty)
        CompatIssue(
          IssueSeverity.warning,
          'Postman dynamic values ${_unknownDynamic.take(4).join(', ')}${_unknownDynamic.length > 4 ? '…' : ''}',
          note: 'left as written; Reqly does not generate them',
        ),
      if (_responses > 0) CompatIssue(IssueSeverity.info, '$_responses saved example responses', note: 'not imported'),
      ..._issues,
    ];
    return Bundle(
      format: BundleFormat.postmanCollection,
      formatLabel: 'Postman Collection v$_version',
      name: name,
      folders: [root],
      issues: issues,
    );
  }

  static String _bodyNote(String kind) => switch (kind) {
    'GraphQL' => 'kept as JSON text',
    'Binary file' => 'file path kept as text',
    _ => 'left empty',
  };

  List<BundleFolder> _folders(List<Object?> items, String path, int depth) {
    ImportCounter.depth(depth, path);
    return [
      for (var i = 0; i < items.length; i++)
        if (_map(items[i]) case final item? when item['item'] is List) _folder(item, '$path[$i]', depth),
    ];
  }

  BundleFolder _folder(Map<String, Object?> item, String path, int depth) {
    _folderScripts += _list(item['event']).length;
    final children = _list(item['item']);
    return BundleFolder(
      name: _str(item['name']) ?? 'Folder',
      description: _description(item['description']),
      auth: _auth(item['auth'], '$path.auth', folder: true),
      variables: _variables(item['variable']),
      folders: _folders(children, '$path.item', depth + 1),
      requests: _requests(children, '$path.item'),
    );
  }

  List<RequestSpec> _requests(List<Object?> items, String path) => [
    for (var i = 0; i < items.length; i++)
      if (_map(items[i]) case final item? when item['item'] is! List) _request(item, '$path[$i]'),
  ];

  RequestSpec _request(Map<String, Object?> item, String path) {
    _counter.request(path);
    final events = _list(item['event']).whereType<Map<Object?, Object?>>().toList();
    _scripts += events.where((e) => _scriptText(e).trim().isNotEmpty).length;
    _responses += _list(item['response']).length;

    final raw = item['request'];
    final req = raw is String ? <String, Object?>{'url': raw, 'method': 'GET'} : (_map(raw) ?? const {});
    final methodText = (_str(req['method']) ?? 'GET').toUpperCase();
    final method = HttpMethod.tryParse(methodText);
    if (method == null) {
      _issues.add(
        CompatIssue(IssueSeverity.unsupported, 'Method $methodText', path: '$path.request.method', note: 'set to GET'),
      );
    }

    final (url, params, pathParams) = _url(req['url'], '$path.request.url');
    final headers = [
      for (final h in _list(req['header']))
        if (_map(h) case final m?)
          KeyValue(
            key: _dyn(_str(m['key']) ?? ''),
            value: _dyn(_valueText(m['value'])),
            enabled: m['disabled'] != true,
            description: _description(m['description']),
          ),
    ];
    return RequestSpec(
      name: _str(item['name']) ?? 'Request',
      description: _description(req['description'] ?? item['description']),
      method: method ?? HttpMethod.get,
      url: url,
      params: params,
      pathParams: pathParams,
      headers: headers,
      body: _body(req['body'], '$path.request.body'),
      auth: _auth(req['auth'], '$path.request.auth'),
      origin: RequestOrigin.postman,
      extras: events.isEmpty ? const {} : {postmanEventsKey: events},
    );
  }

  (String, List<KeyValue>, List<KeyValue>) _url(Object? raw, String path) {
    if (raw == null) return ('', const [], const []);
    if (raw is String) {
      final url = _dyn(raw);
      return (url, UrlQuery.paramsForUrl(url, const []), PathParams.sync(url, const []));
    }
    final m = _map(raw);
    if (m == null) throw ImportException('The URL is not a string or URL object.', path: path);
    var base = _str(m['raw']);
    if (base == null) {
      final protocol = _str(m['protocol']);
      final host = m['host'] is List ? _list(m['host']).join('.') : (_str(m['host']) ?? '');
      final segments = m['path'] is List ? _list(m['path']).map(_valueText).join('/') : (_str(m['path']) ?? '');
      final port = _str(m['port']);
      base =
          '${protocol == null ? '' : '$protocol://'}$host${port == null ? '' : ':$port'}'
          '${segments.isEmpty ? '' : '/$segments'}';
    }
    base = _dyn(UrlQuery.split(base).$1);
    final query = m['query'];
    final params = query is List
        ? [
            for (final q in query)
              if (_map(q) case final qm?)
                KeyValue(
                  key: _dyn(_str(qm['key']) ?? ''),
                  value: _dyn(_valueText(qm['value'])),
                  enabled: qm['disabled'] != true,
                  description: _description(qm['description']),
                ),
          ]
        : UrlQuery.paramsForUrl(_dyn(_str(m['raw']) ?? ''), const []);
    final url = UrlQuery.urlForParams(base, params);
    final vars = [
      for (final v in _list(m['variable']))
        if (_map(v) case final vm?) KeyValue(key: _str(vm['key']) ?? '', value: _dyn(_valueText(vm['value']))),
    ];
    return (url, params, PathParams.sync(url, vars));
  }

  RequestBody _body(Object? raw, String path) {
    final m = _map(raw);
    if (m == null || m['disabled'] == true) return const NoBody();
    switch (_str(m['mode'])) {
      case 'raw':
        final text = _dyn(_valueText(m['raw']));
        if (text.isEmpty) return const NoBody();
        final options = _map(_map(m['options'])?['raw']);
        final language = _str(options?['language']) ?? (text.trimLeft().startsWith(RegExp(r'[{\[]')) ? 'json' : 'text');
        return switch (language) {
          'json' => JsonBody(text),
          'xml' => XmlBody(text),
          'html' => TextBody(text, contentType: 'text/html'),
          'javascript' => TextBody(text, contentType: 'application/javascript'),
          _ => TextBody(text),
        };
      case 'urlencoded':
        return FormUrlEncodedBody([
          for (final f in _list(m['urlencoded']))
            if (_map(f) case final fm?)
              KeyValue(
                key: _dyn(_str(fm['key']) ?? ''),
                value: _dyn(_valueText(fm['value'])),
                enabled: fm['disabled'] != true,
              ),
        ]);
      case 'formdata':
        return MultipartBody([
          for (final f in _list(m['formdata']))
            if (_map(f) case final fm?)
              _str(fm['type']) == 'file'
                  ? MultipartPart(
                      key: _dyn(_str(fm['key']) ?? ''),
                      kind: MultipartKind.file,
                      filePaths: fm['src'] is List
                          ? _list(fm['src']).map(_valueText).toList()
                          : [if (_str(fm['src']) case final s? when s.isNotEmpty) s],
                      contentType: _str(fm['contentType']),
                      enabled: fm['disabled'] != true,
                    )
                  : MultipartPart(
                      key: _dyn(_str(fm['key']) ?? ''),
                      value: _dyn(_valueText(fm['value'])),
                      contentType: _str(fm['contentType']),
                      enabled: fm['disabled'] != true,
                    ),
        ]);
      case 'graphql':
        _bump(_unsupportedBodies, 'GraphQL');
        final g = _map(m['graphql']) ?? const {};
        final query = _valueText(g['query']).replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n');
        final variables = _valueText(g['variables']).trim();
        return JsonBody('{"query": "$query"${variables.isEmpty ? '' : ', "variables": $variables'}}');
      case 'file':
        _bump(_unsupportedBodies, 'Binary file');
        return TextBody(_valueText(_map(m['file'])?['src']));
      case null:
        return const NoBody();
      default:
        _bump(_unsupportedBodies, '${m['mode']}');
        return const NoBody();
    }
  }

  AuthConfig _auth(Object? raw, String path, {bool folder = false}) {
    final m = _map(raw);
    if (m == null) return const InheritAuth();
    final type = _str(m['type']) ?? 'noauth';
    String field(String key) {
      final section = m[type];
      if (section is List) {
        // v2.1: a list of {key, value}.
        for (final e in section) {
          if (_map(e) case final em? when em['key'] == key) return _dyn(_valueText(em['value']));
        }
        return '';
      }
      return _dyn(_valueText(_map(section)?[key]));
    }

    switch (type) {
      case 'noauth':
        return const NoAuth();
      case 'inherit':
        return const InheritAuth();
      case 'basic':
        return BasicAuth(username: field('username'), password: field('password'));
      case 'bearer':
        return BearerAuth(token: field('token'));
      case 'apikey':
        return ApiKeyAuth(
          name: field('key').isEmpty ? 'X-API-Key' : field('key'),
          value: field('value'),
          placement: field('in') == 'query' ? ApiKeyPlacement.query : ApiKeyPlacement.header,
        );
      default:
        _bump(_unsupportedAuth, _authTypeName(type));
        return const NoAuth();
    }
  }

  static String _authTypeName(String type) => switch (type) {
    'oauth2' => 'OAuth 2.0',
    'oauth1' => 'OAuth 1.0',
    'digest' => 'Digest',
    'hawk' => 'Hawk',
    'awsv4' => 'AWS Signature',
    'ntlm' => 'NTLM',
    'akamai' => 'Akamai EdgeGrid',
    'edgegrid' => 'Akamai EdgeGrid',
    'jwt' => 'JWT',
    'asap' => 'ASAP',
    _ => type,
  };

  static String _authName(AuthConfig a) => switch (a) {
    BasicAuth() => 'Basic',
    BearerAuth() => 'Bearer',
    ApiKeyAuth() => 'API key',
    NoAuth() => 'No',
    InheritAuth() => 'Inherited',
  };

  List<Variable> _variables(Object? raw) => [
    for (final v in _list(raw))
      if (_map(v) case final vm? when (_str(vm['key']) ?? '').isNotEmpty)
        () {
          final secret = _str(vm['type']) == 'secret';
          if (secret) _secretVars++;
          return Variable(
            key: _str(vm['key'])!,
            value: _dyn(_valueText(vm['value'])),
            enabled: vm['disabled'] != true,
            secret: secret,
          );
        }(),
  ];

  /// Rewrites Postman dynamic values Reqly knows and records the others.
  String _dyn(String text) {
    if (!text.contains(r'{{$')) return text;
    return text.replaceAllMapped(RegExp(r'\{\{\s*(\$[A-Za-z]+)\s*\}\}'), (m) {
      final alias = dynamicAliases[m.group(1)];
      if (alias == null) {
        _unknownDynamic.add(m.group(1)!);
        return m.group(0)!;
      }
      return '{{$alias}}';
    });
  }

  static void _bump(Map<String, int> map, String key) => map[key] = (map[key] ?? 0) + 1;
}

/// A Postman environment export.
abstract final class PostmanEnvironmentImporter {
  static Bundle parse(Map<String, Object?> doc) {
    final name = _str(doc['name']) ?? 'Environment';
    var secrets = 0;
    var disabled = 0;
    final vars = <Variable>[];
    for (final v in _list(doc['values'])) {
      final m = _map(v);
      final key = _str(m?['key']) ?? '';
      if (m == null || key.isEmpty) continue;
      final secret = _str(m['type']) == 'secret';
      final enabled = m['enabled'] != false;
      if (secret) secrets++;
      if (!enabled) disabled++;
      vars.add(Variable(key: key, value: _valueText(m['value']), enabled: enabled, secret: secret));
    }
    return Bundle(
      format: BundleFormat.postmanEnvironment,
      formatLabel: 'Postman environment',
      name: name,
      environments: [BundleEnvironment(name: name, variables: vars)],
      issues: [
        CompatIssue(IssueSeverity.info, 'Environment "$name", ${vars.length} variables', note: 'imported'),
        if (secrets > 0) CompatIssue(IssueSeverity.info, '$secrets secret values', note: 'to the keychain'),
        if (disabled > 0) CompatIssue(IssueSeverity.warning, '$disabled disabled variables', note: 'imported, off'),
      ],
    );
  }
}

String _scriptText(Map<Object?, Object?> event) {
  final script = event['script'];
  if (script is! Map) return '';
  final exec = script['exec'];
  if (exec is List) return exec.join('\n');
  return '${exec ?? ''}';
}

/// The script lines of a kept Postman event, for display.
String postmanScriptText(Map<Object?, Object?> event) => _scriptText(event);

Map<String, Object?>? _map(Object? v) => v is Map ? v.cast<String, Object?>() : null;
List<Object?> _list(Object? v) => v is List ? v : const [];
String? _str(Object? v) => v is String ? v : (v is num || v is bool ? '$v' : null);
String _valueText(Object? v) => switch (v) {
  null => '',
  String() => v,
  num() || bool() => '$v',
  _ => '',
};
String? _description(Object? v) => switch (v) {
  String() when v.isNotEmpty => v,
  Map() => _str(v['content']),
  _ => null,
};
