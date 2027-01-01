import 'package:meta/meta.dart';

import 'response.dart';

/// Why a request produced no response.
enum ExecutionErrorKind {
  invalidUrl,

  /// The host part of the URL uses a `{{variable}}` no scope defines.
  undefinedVariable,
  dnsFailure,
  connectionRefused,
  connectionFailed,
  timeout,
  tlsError,
  cancelled,
  tooLarge,
  tooManyRedirects,
  fileNotFound,

  /// The proxy could not be reached, or refused the request (407).
  proxy,
  unknown,
}

@immutable
class ExecutionError {
  const ExecutionError(this.kind, this.message, {this.detail});

  final ExecutionErrorKind kind;

  /// One sentence a person can act on, for example
  /// "Could not resolve host api.example.com".
  final String message;

  /// The underlying exception text, for a "details" disclosure.
  final String? detail;

  /// A short title for the response panel.
  String get title => switch (kind) {
    ExecutionErrorKind.invalidUrl => 'Invalid URL',
    ExecutionErrorKind.undefinedVariable => 'Undefined variable',
    ExecutionErrorKind.dnsFailure => 'Host not found',
    ExecutionErrorKind.connectionRefused => 'Connection refused',
    ExecutionErrorKind.connectionFailed => 'Connection failed',
    ExecutionErrorKind.timeout => 'Timed out',
    ExecutionErrorKind.tlsError => 'TLS error',
    ExecutionErrorKind.cancelled => 'Cancelled',
    ExecutionErrorKind.tooLarge => 'Response too large',
    ExecutionErrorKind.tooManyRedirects => 'Too many redirects',
    ExecutionErrorKind.fileNotFound => 'File not found',
    ExecutionErrorKind.proxy => 'Proxy error',
    ExecutionErrorKind.unknown => 'Request failed',
  };

  @override
  String toString() => 'ExecutionError(${kind.name}: $message)';
}

/// The result of one send.
@immutable
sealed class ExecutionOutcome {
  const ExecutionOutcome({required this.startedAt, required this.elapsed});

  final DateTime startedAt;
  final Duration elapsed;
}

final class ExecutionSuccess extends ExecutionOutcome {
  const ExecutionSuccess(this.response, {required super.startedAt, required super.elapsed});

  final ResponseData response;
}

final class ExecutionFailure extends ExecutionOutcome {
  const ExecutionFailure(this.error, {required super.startedAt, required super.elapsed});

  final ExecutionError error;
}
