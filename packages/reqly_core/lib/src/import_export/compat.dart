import 'package:meta/meta.dart';

enum IssueSeverity { info, warning, unsupported }

/// Something an importer or exporter could not carry over exactly.
@immutable
class CompatIssue {
  const CompatIssue(this.severity, this.message, {this.path, this.note});

  final IssueSeverity severity;
  final String message;

  /// What was done about it, such as `kept, not run`. Shown next to [message].
  final String? note;

  /// Where in the source it happened, for example `item[2].request.auth`.
  final String? path;

  @override
  String toString() => '${severity.name}: $message${note == null ? '' : ' [$note]'}${path == null ? '' : ' ($path)'}';
}
