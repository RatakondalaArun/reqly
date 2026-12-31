import 'dart:convert';
import 'dart:io';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

/// Runs the executor against a local server; no network needed.
void main() {
  late HttpServer server;
  late IoRequestExecutor executor;
  late String base;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    executor = IoRequestExecutor(tempDir: Directory.systemTemp);
    server.listen((req) async {
      final res = req.response;
      switch (req.uri.path) {
        case '/echo':
          final body = await utf8.decodeStream(req);
          res.headers.contentType = ContentType.json;
          res.headers.add('set-cookie', 'sid=abc; Path=/; HttpOnly');
          res.write(
            jsonEncode({
              'method': req.method,
              'query': req.uri.query,
              'auth': req.headers.value('authorization'),
              'body': body,
            }),
          );
        case '/gzip':
          res.headers.set('content-encoding', 'gzip');
          res.add(gzip.encode(utf8.encode('x' * 10000)));
        case '/redirect':
          res.statusCode = 302;
          res.headers.set('location', '/echo');
        case '/loop':
          res.statusCode = 302;
          res.headers.set('location', '/loop');
        case '/slow':
          await Future<void>.delayed(const Duration(seconds: 2));
          res.write('late');
        case '/big':
          res.add(List.filled(3000, 65));
        default:
          res.statusCode = 404;
      }
      await res.close();
    });
  });

  tearDown(() async {
    executor.close();
    await server.close(force: true);
  });

  Future<ExecutionOutcome> send(RequestSpec spec, {EffectiveSettings? settings, CancelToken? cancel}) {
    final resolved = RequestBuilder(
      defaults: settings ?? const EffectiveSettings(),
    ).resolve(spec, VariableScopeChain.empty);
    return executor.execute(resolved, cancel: cancel);
  }

  test('sends method, body and auth; parses cookies', () async {
    final out = await send(
      RequestSpec(
        method: HttpMethod.post,
        url: '$base/echo?a=1',
        body: const JsonBody('{"x":1}'),
        auth: const BearerAuth(token: 't'),
      ),
    );
    final res = (out as ExecutionSuccess).response;
    expect(res.statusCode, 200);
    final json = jsonDecode(utf8.decode(await res.body.readAll())) as Map<String, Object?>;
    expect(json, {'method': 'POST', 'query': 'a=1', 'auth': 'Bearer t', 'body': '{"x":1}'});
    expect(res.cookies.single.name, 'sid');
    expect(res.cookies.single.httpOnly, isTrue);
    expect(res.contentType, startsWith('application/json'));
  });

  test('decodes gzip and reports wire size', () async {
    final res = ((await send(RequestSpec(url: '$base/gzip'))) as ExecutionSuccess).response;
    expect(res.bodyBytes, 10000);
    expect(res.wireBytes, lessThan(200));
  });

  test('follows redirects and records hops; POST becomes GET on 302', () async {
    final res =
        ((await send(RequestSpec(method: HttpMethod.post, url: '$base/redirect', body: const TextBody('b'))))
                as ExecutionSuccess)
            .response;
    expect(res.redirects.single.statusCode, 302);
    expect(res.finalUri.path, '/echo');
    final json = jsonDecode(utf8.decode(await res.body.readAll())) as Map<String, Object?>;
    expect(json['method'], 'GET');
  });

  test('stops at redirect limit', () async {
    final out = await send(RequestSpec(url: '$base/loop'), settings: const EffectiveSettings(maxRedirects: 3));
    expect((out as ExecutionFailure).error.kind, ExecutionErrorKind.tooManyRedirects);
  });

  test('times out', () async {
    final out = await send(
      RequestSpec(url: '$base/slow'),
      settings: const EffectiveSettings(timeout: Duration(milliseconds: 200)),
    );
    expect((out as ExecutionFailure).error.kind, ExecutionErrorKind.timeout);
  });

  test('can be cancelled', () async {
    final token = CancelToken();
    final future = send(RequestSpec(url: '$base/slow'), cancel: token);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    token.cancel();
    expect(((await future) as ExecutionFailure).error.kind, ExecutionErrorKind.cancelled);
  });

  test('spills large bodies to a temp file', () async {
    final res =
        ((await send(RequestSpec(url: '$base/big'), settings: const EffectiveSettings(maxInMemoryBytes: 1000)))
                as ExecutionSuccess)
            .response;
    expect(res.body, isA<FileBody>());
    expect(res.bodyBytes, 3000);
    expect((await res.body.readPrefix(5)).length, 5);
    File((res.body as FileBody).path).deleteSync();
  });

  test('rejects bodies over the hard limit', () async {
    final out = await send(
      RequestSpec(url: '$base/big'),
      settings: const EffectiveSettings(maxInMemoryBytes: 100, maxBodyBytes: 1000),
    );
    expect((out as ExecutionFailure).error.kind, ExecutionErrorKind.tooLarge);
  });

  test('connection refused is reported', () async {
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    final out = await send(RequestSpec(url: 'http://127.0.0.1:$port/'));
    expect((out as ExecutionFailure).error.kind, ExecutionErrorKind.connectionRefused);
  });

  test('missing multipart file is reported', () async {
    final out = await send(
      RequestSpec(
        method: HttpMethod.post,
        url: '$base/echo',
        body: MultipartBody([
          MultipartPart(key: 'f', kind: MultipartKind.file, filePaths: ['/nope/missing.bin']),
        ]),
      ),
    );
    expect((out as ExecutionFailure).error.kind, ExecutionErrorKind.fileNotFound);
  });
}
