import 'package:meta/meta.dart';

enum IssueSeverity { info, warning, unsupported }

/// Something an importer or exporter could not carry over exactly.
@immutable
class CompatIssue {
  const CompatIssue(this.severity, this.message, {this.path});

  final IssueSeverity severity;
  final String message;

  /// Where in the source it happened, for example `item[2].request.auth`.
  final String? path;

  @override
  String toString() => '${severity.name}: $message${path == null ? '' : ' ($path)'}';
}
