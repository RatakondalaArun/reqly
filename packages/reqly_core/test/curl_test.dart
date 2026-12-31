import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  group('tokenizeShell', () {
    test('handles quotes, escapes and continuations', () {
      expect(tokenizeShell("curl -H 'a: b' \"x \\\"y\\\"\" \\\n  \$'l1\\nl2' plain\\ space"), [
        'curl',
        '-H',
        'a: b',
        'x "y"',
        'l1\nl2',
        'plain space',
      ]);
    });

    test('handles Windows caret continuation', () {
      expect(tokenizeShell('curl ^\r\n  https://x.dev'), ['curl', 'https://x.dev']);
    });
  });

  group('CurlImporter', () {
    test('parses POST with JSON body and bearer auth', () {
      final r = CurlImporter.parse(r'''
curl -X POST 'https://api.acme.dev/v1/users?page=2&limit=20' \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer {{token}}' \
  -H 'X-Trace: 1' \
  -d '{"name":"Ada","role":"admin"}'
''');
      final s = r.spec;
      expect(s.method, HttpMethod.post);
      expect(s.url, 'https://api.acme.dev/v1/users?page=2&limit=20');
      expect(s.params.map((p) => '${p.key}=${p.value}'), ['page=2', 'limit=20']);
      expect(s.headers.map((h) => h.key), ['Content-Type', 'X-Trace']);
      expect(s.auth, const BearerAuth(token: '{{token}}'));
      expect(s.body, isA<JsonBody>());
      expect((s.body as JsonBody).text, contains('"name": "Ada"'));
      expect(r.summary, 'POST · 2 headers · 2 params · JSON body · Bearer auth');
      expect(s.origin, RequestOrigin.curl);
    });

    test('defaults to GET without body and adds scheme', () {
      final s = CurlImporter.parse('curl example.com/health').spec;
      expect(s.method, HttpMethod.get);
      expect(s.url, 'http://example.com/health');
    });

    test('multipart, -u, -k and unknown flags', () {
      final r = CurlImporter.parse(
        "curl -k --frobnicate -u ada:s3cret -F 'avatar=@/tmp/a.png;type=image/png' -F name=Ada https://x.dev/up",
      );
      final s = r.spec;
      expect(s.method, HttpMethod.post);
      expect(s.auth, const BasicAuth(username: 'ada', password: 's3cret'));
      expect(s.settings.verifyTls, isFalse);
      final parts = (s.body as MultipartBody).parts;
      expect(parts[0].kind, MultipartKind.file);
      expect(parts[0].filePaths, ['/tmp/a.png']);
      expect(parts[0].contentType, 'image/png');
      expect(parts[1].value, 'Ada');
      expect(r.issues.single.message, contains('--frobnicate'));
    });

    test('-G moves data into the query', () {
      final s = CurlImporter.parse('curl -G https://x.dev/s -d q=hello -d n=1').spec;
      expect(s.method, HttpMethod.get);
      expect(s.url, 'https://x.dev/s?q=hello&n=1');
      expect(s.body, const NoBody());
    });

    test('form data and Basic header decode', () {
      final s = CurlImporter.parse(
        "curl https://x.dev -H 'Authorization: Basic YWRhOnB3' --data 'a=1&b=two%20words'",
      ).spec;
      expect(s.auth, const BasicAuth(username: 'ada', password: 'pw'));
      final fields = (s.body as FormUrlEncodedBody).fields;
      expect(fields.map((f) => f.value), ['1', 'two words']);
    });

    test('--json sets JSON headers', () {
      final s = CurlImporter.parse("curl --json '{\"a\":1}' https://x.dev").spec;
      expect(s.headers.map((h) => '${h.key}: ${h.value}'), [
        'Content-Type: application/json',
        'Accept: application/json',
      ]);
    });

    test('rejects text that is not curl', () {
      expect(() => CurlImporter.parse('wget x'), throwsFormatException);
      expect(() => CurlImporter.parse('curl -H a:b'), throwsFormatException);
      expect(CurlImporter.looksLikeCurl('  curl https://x'), isTrue);
      expect(CurlImporter.looksLikeCurl('curly'), isFalse);
    });
  });

  group('CurlExporter', () {
    test('round-trips through the importer', () {
      final spec = CurlImporter.parse("curl -X PUT 'https://x.dev/a?b=1' -H 'X-A: it'\\''s' -d '{\"k\":true}'").spec;
      final resolved = const RequestBuilder().resolve(spec, VariableScopeChain.empty);
      final text = CurlExporter.export(resolved);
      final back = CurlImporter.parse(text).spec;
      expect(back.method, HttpMethod.put);
      expect(back.headers.firstWhere((h) => h.key == 'X-A').value, "it's");
      expect((back.body as JsonBody).text, contains('"k": true'));
    });
  });
}
