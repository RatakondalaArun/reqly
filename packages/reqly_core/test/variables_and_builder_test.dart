import 'dart:convert';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  VariableScope scope(ScopeKind kind, Map<String, String> values) => VariableScope(kind, values);

  group('VariableScopeChain', () {
    test('precedence: local > environment > collection > global', () {
      final chain = VariableScopeChain([
        scope(ScopeKind.global, {'a': 'g', 'b': 'g', 'c': 'g', 'd': 'g'}),
        scope(ScopeKind.collection, {'a': 'c', 'b': 'c', 'c': 'c'}),
        scope(ScopeKind.environment, {'a': 'e', 'b': 'e'}),
        scope(ScopeKind.local, {'a': 'l'}),
      ]);
      expect(chain.resolve('{{a}}{{b}}{{c}}{{d}}').text, 'lecg');
    });

    test('reports unresolved names and leaves them as written', () {
      final r = VariableScopeChain.empty.resolve('x/{{ missing }}/{{missing}}');
      expect(r.text, 'x/{{ missing }}/{{missing}}');
      expect(r.unresolved, ['missing']);
    });

    test('does not resolve recursively', () {
      final chain = VariableScopeChain([
        scope(ScopeKind.global, {'a': '{{b}}', 'b': 'no'}),
      ]);
      expect(chain.resolve('{{a}}').text, '{{b}}');
    });

    test('dynamic values', () {
      final r = VariableScopeChain.empty.resolve(r'{{$uuid}}');
      expect(r.text, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(r.unresolved, isEmpty);
    });

    test('fromVariables skips disabled and uses secret values', () {
      final s = VariableScope.fromVariables(
        ScopeKind.environment,
        [Variable(id: '1', key: 'off', value: 'x', enabled: false), Variable(id: '2', key: 'token', secret: true)],
        secretValues: {'2': 'shh'},
      );
      expect(s.values, {'token': 'shh'});
    });
  });

  group('Variable', () {
    test('toJson leaves out secret values by default', () {
      final v = Variable(key: 'k', value: 'secret', secret: true);
      expect(v.toJson().containsKey('value'), isFalse);
      expect(v.toJson(includeSecrets: true)['value'], 'secret');
    });
  });

  group('UrlQuery', () {
    test('params follow URL edits and keep disabled rows', () {
      final disabled = KeyValue(key: 'x', value: '1', enabled: false);
      final rows = UrlQuery.paramsForUrl('https://a.dev/p?q={{term}}&n=', [disabled]);
      expect(rows.map((r) => '${r.key}=${r.value}:${r.enabled}'), ['q={{term}}:true', 'n=:true', 'x=1:false']);
    });

    test('URL follows param edits', () {
      final url = UrlQuery.urlForParams('https://a.dev/p?old=1#frag', [
        KeyValue(key: 'a', value: '1'),
        KeyValue(key: 'b', value: '2', enabled: false),
        KeyValue(key: 'flag'),
      ]);
      expect(url, 'https://a.dev/p?a=1&flag');
    });
  });

  group('RequestBuilder', () {
    final chain = VariableScopeChain([
      scope(ScopeKind.environment, {'base': 'https://api.dev', 'token': 't0k', 'term': 'a b'}),
    ]);

    test('resolves URL, params, auth and body', () {
      final spec = RequestSpec(
        method: HttpMethod.post,
        url: '{{base}}/search?q={{term}}&done=%2F',
        params: UrlQuery.parse('q={{term}}&done=%2F'),
        auth: const BearerAuth(token: '{{token}}'),
        body: const JsonBody('{"t":"{{token}}"}'),
      );
      final r = const RequestBuilder().resolve(spec, chain);
      expect(r.uri.toString(), 'https://api.dev/search?q=a+b&done=%2F');
      expect(r.header('authorization'), 'Bearer t0k');
      expect(r.header('content-type'), 'application/json');
      expect(utf8.decode((r.body as BytesPayload).bytes), '{"t":"t0k"}');
      expect(r.warnings, isEmpty);
    });

    test('user header wins over auth and default content type', () {
      final spec = RequestSpec(
        method: HttpMethod.post,
        url: 'https://x.dev',
        headers: [
          KeyValue(key: 'Authorization', value: 'Custom'),
          KeyValue(key: 'content-type', value: 'text/x'),
        ],
        auth: const BasicAuth(username: 'a', password: 'b'),
        body: const JsonBody('{}'),
      );
      final r = const RequestBuilder().resolve(spec, VariableScopeChain.empty);
      expect(r.headers.where((h) => h.$1.toLowerCase() == 'authorization').single.$2, 'Custom');
      expect(r.headers.where((h) => h.$1.toLowerCase() == 'content-type').single.$2, 'text/x');
      expect(r.warnings.single, contains('Basic auth was not applied'));
    });

    test('inherit uses collection auth; API key in query', () {
      final spec = RequestSpec(url: 'https://x.dev/a');
      final r = const RequestBuilder().resolve(
        spec,
        VariableScopeChain.empty,
        inheritedAuth: const ApiKeyAuth(name: 'key', value: 'v 1', placement: ApiKeyPlacement.query),
      );
      expect(r.uri.toString(), 'https://x.dev/a?key=v+1');
    });

    test('warns on unresolved variables', () {
      final r = const RequestBuilder().resolve(RequestSpec(url: 'https://x.dev/{{id}}'), VariableScopeChain.empty);
      expect(r.warnings.first, contains('{{id}}'));
    });

    test('rejects empty, non-http and host-less URLs', () {
      for (final url in ['', 'ftp://x.dev', 'http://']) {
        expect(
          () => const RequestBuilder().resolve(RequestSpec(url: url), VariableScopeChain.empty),
          throwsA(isA<RequestBuildException>()),
          reason: url,
        );
      }
    });

    ExecutionError buildError(String url, [VariableScopeChain? c]) {
      try {
        const RequestBuilder().resolve(RequestSpec(url: url), c ?? VariableScopeChain.empty);
      } on RequestBuildException catch (e) {
        return e.error;
      }
      fail('$url was accepted');
    }

    test('an undefined variable in the host names it and is not sent', () {
      final e = buildError('{{host}}/x?token=s3cret');
      expect(e.kind, ExecutionErrorKind.undefinedVariable);
      expect(e.title, 'Undefined variable');
      expect(e.message, 'The URL uses {{host}}, which is not defined in the active environment or any other scope.');
      expect(e.message, isNot(contains('s3cret')));
      final two = buildError('https://{{sub}}.{{domain}}:{{sub}}/x');
      expect(two.message, startsWith('The URL uses {{sub}} and {{domain}}, which are not defined'));
      // A defined one resolves; one in the path is still only a warning.
      final ok = const RequestBuilder().resolve(RequestSpec(url: '{{base}}/{{id}}'), chain);
      expect(ok.uri.host, 'api.dev');
      expect(ok.warnings.first, contains('{{id}}'));
    });

    test('a host with characters no host can have gets a plain message, without the URL', () {
      final e = buildError('https://api dev.com/x?token=s3cret');
      expect(e.kind, ExecutionErrorKind.invalidUrl);
      expect(e.message, startsWith('The host name "api dev.com" is not valid'));
      expect(e.message, isNot(contains('s3cret')));
      // Non-ASCII names are left to the resolver.
      expect(const RequestBuilder().resolve(RequestSpec(url: 'https://münchen.de'), chain).uri.host, isNotEmpty);
      expect(buildError('http://').message, 'The URL has no host name.');
    });

    test('form body encodes fields', () {
      final r = const RequestBuilder().resolve(
        RequestSpec(
          method: HttpMethod.post,
          url: 'https://x.dev',
          body: FormUrlEncodedBody([KeyValue(key: 'a b', value: 'c&d'), KeyValue(key: 'off', enabled: false)]),
        ),
        VariableScopeChain.empty,
      );
      expect(utf8.decode((r.body as BytesPayload).bytes), 'a+b=c%26d');
    });
  });

  group('RequestSpec', () {
    test('JSON round trip', () {
      final spec = RequestSpec(
        name: 'Create',
        method: HttpMethod.patch,
        url: 'https://x.dev',
        headers: [KeyValue(key: 'A', value: '1')],
        body: MultipartBody([
          MultipartPart(key: 'f', kind: MultipartKind.file, filePaths: ['/a']),
        ]),
        auth: const ApiKeyAuth(name: 'k', value: 'v'),
        settings: const RequestSettings(timeoutMs: 1000, verifyTls: false),
      );
      final back = RequestSpec.fromJson(jsonDecode(jsonEncode(spec.toJson())) as Map<String, Object?>);
      expect(back.sameContentAs(spec), isTrue);
      expect(back.id, spec.id);
      expect(back.createdAt, spec.createdAt.copyWith(microsecond: 0));
    });

    test('displayName falls back to path then host', () {
      expect(RequestSpec(url: 'https://x.dev/v1/users?a=1').displayName, 'users');
      expect(RequestSpec(url: 'https://x.dev').displayName, 'x.dev');
      expect(RequestSpec().displayName, 'New request');
    });
  });

  test('newId is a time-ordered UUID v7', () {
    final a = newId(now: DateTime.utc(2026));
    final b = newId(now: DateTime.utc(2027));
    expect(a[14], '7');
    expect(a.compareTo(b), lessThan(0));
  });
}
