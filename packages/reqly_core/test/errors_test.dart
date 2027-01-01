import 'dart:async';
import 'dart:io';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  final uri = Uri.parse('https://user:hunter2@api.example.test:8443/v1');

  void noSecrets(ExecutionError e) {
    expect(e.message, isNot(contains('hunter2')));
    expect(e.detail ?? '', isNot(contains('hunter2')));
  }

  group('every transport failure maps to a kind with a sentence a person can act on', () {
    final cases = <String, (Object, ExecutionErrorKind, String)>{
      'dns': (
        const SocketException('Failed host lookup: api.example.test'),
        ExecutionErrorKind.dnsFailure,
        'Could not resolve host api.example.test.',
      ),
      'refused': (
        const SocketException('Connection refused', osError: OSError('Connection refused', 61)),
        ExecutionErrorKind.connectionRefused,
        'Nothing is listening at api.example.test:8443.',
      ),
      'other socket': (
        const SocketException('Network is unreachable', osError: OSError('Network is unreachable', 51)),
        ExecutionErrorKind.connectionFailed,
        'Could not connect to api.example.test.',
      ),
      'tls': (
        const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        ExecutionErrorKind.tlsError,
        'The TLS handshake with api.example.test failed.',
      ),
      'timeout': (TimeoutException('slow'), ExecutionErrorKind.timeout, 'The request timed out.'),
      'file': (
        const FileSystemException('Cannot open file', '/tmp/missing.bin'),
        ExecutionErrorKind.fileNotFound,
        'Could not read /tmp/missing.bin for the request body.',
      ),
    };
    cases.forEach((name, c) {
      test(name, () {
        final e = IoRequestExecutor.mapError(c.$1, uri);
        expect(e.kind, c.$2);
        expect(e.message, startsWith(c.$3));
        expect(e.title, isNotEmpty);
        noSecrets(e);
      });
    });

    test('a format error is a sentence, not the raw exception', () {
      final e = IoRequestExecutor.mapError(
        const FormatException('%7B%7Bbase%7D%7D is not a valid link-local address'),
        uri,
      );
      expect(e.kind, ExecutionErrorKind.invalidUrl);
      expect(e.message, 'The request could not be sent: the URL or a header value is not valid.');
      expect(e.detail, contains('link-local'));
    });

    test('through a proxy, a failed connection is the proxy\'s and names it', () {
      final e = IoRequestExecutor.mapError(
        const SocketException('Connection refused', osError: OSError('Connection refused', 61)),
        uri,
        proxy: 'proxy.corp:3128',
      );
      expect(e.kind, ExecutionErrorKind.proxy);
      expect(e.title, 'Proxy error');
      expect(e.message, 'Could not connect to the proxy proxy.corp:3128 on the way to api.example.test.');
      noSecrets(e);
    });
  });

  group('proxy failures end to end', () {
    Future<ExecutionOutcome> send(ProxyConfig proxy) async {
      final ex = IoRequestExecutor();
      addTearDown(ex.close);
      return ex.execute(
        ResolvedRequest(
          method: HttpMethod.get,
          uri: Uri.parse('http://api.example.test/x'),
          headers: const [],
          body: const EmptyPayload(),
          settings: EffectiveSettings(proxy: proxy, timeout: const Duration(seconds: 5)),
        ),
      );
    }

    test('an unreachable proxy is reported as the proxy, not the API', () async {
      final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close();
      final r = await send(ManualProxy(host: '127.0.0.1', port: port, username: 'arun', password: 'hunter2'));
      final error = (r as ExecutionFailure).error;
      expect(error.kind, ExecutionErrorKind.proxy);
      expect(error.message, contains('127.0.0.1:$port'));
      noSecrets(error);
    });

    test('a proxy that keeps answering 407 says the credentials were refused', () async {
      final proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => proxy.close(force: true));
      proxy.listen((req) {
        req.response
          ..statusCode = 407
          ..headers.set('proxy-authenticate', 'Basic realm="corp"');
        unawaited(req.response.close());
      });
      final r = await send(ManualProxy(host: '127.0.0.1', port: proxy.port, username: 'arun', password: 'hunter2'));
      final error = (r as ExecutionFailure).error;
      expect(error.kind, ExecutionErrorKind.proxy);
      expect(error.message, 'The proxy 127.0.0.1:${proxy.port} refused the user name or password.');
      noSecrets(error);
    });
  });
}
