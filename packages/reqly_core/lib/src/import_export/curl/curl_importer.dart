import 'dart:convert';

import 'package:meta/meta.dart';

import '../../http/path_params.dart';
import '../../http/url_query.dart';
import '../../model/auth_config.dart';
import '../../model/http_method.dart';
import '../../model/key_value.dart';
import '../../model/request_body.dart';
import '../../model/request_settings.dart';
import '../../model/request_spec.dart';
import '../compat.dart';
import 'curl_tokenizer.dart';

@immutable
class CurlImportResult {
  const CurlImportResult(this.spec, this.issues);

  final RequestSpec spec;
  final List<CompatIssue> issues;

  /// A one-line summary, for example `POST · 2 headers · JSON body · Bearer auth`.
  String get summary {
    final s = spec;
    final enabledParams = s.params.where((p) => p.enabled).length;
    final bits = <String>[
      s.method.label,
      '${s.headers.length} header${s.headers.length == 1 ? '' : 's'}',
      if (enabledParams > 0) '$enabledParams param${enabledParams == 1 ? '' : 's'}',
      switch (s.body) {
        JsonBody() => 'JSON body',
        TextBody() => 'text body',
        XmlBody() => 'XML body',
        FormUrlEncodedBody() => 'form body',
        MultipartBody() => 'multipart body',
        NoBody() => '',
      },
      switch (s.auth) {
        BearerAuth() => 'Bearer auth',
        BasicAuth() => 'Basic auth',
        _ => '',
      },
      if (s.settings.verifyTls == false) 'TLS check off',
    ].where((b) => b.isNotEmpty);
    return bits.join(' · ');
  }
}

/// Parses `curl` command lines into a [RequestSpec].
abstract final class CurlImporter {
  /// True when [text] looks like a curl command (after trimming).
  static bool looksLikeCurl(String text) => RegExp(r'^\s*curl(\.exe)?\s').hasMatch(text);

  static const Map<String, String> _withArg = {
    '-X': 'method', '--request': 'method',
    '-H': 'header', '--header': 'header',
    '-d': 'data', '--data': 'data', '--data-raw': 'raw', '--data-binary': 'data',
    '--data-ascii': 'data', '--data-urlencode': 'urlencode', '--json': 'json',
    '-F': 'form', '--form': 'form', '--form-string': 'formString',
    '-u': 'user', '--user': 'user',
    '-b': 'cookie', '--cookie': 'cookie',
    '-A': 'agent', '--user-agent': 'agent',
    '-e': 'referer', '--referer': 'referer',
    '--url': 'url',
    '-m': 'maxTime', '--max-time': 'maxTime',
    // Accepted with their argument but not used:
    '-o': 'skip', '--output': 'skip', '--connect-timeout': 'skip', '-x': 'proxy',
    '--proxy': 'proxy', '-w': 'skip', '--write-out': 'skip', '--retry': 'skip',
    '-c': 'skip', '--cookie-jar': 'skip', '--cacert': 'skip', '--cert': 'skip', '--key': 'skip',
    '-K': 'config', '--config': 'config',
  };

  static const Set<String> _quiet = {
    '-s',
    '--silent',
    '-S',
    '--show-error',
    '-i',
    '--include',
    '-v',
    '--verbose',
    '-f',
    '--fail',
    '--fail-with-body',
    '-#',
    '--progress-bar',
    '-N',
    '--no-buffer',
    '--http1.1',
    '--http2',
    '-sS',
    '-Ss',
    '-sL',
    '-Ls',
    '-fsSL',
    '-sSL',
  };

  /// Parses [command]. Throws [FormatException] when it is not a curl command
  /// or has no URL.
  static CurlImportResult parse(String command) {
    final tokens = tokenizeShell(command.trim());
    if (tokens.isEmpty || !(tokens.first == 'curl' || tokens.first == 'curl.exe')) {
      throw const FormatException('The text does not start with curl.');
    }
    String? method;
    String? url;
    var getMode = false;
    var insecure = false;
    var followRedirects = false;
    String? json;
    String? user;
    int? timeoutMs;
    final headers = <KeyValue>[];
    final data = <String>[];
    final form = <(String, bool)>[];
    final issues = <CompatIssue>[];

    for (var i = 1; i < tokens.length; i++) {
      var t = tokens[i];
      String? value;
      if (t.startsWith('--') && t.contains('=')) {
        final eq = t.indexOf('=');
        value = t.substring(eq + 1);
        t = t.substring(0, eq);
      } else if (t.length > 2 && t.startsWith('-') && !t.startsWith('--') && _withArg.containsKey(t.substring(0, 2))) {
        value = t.substring(2);
        t = t.substring(0, 2);
      }
      final kind = _withArg[t];
      if (kind != null) {
        if (value == null) {
          i++;
          value = i < tokens.length ? tokens[i] : '';
        }
        switch (kind) {
          case 'method':
            method = value.toUpperCase();
          case 'header':
            final c = value.indexOf(':');
            if (c > 0) {
              headers.add(KeyValue(key: value.substring(0, c).trim(), value: value.substring(c + 1).trim()));
            } else {
              issues.add(CompatIssue(IssueSeverity.warning, 'Skipped header without a colon: "$value".'));
            }
          case 'data':
            if (value.startsWith('@')) {
              issues.add(
                CompatIssue(
                  IssueSeverity.unsupported,
                  'Body from file ${value.substring(1)} was not read; add it in the Body tab.',
                ),
              );
            } else {
              data.add(value);
            }
          case 'raw':
            data.add(value);
          case 'urlencode':
            final eq = value.indexOf('=');
            data.add(
              eq < 0
                  ? Uri.encodeQueryComponent(value)
                  : '${value.substring(0, eq + 1)}${Uri.encodeQueryComponent(value.substring(eq + 1))}',
            );
          case 'json':
            json = (json ?? '') + value;
          case 'form':
            form.add((value, true));
          case 'formString':
            form.add((value, false));
          case 'user':
            user = value;
          case 'cookie':
            if (value.contains('=')) {
              headers.add(KeyValue(key: 'Cookie', value: value));
            } else {
              issues.add(CompatIssue(IssueSeverity.unsupported, 'Cookie file $value was not read.'));
            }
          case 'agent':
            headers.add(KeyValue(key: 'User-Agent', value: value));
          case 'referer':
            headers.add(KeyValue(key: 'Referer', value: value));
          case 'url':
            url = value;
          case 'maxTime':
            final secs = double.tryParse(value);
            if (secs != null) timeoutMs = (secs * 1000).round();
          case 'proxy':
            issues.add(
              CompatIssue(IssueSeverity.unsupported, 'Proxy $value was not applied; set a proxy in Settings.'),
            );
          case 'config':
            issues.add(const CompatIssue(IssueSeverity.unsupported, 'curl config files (-K) are not read.'));
          case 'skip':
            break;
        }
        continue;
      }
      switch (t) {
        case '-G' || '--get':
          getMode = true;
        case '-I' || '--head':
          method = 'HEAD';
        case '-k' || '--insecure':
          insecure = true;
        case '-L' || '--location':
          followRedirects = true;
        case '--compressed':
          break;
        default:
          if (_quiet.contains(t)) break;
          if (t.startsWith('-') && t.length > 1) {
            issues.add(CompatIssue(IssueSeverity.info, 'Ignored option $t.'));
          } else {
            url ??= t;
          }
      }
    }

    if (url == null || url.isEmpty) {
      throw const FormatException('The curl command has no URL.');
    }
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(url)) url = 'http://$url';

    // Auth from headers or -u.
    AuthConfig auth = const NoAuth();
    final kept = <KeyValue>[];
    for (final h in headers) {
      if (h.key.toLowerCase() == 'authorization') {
        final bearer = RegExp(r'^Bearer\s+(.+)$', caseSensitive: false).firstMatch(h.value);
        if (bearer != null) {
          auth = BearerAuth(token: bearer.group(1)!.trim());
          continue;
        }
        final basic = RegExp(r'^Basic\s+(.+)$', caseSensitive: false).firstMatch(h.value);
        if (basic != null) {
          try {
            final decoded = utf8.decode(base64.decode(basic.group(1)!.trim()));
            final c = decoded.indexOf(':');
            if (c >= 0) {
              auth = BasicAuth(username: decoded.substring(0, c), password: decoded.substring(c + 1));
              continue;
            }
          } on FormatException {
            // Not valid base64: keep the header as written.
          }
        }
      }
      kept.add(h);
    }
    if (user != null) {
      final c = user.indexOf(':');
      auth = BasicAuth(username: c < 0 ? user : user.substring(0, c), password: c < 0 ? '' : user.substring(c + 1));
    }

    String? contentType;
    for (final h in kept) {
      if (h.key.toLowerCase() == 'content-type') contentType = h.value.toLowerCase();
    }

    RequestBody body = const NoBody();
    if (json != null) {
      body = JsonBody(_pretty(json));
      if (contentType == null) kept.add(KeyValue(key: 'Content-Type', value: 'application/json'));
      if (!kept.any((h) => h.key.toLowerCase() == 'accept')) {
        kept.add(KeyValue(key: 'Accept', value: 'application/json'));
      }
    } else if (form.isNotEmpty) {
      body = MultipartBody([
        for (final (f, allowFile) in form)
          () {
            final eq = f.indexOf('=');
            final key = eq < 0 ? f : f.substring(0, eq);
            var v = eq < 0 ? '' : f.substring(eq + 1);
            String? type;
            final typeAt = v.indexOf(';type=');
            if (typeAt >= 0) {
              type = v.substring(typeAt + 6);
              v = v.substring(0, typeAt);
            }
            if (allowFile && v.startsWith('@')) {
              return MultipartPart(key: key, kind: MultipartKind.file, filePaths: [v.substring(1)], contentType: type);
            }
            if (allowFile && v.startsWith('<')) {
              issues.add(
                CompatIssue(
                  IssueSeverity.unsupported,
                  'Field "$key" reads from file ${v.substring(1)}; it was imported empty.',
                ),
              );
              return MultipartPart(key: key);
            }
            return MultipartPart(key: key, value: v, contentType: type);
          }(),
      ]);
      // The boundary in a pasted Content-Type would be wrong for our body.
      kept.removeWhere((h) => h.key.toLowerCase() == 'content-type' && h.value.toLowerCase().startsWith('multipart/'));
    } else if (data.isNotEmpty) {
      final raw = data.join('&');
      if (getMode) {
        url = url.contains('?') ? '$url&$raw' : '$url?$raw';
      } else {
        Object? parsed;
        try {
          parsed = jsonDecode(raw);
        } on FormatException {
          parsed = null;
        }
        final looksForm = RegExp(r'^[^=&\s]+=[^&]*(&[^=&\s]+=[^&]*)*$').hasMatch(raw);
        if ((contentType?.contains('json') ?? false) || (contentType == null && (parsed is Map || parsed is List))) {
          body = JsonBody(_pretty(raw));
        } else if ((contentType?.contains('x-www-form-urlencoded') ?? false) || (contentType == null && looksForm)) {
          body = FormUrlEncodedBody([
            for (final pair in raw.split('&'))
              if (pair.isNotEmpty)
                () {
                  final eq = pair.indexOf('=');
                  String dec(String s) {
                    try {
                      return Uri.decodeQueryComponent(s);
                    } on Object {
                      return s;
                    }
                  }

                  return KeyValue(
                    key: dec(eq < 0 ? pair : pair.substring(0, eq)),
                    value: eq < 0 ? '' : dec(pair.substring(eq + 1)),
                  );
                }(),
          ]);
          if (contentType == null) {
            // curl sends this type for -d; keep it visible so the request is the same.
            kept.add(KeyValue(key: 'Content-Type', value: 'application/x-www-form-urlencoded'));
          }
        } else if (contentType?.contains('xml') ?? false) {
          body = XmlBody(raw);
        } else {
          body = TextBody(raw);
        }
      }
    }

    final httpMethod = method == null
        ? (body is NoBody ? HttpMethod.get : HttpMethod.post)
        : HttpMethod.tryParse(method);
    if (httpMethod == null) {
      issues.add(CompatIssue(IssueSeverity.unsupported, 'Method $method is not supported; using GET.'));
    }

    final (_, query) = UrlQuery.split(url);
    final spec = RequestSpec(
      method: httpMethod ?? HttpMethod.get,
      url: url,
      params: UrlQuery.parse(query),
      pathParams: PathParams.sync(url, const []),
      headers: kept,
      body: body,
      auth: auth,
      settings: RequestSettings(
        verifyTls: insecure ? false : null,
        followRedirects: followRedirects ? true : null,
        timeoutMs: timeoutMs,
      ),
      origin: RequestOrigin.curl,
    );
    return CurlImportResult(spec, issues);
  }

  static String _pretty(String text) {
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
    } on FormatException {
      return text;
    }
  }
}
