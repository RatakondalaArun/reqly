import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  group('JsonPathLite', () {
    final doc = jsonDecode('{"data":{"token":"t1","items":[{"id":1},{"id":2}],"a.b":5,"n":null}}');
    test('reads keys, indexes and quoted keys', () {
      expect(JsonPathLite.read(doc, r'$.data.token'), 't1');
      expect(JsonPathLite.read(doc, 'data.token'), 't1');
      expect(JsonPathLite.read(doc, r'$.data.items[1].id'), 2);
      expect(JsonPathLite.read(doc, r"$.data['a.b']"), 5);
      expect(JsonPathLite.read(doc, r'$["data"]["n"]'), isNull);
      expect(JsonPathLite.read(doc, r'$'), doc);
    });
    test('missing steps and bad syntax', () {
      expect(JsonPathLite.read(doc, r'$.data.nope'), same(JsonPathLite.missing));
      expect(JsonPathLite.read(doc, r'$.data.items[5]'), same(JsonPathLite.missing));
      expect(JsonPathLite.read(doc, r'$.data.token.x'), same(JsonPathLite.missing));
      expect(() => JsonPathLite.parse(r'$.data[*]'), throwsFormatException);
      expect(() => JsonPathLite.parse(r'$..token'), throwsFormatException);
      expect(() => JsonPathLite.parse(r'$.data[?(@.id)]'), throwsFormatException);
      expect(() => JsonPathLite.parse(r'$.data[0'), throwsFormatException);
    });
  });

  group('Extractors', () {
    List<ExtractResult> run(List<Extractor> rules, {String? body = '{"data":{"token":"abc","n":3,"o":{"x":1}}}'}) =>
        Extractors.apply(rules, status: 201, headers: const [('x-request-id', 'r-9')], body: body);

    test('each source', () {
      final r = run([
        Extractor(expression: r'$.data.token', variable: 'token'),
        Extractor(expression: r'$.data.n', variable: 'n'),
        Extractor(expression: r'$.data.o', variable: 'o'),
        Extractor(source: ExtractSource.header, expression: 'X-Request-Id', variable: 'rid'),
        Extractor(source: ExtractSource.status, variable: 'code'),
        Extractor(source: ExtractSource.regex, expression: r'"token":"(\w+)"', variable: 're'),
        Extractor(source: ExtractSource.regex, expression: r'abc', variable: 'whole'),
      ]);
      expect(r.map((e) => e.value), ['abc', '3', '{"x":1}', 'r-9', '201', 'abc', 'abc']);
    });

    test('misses say why; inactive rules are skipped', () {
      final r = run([
        Extractor(expression: r'$.nope', variable: 'a'),
        Extractor(source: ExtractSource.header, expression: 'X-Missing', variable: 'b'),
        Extractor(source: ExtractSource.regex, expression: '(', variable: 'c'),
        Extractor(expression: r'$.x', variable: 'off', enabled: false),
        Extractor(expression: r'$.x'),
      ]);
      expect(r.map((e) => (e.found, e.problem)), [
        (false, r'nothing at $.nope'),
        (false, 'no X-Missing header'),
        (false, 'invalid regular expression'),
      ]);
      expect(
        run([Extractor(expression: r'$.a', variable: 'a')], body: '<html>').single.problem,
        'the body is not JSON',
      );
    });

    test('round trip through RequestSpec JSON', () {
      final spec = RequestSpec(
        extractors: [Extractor(expression: r'$.t', variable: 't', secret: true, target: ExtractTarget.globals)],
      );
      final back = RequestSpec.fromJson(jsonDecode(jsonEncode(spec.toJson())) as Map<String, Object?>);
      expect(back.extractors, spec.extractors);
      expect(RequestSpec().toJson().containsKey('extractors'), isFalse);
    });
  });

  group('CodeGenerator', () {
    final chain = VariableScopeChain([
      const VariableScope(
        ScopeKind.environment,
        {'base': 'https://api.acme.dev', 'token': 'tok-SECRET', 'pw': "p'w"},
        secretNames: {'token', 'pw'},
      ),
    ]);
    const builder = RequestBuilder();
    ResolvedRequest build(RequestSpec spec, {bool mask = true}) =>
        builder.resolve(spec, mask ? SecretPlaceholders.mask(chain).chain : chain);

    final bearer = RequestSpec(
      method: HttpMethod.post,
      url: '{{base}}/users?q=a b',
      headers: [KeyValue(key: 'Accept', value: 'application/json')],
      body: const JsonBody('{"name": "Ada"}'),
      auth: const BearerAuth(token: '{{token}}'),
    );

    test('secrets become environment lookups in every language', () {
      final masked = SecretPlaceholders.mask(chain);
      final req = builder.resolve(bearer, masked.chain);
      expect(masked.usedIn(req), ['TOKEN']);
      final out = {for (final l in CodeLanguage.values) l: CodeGenerator.generate(req, l, secrets: masked)};
      for (final code in out.values) {
        expect(code, isNot(contains('tok-SECRET')));
        expect(code, isNot(contains('RQSECRET')));
      }
      expect(out[CodeLanguage.curl], contains(''''Authorization: Bearer '"\$TOKEN"'''));
      expect(out[CodeLanguage.curl], contains("--data-raw '{\"name\": \"Ada\"}'"));
      expect(out[CodeLanguage.fetch], contains(r'"Authorization": `Bearer ${process.env.TOKEN}`'));
      expect(out[CodeLanguage.python], contains('"Authorization": "Bearer " + os.environ["TOKEN"]'));
      expect(out[CodeLanguage.python], startsWith('import os'));
      expect(out[CodeLanguage.go], contains(r'req.Header.Set("Authorization", "Bearer " + os.Getenv("TOKEN"))'));
      expect(out[CodeLanguage.go], contains('"os"'));
      expect(out[CodeLanguage.fetch], contains('https://api.acme.dev/users?q=a+b'));
    });

    test('request-local secrets are masked too', () {
      final spec = RequestSpec(
        url: 'https://x.dev/?k={{local}}',
        variables: [Variable(key: 'local', value: 'loc-SECRET', secret: true)],
      );
      final r = CodeGenerator.resolve(builder, spec, chain);
      final code = CodeGenerator.generate(r.request, CodeLanguage.go, secrets: r.secrets);
      expect(code, isNot(contains('loc-SECRET')));
      expect(code, contains('os.Getenv("LOCAL")'));
      final open = CodeGenerator.resolve(builder, spec, chain, includeSecrets: true);
      expect(CodeGenerator.generate(open.request, CodeLanguage.curl), contains('loc-SECRET'));
    });

    test('with secrets included the value is written', () {
      final code = CodeGenerator.generate(build(bearer, mask: false), CodeLanguage.python);
      expect(code, contains('Bearer tok-SECRET'));
      expect(code, isNot(contains('import os')));
    });

    test('basic auth uses each language\'s own helper, secret password from env', () {
      final spec = RequestSpec(
        url: '{{base}}/me',
        auth: const BasicAuth(username: 'ada', password: '{{pw}}'),
      );
      final masked = SecretPlaceholders.mask(chain);
      final req = builder.resolve(spec, masked.chain);
      String gen(CodeLanguage l) => CodeGenerator.generate(req, l, secrets: masked);
      expect(gen(CodeLanguage.curl), contains(r'-u ada:"$PW"'));
      expect(gen(CodeLanguage.fetch), contains(r'"Basic " + btoa(`ada:${process.env.PW}`)'));
      expect(gen(CodeLanguage.python), contains('auth=("ada", os.environ["PW"])'));
      expect(gen(CodeLanguage.go), contains('req.SetBasicAuth("ada", os.Getenv("PW"))'));
      // Unmasked: the quote in the password is escaped for the shell.
      expect(CodeGenerator.generate(build(spec, mask: false), CodeLanguage.curl), contains(r"-u 'ada:p'\''w'"));
    });

    test('multipart, TLS off, no redirects', () {
      final spec = RequestSpec(
        method: HttpMethod.post,
        url: 'https://x.dev/up',
        body: MultipartBody([
          MultipartPart(key: 'title', value: 'Report'),
          MultipartPart(key: 'file', kind: MultipartKind.file, filePaths: ['/tmp/a.pdf']),
        ]),
        settings: const RequestSettings(verifyTls: false, followRedirects: false),
      );
      final req = build(spec);
      expect(CodeGenerator.generate(req, CodeLanguage.curl), allOf(contains('-F file=@/tmp/a.pdf'), contains('-k')));
      expect(
        CodeGenerator.generate(req, CodeLanguage.python),
        allOf(
          contains('"file": open("/tmp/a.pdf", "rb")'),
          contains('verify=False'),
          contains('allow_redirects=False'),
        ),
      );
      expect(CodeGenerator.generate(req, CodeLanguage.fetch), contains('await openAsBlob("/tmp/a.pdf"), "a.pdf"'));
      final go = CodeGenerator.generate(req, CodeLanguage.go);
      expect(
        go,
        allOf(
          contains('InsecureSkipVerify: true'),
          contains('w.FormDataContentType()'),
          contains('ErrUseLastResponse'),
        ),
      );
    });
  });

  group('LineDiff', () {
    test('insert, delete, change', () {
      final d = LineDiff.diff('a\nb\nc\nd', 'a\nc\nx\nd\ne');
      expect(d.map((l) => '$l'), [' a', '-b', ' c', '+x', ' d', '+e']);
      expect(LineDiff.stats(d), (2, 1));
      expect(d[3].newNo, 3);
      expect(d[1].oldNo, 2);
    });
    test('empty sides and identical', () {
      expect(LineDiff.diff('', 'a\nb').map((l) => '$l'), ['+a', '+b']);
      expect(LineDiff.diff('a', '').map((l) => '$l'), ['-a']);
      expect(LineDiff.stats(LineDiff.diff('a\nb', 'a\nb')), (0, 0));
    });
    test('hunks fold long unchanged runs', () {
      final old = [for (var i = 0; i < 20; i++) 'l$i'].join('\n');
      final neu = old.replaceFirst('l10', 'X');
      final h = LineDiff.hunks(LineDiff.diff(old, neu));
      expect(h.first, isA<DiffFold>());
      expect((h.first as DiffFold).count, 7);
      expect(h.whereType<DiffLine>().where((l) => l.kind != DiffKind.same).length, 2);
      expect((h.last as DiffFold).count, 6);
    });
    test('limits', () {
      final big = List.filled(LineDiff.maxLines + 1, 'x').join('\n');
      expect(() => LineDiff.diff(big, 'x'), throwsA(isA<DiffTooLarge>()));
      final a = [for (var i = 0; i < 300; i++) 'a$i'].join('\n');
      final b = [for (var i = 0; i < 300; i++) 'b$i'].join('\n');
      expect(() => LineDiff.diff(a, b, maxEdits: 100), throwsA(isA<DiffTooLarge>()));
    });
    test('canonical JSON and headers', () {
      expect(
        canonicalJson('{"b":1,"a":{"d":2,"c":3}}', sortKeys: true),
        '{\n  "a": {\n    "c": 3,\n    "d": 2\n  },\n  "b": 1\n}',
      );
      expect(canonicalJson('not json'), isNull);
      final changes = diffHeaders([('Content-Type', 'a'), ('x-old', '1')], [('content-type', 'b'), ('x-new', '2')]);
      expect(changes.map((c) => (c.name, c.before, c.after)), [
        ('content-type', 'a', 'b'),
        ('x-new', null, '2'),
        ('x-old', '1', null),
      ]);
    });
  });

  group('Proxy', () {
    test('bypass list matching', () {
      expect(bypasses('localhost, .acme.dev', 'api.acme.dev'), isTrue);
      expect(bypasses('*.acme.dev', 'acme.dev'), isTrue);
      expect(bypasses('acme.dev', 'api.acme.dev'), isFalse);
      expect(bypasses('*', 'x'), isTrue);
      expect(
        const SystemProxy({'https_proxy': 'http://p:3128', 'NO_PROXY': 'internal'}).route(Uri.parse('https://a.dev')),
        'PROXY p:3128',
      );
      expect(
        const SystemProxy({'HTTPS_PROXY': 'p:3128', 'NO_PROXY': 'a.dev'}).route(Uri.parse('https://a.dev')),
        'DIRECT',
      );
      expect(const SystemProxy({}).route(Uri.parse('http://a.dev')), 'DIRECT');
    });

    late HttpServer proxy;
    late HttpServer target;
    final seen = <String>[];
    setUp(() async {
      seen.clear();
      proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      proxy.listen((req) {
        seen.add('${req.uri}');
        if (req.headers.value('proxy-authorization') == null && req.uri.path == '/auth') {
          req.response
            ..statusCode = 407
            ..headers.set('proxy-authenticate', 'Basic realm="corp"');
          unawaited(req.response.close());
          return;
        }
        req.response.write('via proxy ${req.headers.value('proxy-authorization') ?? ''}');
        unawaited(req.response.close());
      });
      target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      target.listen((req) {
        req.response.write('direct');
        unawaited(req.response.close());
      });
    });
    tearDown(() async {
      await proxy.close(force: true);
      await target.close(force: true);
    });

    Future<(String, String?)> send(String url, ProxyConfig config) async {
      final ex = IoRequestExecutor();
      addTearDown(ex.close);
      final r = await ex.execute(
        ResolvedRequest(
          method: HttpMethod.get,
          uri: Uri.parse(url),
          headers: const [],
          body: const EmptyPayload(),
          settings: EffectiveSettings(proxy: config),
        ),
      );
      final ok = r as ExecutionSuccess;
      return (utf8.decode(await ok.response.body.readAll()), ok.response.proxy);
    }

    test('manual proxy carries requests; bypass goes direct; credentials on 407', () async {
      final manual = ManualProxy(host: '127.0.0.1', port: proxy.port, bypass: const ['localhost']);
      final (body, via) = await send('http://api.example.test/x', manual);
      expect(body, startsWith('via proxy'));
      expect(via, '127.0.0.1:${proxy.port}');
      expect(seen.single, 'http://api.example.test/x');

      final (direct, none) = await send('http://localhost:${target.port}/y', manual);
      expect(direct, 'direct');
      expect(none, isNull);

      final authed = ManualProxy(host: '127.0.0.1', port: proxy.port, username: 'arun', password: 'pw');
      final (b, _) = await send('http://api.example.test/auth', authed);
      expect(b, 'via proxy Basic ${base64.encode(utf8.encode('arun:pw'))}');
    });

    test('system proxy from environment variables honours NO_PROXY', () async {
      final sys = SystemProxy({'HTTP_PROXY': 'http://127.0.0.1:${proxy.port}', 'NO_PROXY': '127.0.0.1'});
      expect((await send('http://api.example.test/z', sys)).$1, startsWith('via proxy'));
      expect((await send('http://127.0.0.1:${target.port}/z', sys)).$1, 'direct');
    });
  });
}
