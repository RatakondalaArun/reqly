import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../model/execution.dart';
import '../model/http_method.dart';
import '../model/proxy_settings.dart';
import '../model/response.dart';
import 'cookie_parser.dart';
import 'request_executor.dart';
import 'resolved_request.dart';

/// [RequestExecutor] built on `dart:io` [HttpClient].
///
/// Follows redirects itself (so each hop is recorded), decodes gzip and
/// deflate itself (so wire and decoded sizes are both known), and keeps large
/// bodies in a temp file instead of memory.
class IoRequestExecutor implements RequestExecutor {
  IoRequestExecutor({this.userAgent = 'reqly/0.1', Directory? tempDir}) : _tempDir = tempDir;

  final String userAgent;
  final Directory? _tempDir;
  final Map<String, HttpClient> _clients = {};

  HttpClient _client(bool verifyTls, ProxyConfig proxy, Duration connectTimeout) {
    final client = _clients.putIfAbsent('$verifyTls|${proxy.key}', () {
      final c = HttpClient()
        ..autoUncompress = false
        ..idleTimeout = const Duration(seconds: 15);
      c.userAgent = null;
      if (!verifyTls) c.badCertificateCallback = (cert, host, port) => true;
      if (proxy is! NoProxy) c.findProxy = proxy.route;
      if (proxy case ManualProxy(:final username?, :final password)) {
        final creds = HttpClientBasicCredentials(username, password ?? '');
        c.authenticateProxy = (host, port, scheme, realm) async {
          c.addProxyCredentials(host, port, realm ?? '', creds);
          return true;
        };
      }
      return c;
    });
    client.connectionTimeout = connectTimeout;
    return client;
  }

  @override
  void close() {
    for (final c in _clients.values) {
      c.close(force: true);
    }
    _clients.clear();
  }

  @override
  Future<ExecutionOutcome> execute(ResolvedRequest request, {CancelToken? cancel}) async {
    final startedAt = DateTime.now();
    final clock = Stopwatch()..start();
    final result = Completer<ExecutionOutcome>();
    HttpClientRequest? current;
    StreamSubscription<List<int>>? bodySub;

    void fail(ExecutionError error) {
      if (result.isCompleted) return;
      result.complete(ExecutionFailure(error, startedAt: startedAt, elapsed: clock.elapsed));
    }

    void stopTransport() {
      current?.abort();
      unawaited(bodySub?.cancel());
    }

    void onCancel() {
      fail(const ExecutionError(ExecutionErrorKind.cancelled, 'The request was cancelled.'));
      stopTransport();
    }

    cancel?.onCancel(onCancel);
    final timer = Timer(request.settings.timeout, () {
      fail(
        ExecutionError(
          ExecutionErrorKind.timeout,
          'No complete response within ${_formatDuration(request.settings.timeout)}.',
        ),
      );
      stopTransport();
    });

    unawaited(() async {
      try {
        final response = await _send(
          request,
          clock,
          onRequest: (r) => current = r,
          onBody: (s) => bodySub = s,
          isDone: () => result.isCompleted,
        );
        if (!result.isCompleted) {
          result.complete(ExecutionSuccess(response, startedAt: startedAt, elapsed: clock.elapsed));
        }
      } catch (e) {
        if (!result.isCompleted) fail(mapError(e, request.uri));
      }
    }());

    try {
      return await result.future;
    } finally {
      timer.cancel();
      cancel?.removeListener(onCancel);
    }
  }

  Future<ResponseData> _send(
    ResolvedRequest request,
    Stopwatch clock, {
    required void Function(HttpClientRequest) onRequest,
    required void Function(StreamSubscription<List<int>>) onBody,
    required bool Function() isDone,
  }) async {
    final settings = request.settings;
    final client = _client(settings.verifyTls, settings.proxy, settings.timeout);
    var method = request.method;
    var uri = request.uri;
    var body = request.body;
    var headers = List.of(request.headers);
    final hops = <RedirectHop>[];

    while (true) {
      final req = await client.openUrl(method.label, uri);
      onRequest(req);
      req.followRedirects = false;
      req.persistentConnection = true;
      bool has(String name) => headers.any((h) => h.$1.toLowerCase() == name);
      for (final (k, v) in headers) {
        req.headers.add(k, v, preserveHeaderCase: true);
      }
      if (!has('accept')) req.headers.set('Accept', '*/*', preserveHeaderCase: true);
      if (!has('accept-encoding')) {
        req.headers.set('Accept-Encoding', 'gzip, deflate', preserveHeaderCase: true);
      }
      if (!has('user-agent')) req.headers.set('User-Agent', userAgent, preserveHeaderCase: true);

      await _writeBody(req, body);
      final res = await req.close();
      final ttfb = clock.elapsed;

      final location = res.headers.value(HttpHeaders.locationHeader);
      if (settings.followRedirects && _redirectCodes.contains(res.statusCode) && location != null) {
        await res.drain<void>();
        if (hops.length >= settings.maxRedirects) {
          throw _RedirectLimit(settings.maxRedirects);
        }
        final next = uri.resolve(location);
        final code = res.statusCode;
        final switchToGet =
            (code == 303 && method != HttpMethod.head) || ((code == 301 || code == 302) && method == HttpMethod.post);
        if (switchToGet) {
          method = HttpMethod.get;
          body = const EmptyPayload();
          headers = headers
              .where((h) => !const {'content-type', 'content-length'}.contains(h.$1.toLowerCase()))
              .toList();
        }
        if (next.host != uri.host || next.port != uri.port || next.scheme != uri.scheme) {
          // Never forward credentials to another origin.
          headers = headers.where((h) => !const {'authorization', 'cookie'}.contains(h.$1.toLowerCase())).toList();
        }
        hops.add(RedirectHop(statusCode: code, location: next, method: method));
        uri = next;
        continue;
      }

      final responseHeaders = <(String, String)>[];
      res.headers.forEach((name, values) {
        for (final v in values) {
          responseHeaders.add((name.toLowerCase(), v));
        }
      });
      final setCookies = res.headers[HttpHeaders.setCookieHeader] ?? const [];

      final (bodyRef, wireBytes) = await _readBody(
        res,
        res.headers.value(HttpHeaders.contentEncodingHeader),
        settings.maxInMemoryBytes,
        settings.maxBodyBytes,
        onBody,
        isDone,
      );

      return ResponseData(
        statusCode: res.statusCode,
        reason: res.reasonPhrase,
        headers: responseHeaders,
        cookies: parseSetCookies(setCookies),
        body: bodyRef,
        wireBytes: wireBytes,
        timing: Timing(timeToFirstByte: ttfb, total: clock.elapsed),
        redirects: hops,
        finalUri: uri,
        method: method,
        proxy: request.settings.proxy.via(uri),
      );
    }
  }

  Future<void> _writeBody(HttpClientRequest req, BodyPayload body) async {
    switch (body) {
      case EmptyPayload():
        req.contentLength = 0;
      case BytesPayload(:final bytes):
        req.contentLength = bytes.length;
        req.add(bytes);
      case MultipartPayload(:final boundary, :final fields):
        for (final f in fields) {
          final path = f.filePath;
          if (path != null && !File(path).existsSync()) {
            throw FileSystemException('File not found', path);
          }
        }
        req.headers.chunkedTransferEncoding = true;
        for (final f in fields) {
          final path = f.filePath;
          final disposition = StringBuffer('form-data; name="${_quote(f.name)}"');
          if (path != null) {
            disposition.write('; filename="${_quote(path.split(Platform.pathSeparator).last)}"');
          }
          req.write('--$boundary\r\nContent-Disposition: $disposition\r\n');
          if (path != null) {
            req.write('Content-Type: ${f.contentType ?? 'application/octet-stream'}\r\n\r\n');
            await req.addStream(File(path).openRead());
          } else {
            req.write('\r\n');
            req.add(utf8.encode(f.value ?? ''));
          }
          req.write('\r\n');
        }
        req.write('--$boundary--\r\n');
    }
  }

  Future<(BodyRef, int)> _readBody(
    Stream<List<int>> raw,
    String? encoding,
    int maxInMemory,
    int maxTotal,
    void Function(StreamSubscription<List<int>>) onBody,
    bool Function() isDone,
  ) async {
    var wire = 0;
    final counted = raw.map((chunk) {
      wire += chunk.length;
      return chunk;
    });
    final enc = encoding?.toLowerCase().trim();
    final Stream<List<int>> decoded = switch (enc) {
      'gzip' || 'x-gzip' => counted.transform(gzip.decoder),
      'deflate' => counted.transform(zlib.decoder),
      _ => counted,
    };

    final memory = BytesBuilder(copy: false);
    IOSink? sink;
    File? file;
    var total = 0;
    final done = Completer<void>();

    late final StreamSubscription<List<int>> sub;
    sub = decoded.listen(
      (chunk) {
        total += chunk.length;
        if (total > maxTotal) {
          unawaited(sub.cancel());
          if (!done.isCompleted) done.completeError(_TooLarge(maxTotal));
          return;
        }
        if (sink == null && total > maxInMemory) {
          final dir = _tempDir ?? Directory.systemTemp;
          file = File('${dir.path}${Platform.pathSeparator}reqly-body-${DateTime.now().microsecondsSinceEpoch}.bin');
          sink = file!.openWrite()..add(memory.takeBytes());
        }
        if (sink != null) {
          sink!.add(chunk);
        } else {
          memory.add(chunk);
        }
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    onBody(sub);

    try {
      await done.future;
    } catch (_) {
      await sink?.close();
      if (file != null && file!.existsSync()) file!.deleteSync();
      rethrow;
    }
    if (sink != null) {
      await sink!.close();
      return (FileBody(file!.path, total), wire);
    }
    return (InMemoryBody(Uint8List.fromList(memory.takeBytes())), wire);
  }

  /// Maps a transport exception to a user-facing [ExecutionError].
  static ExecutionError mapError(Object e, Uri uri) {
    final host = uri.host;
    if (e is _RedirectLimit) {
      return ExecutionError(ExecutionErrorKind.tooManyRedirects, 'Stopped after ${e.limit} redirects.');
    }
    if (e is _TooLarge) {
      return ExecutionError(
        ExecutionErrorKind.tooLarge,
        'The response is larger than the ${e.limit ~/ (1024 * 1024)} MB limit.',
      );
    }
    if (e is SocketException) {
      final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
      final code = e.osError?.errorCode;
      if (text.contains('failed host lookup') ||
          text.contains('nodename nor servname') ||
          text.contains('name or service not known') ||
          text.contains('no address associated')) {
        return ExecutionError(ExecutionErrorKind.dnsFailure, 'Could not resolve host $host.', detail: e.toString());
      }
      if (text.contains('connection refused') || code == 61 || code == 111 || code == 10061) {
        return ExecutionError(
          ExecutionErrorKind.connectionRefused,
          'Nothing is listening at $host:${uri.port}.',
          detail: e.toString(),
        );
      }
      if (text.contains('timed out')) {
        return ExecutionError(ExecutionErrorKind.timeout, 'Could not connect to $host in time.', detail: e.toString());
      }
      return ExecutionError(ExecutionErrorKind.connectionFailed, 'Could not connect to $host.', detail: e.toString());
    }
    if (e is HandshakeException || e is TlsException) {
      return ExecutionError(
        ExecutionErrorKind.tlsError,
        'The TLS handshake with $host failed. The certificate may be self-signed or expired.',
        detail: e.toString(),
      );
    }
    if (e is TimeoutException) {
      return ExecutionError(ExecutionErrorKind.timeout, 'The request timed out.', detail: e.toString());
    }
    if (e is FileSystemException) {
      return ExecutionError(
        ExecutionErrorKind.fileNotFound,
        'Could not read ${e.path ?? 'a file'} for the request body.',
        detail: e.toString(),
      );
    }
    if (e is HttpException) {
      return ExecutionError(
        ExecutionErrorKind.connectionFailed,
        'The connection to $host failed: ${e.message}.',
        detail: e.toString(),
      );
    }
    if (e is ArgumentError || e is FormatException) {
      return ExecutionError(ExecutionErrorKind.invalidUrl, 'The request is not valid: $e', detail: e.toString());
    }
    return ExecutionError(ExecutionErrorKind.unknown, 'The request failed: $e', detail: e.toString());
  }

  static String _quote(String s) => s.replaceAll('"', '%22').replaceAll('\r', '').replaceAll('\n', '');

  static String _formatDuration(Duration d) =>
      d.inMilliseconds % 1000 == 0 ? '${d.inSeconds} s' : '${d.inMilliseconds} ms';
}

const Set<int> _redirectCodes = {301, 302, 303, 307, 308};

class _RedirectLimit implements Exception {
  const _RedirectLimit(this.limit);

  final int limit;
}

class _TooLarge implements Exception {
  const _TooLarge(this.limit);

  final int limit;
}
