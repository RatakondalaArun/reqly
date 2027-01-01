import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../model/auth_config.dart';
import '../model/execution.dart';
import '../model/key_value.dart';
import '../model/request_body.dart';
import '../model/request_settings.dart';
import '../model/request_spec.dart';
import '../model/variable.dart';
import '../variables/variable_resolver.dart';
import 'path_params.dart';
import 'resolved_request.dart';
import 'url_query.dart';

/// Thrown by [RequestBuilder.resolve] when the request cannot be sent at all.
class RequestBuildException implements Exception {
  const RequestBuildException(this.error);

  final ExecutionError error;

  @override
  String toString() => 'RequestBuildException(${error.message})';
}

/// Turns a [RequestSpec] into a [ResolvedRequest]. Pure: no I/O.
class RequestBuilder {
  const RequestBuilder({this.defaults = const EffectiveSettings()});

  final EffectiveSettings defaults;

  /// Resolves [spec] against [chain].
  ///
  /// [inheritedAuth] is the auth of the nearest collection or folder that
  /// sets one, used when the spec's auth is [InheritAuth].
  ResolvedRequest resolve(RequestSpec spec, VariableScopeChain chain, {AuthConfig? inheritedAuth}) {
    final local = VariableScope.fromVariables(ScopeKind.local, spec.variables);
    final effectiveChain = local.values.isEmpty && local.unavailable.isEmpty
        ? chain
        : VariableScopeChain([local, ...chain.scopes.where((s) => s.kind != ScopeKind.local)]);

    final missing = <String>[];
    String sub(String input) {
      final r = effectiveChain.resolve(input);
      for (final name in r.unresolved) {
        if (!missing.contains(name)) missing.add(name);
      }
      return r.text;
    }

    // URL: the query string in spec.url is the source of truth for enabled
    // params (the editor keeps them in step), so rebuild from the rows to
    // honour per-row resolution and encoding.
    final rawUrl = spec.url.trim();
    if (rawUrl.isEmpty) {
      throw const RequestBuildException(
        ExecutionError(ExecutionErrorKind.invalidUrl, 'Enter a URL to send the request.'),
      );
    }
    final (rawBase, rawQuery) = UrlQuery.split(rawUrl);
    final rows = spec.params.isNotEmpty ? spec.params : UrlQuery.parse(rawQuery);
    // Path variables first, so a value can itself use {{variables}}. Rows are
    // re-synced with the URL in case the stored list is stale.
    final pathRows = {for (final p in PathParams.sync(rawBase, spec.pathParams)) p.key: p};
    final emptyPath = <String>[];
    final withPath = PathParams.apply(rawBase, (name) {
      final value = sub(pathRows[name]?.value ?? '');
      if (value.isEmpty) {
        if (!emptyPath.contains(name)) emptyPath.add(name);
        return null;
      }
      return _encodePathSegment(value);
    });
    var base = sub(withPath).trim();
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(base)) {
      base = 'http://$base';
    }
    // A variable no scope defines is left as written. In the path or query it
    // is sent that way, with a warning; in the host it cannot be sent at all.
    final hostVars = _undefinedInAuthority(base);
    if (hostVars.isNotEmpty) {
      final names = hostVars.map((n) => '{{$n}}').toList();
      final list = names.length == 1
          ? names.single
          : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
      throw RequestBuildException(
        ExecutionError(
          ExecutionErrorKind.undefinedVariable,
          names.length == 1
              ? 'The URL uses $list, which is not defined in the active environment or any other scope.'
              : 'The URL uses $list, which are not defined in the active environment or any other scope.',
        ),
      );
    }
    // Messages name the host at most, never the whole URL: it can hold a token.
    final Uri baseUri;
    try {
      baseUri = Uri.parse(base);
    } on FormatException catch (e) {
      throw RequestBuildException(
        ExecutionError(ExecutionErrorKind.invalidUrl, 'The URL is not valid.', detail: e.message),
      );
    }
    if (baseUri.scheme != 'http' && baseUri.scheme != 'https') {
      throw RequestBuildException(
        ExecutionError(
          ExecutionErrorKind.invalidUrl,
          'Only http and https URLs are supported, not "${baseUri.scheme}".',
        ),
      );
    }
    if (baseUri.host.isEmpty) {
      throw const RequestBuildException(ExecutionError(ExecutionErrorKind.invalidUrl, 'The URL has no host name.'));
    }
    // Uri.parse percent-encodes characters a host cannot have, and the socket
    // then fails with an unreadable error. Non-ASCII (IDN) names are left to
    // the resolver; spaces, braces and the like are never valid.
    if (RegExp(r'[\s{}<>"\\^`|%]').hasMatch(_decodeHost(baseUri.host))) {
      throw RequestBuildException(
        ExecutionError(
          ExecutionErrorKind.invalidUrl,
          'The host name "${_decodeHost(baseUri.host)}" is not valid: host names cannot have spaces or characters such as { and %.',
        ),
      );
    }

    final queryParts = <String>[
      for (final p in rows)
        if (p.enabled && p.key.isNotEmpty) _encodeQueryPair(sub(p.key), sub(p.value), p.value.isEmpty),
    ];

    // Auth.
    final auth = switch (spec.auth) {
      InheritAuth() => inheritedAuth ?? const NoAuth(),
      final other => other,
    };
    final headers = <(String, String)>[
      for (final h in spec.headers)
        if (h.enabled && h.key.trim().isNotEmpty) (h.key.trim(), sub(h.value)),
    ];
    final warnings = <String>[];
    bool hasHeader(String name) => headers.any((h) => h.$1.toLowerCase() == name.toLowerCase());

    switch (auth) {
      case BasicAuth(:final username, :final password):
        final token = base64.encode(utf8.encode('${sub(username)}:${sub(password)}'));
        if (hasHeader('authorization')) {
          warnings.add('An Authorization header is set, so Basic auth was not applied.');
        } else {
          headers.add(('Authorization', 'Basic $token'));
        }
      case BearerAuth(:final token, :final prefix):
        if (hasHeader('authorization')) {
          warnings.add('An Authorization header is set, so the bearer token was not applied.');
        } else {
          final p = prefix.trim();
          headers.add(('Authorization', p.isEmpty ? sub(token) : '$p ${sub(token)}'));
        }
      case ApiKeyAuth(:final name, :final value, :final placement):
        if (name.trim().isNotEmpty) {
          if (placement == ApiKeyPlacement.query) {
            queryParts.add(_encodeQueryPair(sub(name), sub(value), false));
          } else if (hasHeader(name)) {
            warnings.add('A "$name" header is set, so the API key was not applied.');
          } else {
            headers.add((name.trim(), sub(value)));
          }
        }
      case NoAuth():
      case InheritAuth():
        break;
    }

    // Body.
    final body = _encodeBody(spec.body, sub, spec.method.allowsBody, warnings);
    final defaultType = switch (body) {
      MultipartPayload(:final boundary) => 'multipart/form-data; boundary=$boundary',
      EmptyPayload() => null,
      _ => spec.body.defaultContentType,
    };
    if (defaultType != null && !hasHeader('content-type')) {
      headers.add(('Content-Type', defaultType));
    }

    final query = queryParts.join('&');
    final uriText = query.isEmpty ? baseUri.toString() : '${_stripQuery(baseUri)}?$query';
    final Uri uri;
    try {
      uri = Uri.parse(uriText);
    } on FormatException catch (e) {
      throw RequestBuildException(
        ExecutionError(ExecutionErrorKind.invalidUrl, 'The URL is not valid.', detail: e.message),
      );
    }

    for (final name in emptyPath.reversed) {
      warnings.insert(0, 'Path variable :$name has no value, so it was sent as written.');
    }
    for (final name in missing) {
      warnings.insert(
        0,
        effectiveChain.isUnavailableSecret(name)
            ? '{{$name}} is a secret whose value is unavailable (the system keychain could not be read).'
            : '{{$name}} is not defined in any scope.',
      );
    }

    return ResolvedRequest(
      method: spec.method,
      uri: uri,
      headers: headers,
      body: body,
      settings: spec.settings.resolve(defaults),
      warnings: warnings,
    );
  }

  static String _stripQuery(Uri uri) {
    final s = uri.toString();
    final q = s.indexOf('?');
    return q < 0 ? s : s.substring(0, q);
  }

  /// Encodes one query pair. Already-escaped `%XX` sequences are kept.
  static String _encodeQueryPair(String key, String value, bool keyOnly) {
    final k = _encodeComponent(key);
    if (keyOnly && value.isEmpty) return k;
    return '$k=${_encodeComponent(value)}';
  }

  static final RegExp _escaped = RegExp('%[0-9A-Fa-f]{2}');

  /// Encodes a path segment value: `/`, `?`, `#` and spaces are escaped;
  /// existing `%XX` escapes are kept.
  /// Names of `{{variables}}` left in the user info, host or port of [url].
  static List<String> _undefinedInAuthority(String url) {
    final rest = url.substring(url.indexOf('://') + 3);
    final end = rest.indexOf(RegExp('[/?#]'));
    final authority = end < 0 ? rest : rest.substring(0, end);
    final names = <String>[];
    for (final m in RegExp(r'\{\{\s*([^{}]*?)\s*\}\}').allMatches(authority)) {
      final name = m[1]!;
      if (!names.contains(name)) names.add(name);
    }
    return names;
  }

  static String _decodeHost(String host) {
    try {
      return Uri.decodeComponent(host);
    } on ArgumentError {
      return host;
    }
  }

  static String _encodePathSegment(String s) {
    final buf = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final m = _escaped.matchAsPrefix(s, i);
      if (m != null) {
        buf.write(m.group(0));
        i = m.end;
        continue;
      }
      final ch = s[i];
      buf.write(RegExp(r"[A-Za-z0-9\-._~!$&'()*+,;=:@]").hasMatch(ch) ? ch : Uri.encodeComponent(ch));
      i += 1;
    }
    return buf.toString();
  }

  static String _encodeComponent(String s) {
    final buf = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final m = _escaped.matchAsPrefix(s, i);
      if (m != null) {
        buf.write(m.group(0));
        i = m.end;
        continue;
      }
      final ch = s[i];
      buf.write(_unreserved.hasMatch(ch) ? ch : Uri.encodeQueryComponent(ch));
      i += 1;
    }
    return buf.toString();
  }

  static final RegExp _unreserved = RegExp(r"[A-Za-z0-9\-._~!$'()*,;:@/?]");

  BodyPayload _encodeBody(RequestBody body, String Function(String) sub, bool methodAllowsBody, List<String> warnings) {
    final payload = switch (body) {
      NoBody() => const EmptyPayload(),
      JsonBody(:final text) => BytesPayload(_utf8(sub(text))),
      TextBody(:final text) => BytesPayload(_utf8(sub(text))),
      XmlBody(:final text) => BytesPayload(_utf8(sub(text))),
      FormUrlEncodedBody(:final fields) => BytesPayload(_utf8(_formEncode(fields, sub))),
      MultipartBody(:final parts) => MultipartPayload(_boundary(), [
        for (final p in parts)
          if (p.enabled && p.key.isNotEmpty)
            if (p.kind == MultipartKind.text)
              MultipartField.text(sub(p.key), sub(p.value))
            else
              for (final path in p.filePaths) MultipartField.file(sub(p.key), path, contentType: p.contentType),
      ]),
    };
    if (!methodAllowsBody && payload is! EmptyPayload) {
      warnings.add('GET and HEAD requests usually have no body; some servers ignore or reject it.');
    }
    return payload;
  }

  static Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

  static String _formEncode(List<KeyValue> fields, String Function(String) sub) => [
    for (final f in fields)
      if (f.enabled && f.key.isNotEmpty)
        '${Uri.encodeQueryComponent(sub(f.key))}=${Uri.encodeQueryComponent(sub(f.value))}',
  ].join('&');

  static String _boundary() {
    final r = Random.secure();
    final chars = List.generate(24, (_) => r.nextInt(36).toRadixString(36)).join();
    return '----reqly$chars';
  }
}

/// Convenience: a scope of request-local variables.
VariableScope localScope(List<Variable> vars) => VariableScope.fromVariables(ScopeKind.local, vars);
