import 'dart:convert';

import '../../http/resolved_request.dart';
import '../../model/http_method.dart';

/// Writes a [ResolvedRequest] as a bash `curl` command.
abstract final class CurlExporter {
  /// [multiline] puts each option on its own line with `\` continuations.
  /// Secret values are whatever the resolved request holds; callers decide
  /// whether to resolve secrets before exporting.
  static String export(ResolvedRequest request, {bool multiline = true}) {
    final parts = <String>['curl'];
    if (request.method != HttpMethod.get || request.body is! EmptyPayload) {
      if (!(request.method == HttpMethod.post && request.body is! EmptyPayload)) {
        parts.add('-X ${request.method.label}');
      }
    }
    parts.add(quote(request.uri.toString()));
    final isMultipart = request.body is MultipartPayload;
    for (final (k, v) in request.headers) {
      if (isMultipart && k.toLowerCase() == 'content-type') continue;
      parts.add('-H ${quote('$k: $v')}');
    }
    switch (request.body) {
      case EmptyPayload():
        break;
      case BytesPayload(:final bytes):
        parts.add('--data-raw ${quote(utf8.decode(bytes, allowMalformed: true))}');
      case MultipartPayload(:final fields):
        for (final f in fields) {
          if (f.filePath != null) {
            final type = f.contentType == null ? '' : ';type=${f.contentType}';
            parts.add('-F ${quote('${f.name}=@${f.filePath}$type')}');
          } else {
            parts.add('--form-string ${quote('${f.name}=${f.value}')}');
          }
        }
    }
    if (!request.settings.verifyTls) parts.add('-k');
    if (request.settings.followRedirects) parts.add('-L');
    return parts.join(multiline ? ' \\\n  ' : ' ');
  }

  /// Single-quotes [s] for bash. A `'` becomes `'\''`.
  static String quote(String s) {
    if (RegExp(r'^[A-Za-z0-9_\-./:=@%+,]+$').hasMatch(s)) return s;
    return "'${s.replaceAll("'", r"'\''")}'";
  }
}
