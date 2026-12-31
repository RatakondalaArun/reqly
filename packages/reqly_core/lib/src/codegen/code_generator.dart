import 'dart:convert';

import '../http/request_builder.dart';
import '../http/resolved_request.dart';
import '../model/auth_config.dart';
import '../model/http_method.dart';
import '../model/request_spec.dart';
import '../variables/variable_resolver.dart';

enum CodeLanguage {
  curl('cURL'),
  fetch('JavaScript'),
  python('Python'),
  go('Go');

  const CodeLanguage(this.label);

  final String label;
}

/// A chain whose secret values are replaced by markers, so code built from
/// the resolved request can read them from environment variables instead.
class SecretPlaceholders {
  SecretPlaceholders._(this.chain, this.names);

  /// Masks every secret in [source]. The same name in several scopes maps to
  /// one placeholder.
  factory SecretPlaceholders.mask(VariableScopeChain source) {
    final names = <String>[];
    int indexOf(String name) {
      final i = names.indexOf(name);
      if (i >= 0) return i;
      names.add(name);
      return names.length - 1;
    }

    final scopes = [
      for (final s in source.scopes)
        VariableScope(
          s.kind,
          {
            for (final MapEntry(:key, :value) in s.values.entries)
              key: s.secretNames.contains(key) ? marker(indexOf(key)) : value,
          },
          label: s.label,
          secretNames: s.secretNames,
          unavailable: s.unavailable,
        ),
    ];
    return SecretPlaceholders._(VariableScopeChain(scopes), names);
  }

  /// Resolve with this chain: secrets come out as markers.
  final VariableScopeChain chain;

  /// Variable names, by marker index.
  final List<String> names;

  /// Letters and digits only, so URL and form encoding leave it alone.
  static String marker(int i) => 'RQSECRET${i}Z';
  static final RegExp _markers = RegExp(r'RQSECRET(\d+)Z');

  /// `access_token` → `ACCESS_TOKEN`.
  String envName(int i) {
    var n = names[i].replaceAll(RegExp('[^A-Za-z0-9]+'), '_').toUpperCase();
    n = n.replaceAll(RegExp(r'^_+|_+$'), '');
    if (n.isEmpty || RegExp('^[0-9]').hasMatch(n)) n = '_$n';
    return n;
  }

  /// Splits [s] into literal text (String) and secret indexes (int).
  List<Object> split(String s) {
    final out = <Object>[];
    var last = 0;
    for (final m in _markers.allMatches(s)) {
      final i = int.parse(m.group(1)!);
      if (i >= names.length) continue;
      if (m.start > last) out.add(s.substring(last, m.start));
      out.add(i);
      last = m.end;
    }
    if (last < s.length || out.isEmpty) out.add(s.substring(last));
    return out;
  }

  /// The environment variable names used in [code], in first-use order.
  List<String> usedIn(ResolvedRequest request) {
    final text = StringBuffer(request.uri.toString());
    for (final (k, v) in request.headers) {
      text.write('$k$v${_decodeBasic(v) ?? ''}');
    }
    if (request.body case BytesPayload(:final bytes)) text.write(utf8.decode(bytes, allowMalformed: true));
    if (request.body case MultipartPayload(:final fields)) {
      for (final f in fields) {
        text.write('${f.name}${f.value ?? ''}');
      }
    }
    final seen = <String>[];
    for (final m in _markers.allMatches(text.toString())) {
      final i = int.parse(m.group(1)!);
      if (i < names.length && !seen.contains(envName(i))) seen.add(envName(i));
    }
    return seen;
  }
}

/// `user:pass` from a `Basic …` header value, or null.
String? _decodeBasic(String value) {
  final m = RegExp(r'^Basic\s+([A-Za-z0-9+/=]+)$', caseSensitive: false).firstMatch(value.trim());
  if (m == null) return null;
  try {
    final text = utf8.decode(base64.decode(m.group(1)!));
    return text.contains(':') ? text : null;
  } on FormatException {
    return null;
  }
}

/// Turns a [ResolvedRequest] into a runnable snippet. With [secrets], marker
/// values become environment variable lookups.
abstract final class CodeGenerator {
  /// Resolves [spec] for code generation. Unless [includeSecrets], every
  /// secret (request-local ones too) comes out as a placeholder that the
  /// generators turn into an environment lookup.
  static ({ResolvedRequest request, SecretPlaceholders? secrets}) resolve(
    RequestBuilder builder,
    RequestSpec spec,
    VariableScopeChain chain, {
    AuthConfig? inheritedAuth,
    bool includeSecrets = false,
  }) {
    if (includeSecrets) {
      return (request: builder.resolve(spec, chain, inheritedAuth: inheritedAuth), secrets: null);
    }
    final local = VariableScope.fromVariables(ScopeKind.local, spec.variables);
    final full = VariableScopeChain([local, ...chain.scopes.where((s) => s.kind != ScopeKind.local)]);
    final masked = SecretPlaceholders.mask(full);
    return (
      request: builder.resolve(spec.copyWith(variables: const []), masked.chain, inheritedAuth: inheritedAuth),
      secrets: masked,
    );
  }

  static String generate(ResolvedRequest request, CodeLanguage language, {SecretPlaceholders? secrets}) {
    final g = switch (language) {
      CodeLanguage.curl => _Curl(request, secrets),
      CodeLanguage.fetch => _Fetch(request, secrets),
      CodeLanguage.python => _Python(request, secrets),
      CodeLanguage.go => _Go(request, secrets),
    };
    return g.build();
  }
}

abstract class _Gen {
  _Gen(this.r, this.secrets);

  final ResolvedRequest r;
  final SecretPlaceholders? secrets;

  String build();

  List<Object> parts(String s) => secrets?.split(s) ?? [s];

  /// A string expression in the target language.
  String str(String s);

  String? get bodyText => switch (r.body) {
    BytesPayload(:final bytes) => utf8.decode(bytes, allowMalformed: true),
    _ => null,
  };

  /// Headers except a decodable Basic `Authorization`, which [basic] returns.
  (List<(String, String)>, (String, String)?) splitBasic() {
    final rest = <(String, String)>[];
    (String, String)? basic;
    final multipart = r.body is MultipartPayload;
    for (final h in r.headers) {
      if (multipart && h.$1.toLowerCase() == 'content-type') continue;
      final decoded = h.$1.toLowerCase() == 'authorization' && basic == null ? _decodeBasic(h.$2) : null;
      if (decoded != null) {
        final i = decoded.indexOf(':');
        basic = (decoded.substring(0, i), decoded.substring(i + 1));
      } else {
        rest.add(h);
      }
    }
    return (rest, basic);
  }
}

class _Curl extends _Gen {
  _Curl(super.r, super.secrets);

  @override
  String str(String s) {
    final out = StringBuffer();
    for (final p in parts(s)) {
      if (p is int) {
        out.write('"\$${secrets!.envName(p)}"');
      } else if ((p as String).isNotEmpty) {
        out.write(RegExp(r'^[A-Za-z0-9_\-./:=@%+,]+$').hasMatch(p) ? p : "'${p.replaceAll("'", r"'\''")}'");
      }
    }
    return out.isEmpty ? "''" : out.toString();
  }

  @override
  String build() {
    final out = <String>['curl'];
    final hasBody = r.body is! EmptyPayload;
    if (r.method != HttpMethod.get || hasBody) {
      if (!(r.method == HttpMethod.post && hasBody)) out.add('-X ${r.method.label}');
    }
    out.add(str(r.uri.toString()));
    final (headers, basic) = splitBasic();
    if (basic != null) out.add('-u ${str('${basic.$1}:${basic.$2}')}');
    for (final (k, v) in headers) {
      out.add('-H ${str('$k: $v')}');
    }
    switch (r.body) {
      case EmptyPayload():
        break;
      case BytesPayload():
        out.add('--data-raw ${str(bodyText!)}');
      case MultipartPayload(:final fields):
        for (final f in fields) {
          if (f.filePath != null) {
            final type = f.contentType == null ? '' : ';type=${f.contentType}';
            out.add('-F ${str('${f.name}=@${f.filePath}$type')}');
          } else {
            out.add('--form-string ${str('${f.name}=${f.value}')}');
          }
        }
    }
    if (!r.settings.verifyTls) out.add('-k');
    if (r.settings.followRedirects) out.add('-L');
    return out.join(' \\\n  ');
  }
}

class _Fetch extends _Gen {
  _Fetch(super.r, super.secrets);

  @override
  String str(String s) {
    final ps = parts(s);
    if (ps.every((p) => p is String)) return jsonEncode(s);
    final out = StringBuffer('`');
    for (final p in ps) {
      if (p is int) {
        out.write('\${process.env.${secrets!.envName(p)}}');
      } else {
        out.write((p as String).replaceAll(r'\', r'\\').replaceAll('`', r'\`').replaceAll(r'${', r'\${'));
      }
    }
    return (out..write('`')).toString();
  }

  @override
  String build() {
    final b = StringBuffer();
    final (headers, basic) = splitBasic();
    if (r.body case MultipartPayload(:final fields)) {
      if (fields.any((f) => f.filePath != null)) b.writeln('import { openAsBlob } from "node:fs";\n');
      b.writeln('const form = new FormData();');
      for (final f in fields) {
        if (f.filePath != null) {
          final name = f.filePath!.split(RegExp(r'[/\\]')).last;
          b.writeln('form.append(${str(f.name)}, await openAsBlob(${str(f.filePath!)}), ${str(name)});');
        } else {
          b.writeln('form.append(${str(f.name)}, ${str(f.value ?? '')});');
        }
      }
      b.writeln();
    }
    b.writeln('const res = await fetch(${str(r.uri.toString())}, {');
    b.writeln('  method: ${jsonEncode(r.method.label)},');
    if (headers.isNotEmpty || basic != null) {
      b.writeln('  headers: {');
      for (final (k, v) in headers) {
        b.writeln('    ${jsonEncode(k)}: ${str(v)},');
      }
      if (basic != null) {
        b.writeln('    "Authorization": "Basic " + btoa(${str('${basic.$1}:${basic.$2}')}),');
      }
      b.writeln('  },');
    }
    if (r.body is MultipartPayload) b.writeln('  body: form,');
    if (bodyText case final text?) b.writeln('  body: ${str(text)},');
    if (!r.settings.followRedirects) b.writeln('  redirect: "manual",');
    b.writeln('});');
    if (!r.settings.verifyTls) {
      b.writeln('// TLS verification is off for this request; fetch has no per-request switch.');
    }
    b.write('console.log(res.status, await res.text());');
    return b.toString();
  }
}

class _Python extends _Gen {
  _Python(super.r, super.secrets);

  @override
  String str(String s) => [
    for (final p in parts(s))
      if (p is int) 'os.environ[${jsonEncode(secrets!.envName(p))}]' else jsonEncode(p),
  ].where((e) => e != '""' || parts(s).length == 1).join(' + ');

  @override
  String build() {
    final b = StringBuffer();
    final usesEnv = secrets != null && secrets!.usedIn(r).isNotEmpty;
    if (usesEnv) b.writeln('import os\n');
    b.writeln('import requests\n');
    final (headers, basic) = splitBasic();
    final args = <String>[jsonEncode(r.method.label), str(r.uri.toString())];
    if (headers.isNotEmpty) {
      b.writeln('headers = {');
      for (final (k, v) in headers) {
        b.writeln('    ${jsonEncode(k)}: ${str(v)},');
      }
      b.writeln('}');
      args.add('headers=headers');
    }
    if (basic != null) args.add('auth=(${str(basic.$1)}, ${str(basic.$2)})');
    switch (r.body) {
      case EmptyPayload():
        break;
      case BytesPayload():
        b.writeln('data = ${str(bodyText!)}');
        args.add('data=data.encode("utf-8")');
      case MultipartPayload(:final fields):
        final texts = fields.where((f) => f.filePath == null).toList();
        final files = fields.where((f) => f.filePath != null).toList();
        if (texts.isNotEmpty) {
          b.writeln('data = {');
          for (final f in texts) {
            b.writeln('    ${str(f.name)}: ${str(f.value ?? '')},');
          }
          b.writeln('}');
          args.add('data=data');
        }
        if (files.isNotEmpty) {
          b.writeln('files = {');
          for (final f in files) {
            b.writeln('    ${str(f.name)}: open(${str(f.filePath!)}, "rb"),');
          }
          b.writeln('}');
          args.add('files=files');
        }
    }
    if (!r.settings.verifyTls) args.add('verify=False');
    if (!r.settings.followRedirects) args.add('allow_redirects=False');
    args.add('timeout=${r.settings.timeout.inMilliseconds / 1000}');
    b.writeln();
    b.writeln('res = requests.request(');
    for (final a in args) {
      b.writeln('    $a,');
    }
    b.writeln(')');
    b.write('print(res.status_code, res.text)');
    return b.toString();
  }
}

class _Go extends _Gen {
  _Go(super.r, super.secrets);

  @override
  String str(String s) => [
    for (final p in parts(s))
      if (p is int) 'os.Getenv(${jsonEncode(secrets!.envName(p))})' else jsonEncode(p),
  ].where((e) => e != '""' || parts(s).length == 1).join(' + ');

  @override
  String build() {
    final (headers, basic) = splitBasic();
    final usesEnv = secrets != null && secrets!.usedIn(r).isNotEmpty;
    final multipart = r.body is MultipartPayload;
    final imports = <String>{
      'fmt',
      'io',
      'net/http',
      if (r.body is BytesPayload) 'strings',
      if (multipart) ...['bytes', 'mime/multipart'],
      if (multipart && (r.body as MultipartPayload).fields.any((f) => f.filePath != null)) ...['os', 'path/filepath'],
      if (usesEnv) 'os',
      if (!r.settings.verifyTls) 'crypto/tls',
      'time',
    }.toList()..sort();
    final b = StringBuffer('package main\n\nimport (\n');
    for (final i in imports) {
      b.writeln('\t"$i"');
    }
    b.writeln(')\n\nfunc main() {');
    var body = 'nil';
    switch (r.body) {
      case EmptyPayload():
        break;
      case BytesPayload():
        b.writeln('\tbody := strings.NewReader(${str(bodyText!)})');
        body = 'body';
      case MultipartPayload(:final fields):
        b.writeln('\tvar buf bytes.Buffer');
        b.writeln('\tw := multipart.NewWriter(&buf)');
        for (final f in fields) {
          if (f.filePath != null) {
            b.writeln('\tif f, err := os.Open(${str(f.filePath!)}); err == nil {');
            b.writeln('\t\tpart, _ := w.CreateFormFile(${str(f.name)}, filepath.Base(f.Name()))');
            b.writeln('\t\tio.Copy(part, f)');
            b.writeln('\t\tf.Close()');
            b.writeln('\t}');
          } else {
            b.writeln('\tw.WriteField(${str(f.name)}, ${str(f.value ?? '')})');
          }
        }
        b.writeln('\tw.Close()');
        body = '&buf';
    }
    b.writeln('\treq, err := http.NewRequest(${jsonEncode(r.method.label)}, ${str(r.uri.toString())}, $body)');
    b.writeln('\tif err != nil {\n\t\tpanic(err)\n\t}');
    for (final (k, v) in headers) {
      b.writeln('\treq.Header.Set(${jsonEncode(k)}, ${str(v)})');
    }
    if (multipart) b.writeln('\treq.Header.Set("Content-Type", w.FormDataContentType())');
    if (basic != null) b.writeln('\treq.SetBasicAuth(${str(basic.$1)}, ${str(basic.$2)})');
    b.writeln('\tclient := &http.Client{Timeout: ${r.settings.timeout.inMilliseconds} * time.Millisecond}');
    if (!r.settings.verifyTls) {
      b.writeln('\tclient.Transport = &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: true}}');
    }
    if (!r.settings.followRedirects) {
      b.writeln(
        '\tclient.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }',
      );
    }
    b.writeln('\tres, err := client.Do(req)');
    b.writeln('\tif err != nil {\n\t\tpanic(err)\n\t}');
    b.writeln('\tdefer res.Body.Close()');
    b.writeln('\tout, _ := io.ReadAll(res.Body)');
    b.writeln('\tfmt.Println(res.StatusCode, string(out))');
    b.write('}');
    return b.toString();
  }
}
