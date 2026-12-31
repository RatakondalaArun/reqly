import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'http_method.dart';

/// Where a response body is kept: in memory up to a cap, else a temp file.
@immutable
sealed class BodyRef {
  const BodyRef();

  int get length;

  /// Reads the whole body. For a file body this reads from disk.
  Future<Uint8List> readAll();

  /// Reads at most [maxBytes] from the start of the body.
  Future<Uint8List> readPrefix(int maxBytes);
}

final class InMemoryBody extends BodyRef {
  const InMemoryBody(this.bytes);

  final Uint8List bytes;

  @override
  int get length => bytes.length;

  @override
  Future<Uint8List> readAll() async => bytes;

  @override
  Future<Uint8List> readPrefix(int maxBytes) async =>
      bytes.length <= maxBytes ? bytes : Uint8List.sublistView(bytes, 0, maxBytes);
}

final class FileBody extends BodyRef {
  const FileBody(this.path, this.length);

  final String path;

  @override
  final int length;

  @override
  Future<Uint8List> readAll() => File(path).readAsBytes();

  @override
  Future<Uint8List> readPrefix(int maxBytes) async {
    final raf = await File(path).open();
    try {
      return await raf.read(maxBytes);
    } finally {
      await raf.close();
    }
  }
}

/// A body that was let go to save memory or disk; only its size is kept.
final class DroppedBody extends BodyRef {
  const DroppedBody(this.length);

  @override
  final int length;

  @override
  Future<Uint8List> readAll() async => Uint8List(0);

  @override
  Future<Uint8List> readPrefix(int maxBytes) async => Uint8List(0);
}

@immutable
class ResponseCookie {
  const ResponseCookie({
    required this.name,
    required this.value,
    this.domain,
    this.path,
    this.expires,
    this.maxAge,
    this.httpOnly = false,
    this.secure = false,
    this.sameSite,
  });

  final String name;
  final String value;
  final String? domain;
  final String? path;
  final DateTime? expires;
  final int? maxAge;
  final bool httpOnly;
  final bool secure;
  final String? sameSite;

  /// Short attribute summary, for example `HttpOnly · Secure · Path=/`.
  String get attributes => [
    if (httpOnly) 'HttpOnly',
    if (secure) 'Secure',
    if (sameSite != null) 'SameSite=$sameSite',
    if (path != null) 'Path=$path',
    if (domain != null) 'Domain=$domain',
    if (maxAge != null) 'Max-Age=$maxAge',
    if (expires != null) 'Expires=${HttpDate.format(expires!)}',
  ].join(' · ');
}

@immutable
class RedirectHop {
  const RedirectHop({required this.statusCode, required this.location, required this.method});

  final int statusCode;
  final Uri location;
  final HttpMethod method;
}

@immutable
class Timing {
  const Timing({required this.timeToFirstByte, required this.total});

  /// From the start of the send to the response headers of the final hop.
  final Duration timeToFirstByte;

  /// From the start of the send to the last body byte.
  final Duration total;
}

/// A completed HTTP exchange.
@immutable
class ResponseData {
  const ResponseData({
    required this.statusCode,
    required this.reason,
    required this.headers,
    required this.cookies,
    required this.body,
    required this.wireBytes,
    required this.timing,
    required this.redirects,
    required this.finalUri,
    required this.method,
    this.proxy,
  });

  final int statusCode;
  final String reason;

  /// Response headers in arrival order; names are lower case.
  final List<(String, String)> headers;
  final List<ResponseCookie> cookies;
  final BodyRef body;

  /// Bytes received for the body before decompression.
  final int wireBytes;
  final Timing timing;
  final List<RedirectHop> redirects;
  final Uri finalUri;
  final HttpMethod method;

  /// `host:port` of the proxy the last hop went through, or null when direct.
  final String? proxy;

  /// Decoded body size.
  int get bodyBytes => body.length;

  /// This response with another body, for example a [DroppedBody].
  ResponseData withBody(BodyRef next) => ResponseData(
    statusCode: statusCode,
    reason: reason,
    headers: headers,
    cookies: cookies,
    body: next,
    wireBytes: wireBytes,
    timing: timing,
    redirects: redirects,
    finalUri: finalUri,
    method: method,
    proxy: proxy,
  );

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final (k, v) in headers) {
      if (k == lower) return v;
    }
    return null;
  }

  String? get contentType => header('content-type');

  /// The charset from `Content-Type`, defaulting to UTF-8.
  Encoding get encoding {
    final ct = contentType;
    if (ct != null) {
      final match = RegExp(r'charset=([^;\s]+)', caseSensitive: false).firstMatch(ct);
      if (match != null) {
        final enc = Encoding.getByName(match.group(1)!.replaceAll('"', ''));
        if (enc != null) return enc;
      }
    }
    return utf8;
  }
}
