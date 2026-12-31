import 'package:meta/meta.dart';

import '../model/auth_config.dart';
import '../model/request_spec.dart';
import '../model/variable.dart';
import 'compat.dart';

/// A folder of an import or export: requests, subfolders, auth, variables.
@immutable
class BundleFolder {
  const BundleFolder({
    required this.name,
    this.description,
    this.auth = const InheritAuth(),
    this.variables = const [],
    this.folders = const [],
    this.requests = const [],
  });

  final String name;
  final String? description;
  final AuthConfig auth;
  final List<Variable> variables;
  final List<BundleFolder> folders;
  final List<RequestSpec> requests;

  int get requestCount => requests.length + folders.fold(0, (n, f) => n + f.requestCount);
  int get folderCount => folders.length + folders.fold(0, (n, f) => n + f.folderCount);
}

@immutable
class BundleEnvironment {
  const BundleEnvironment({required this.name, this.color, this.variables = const []});

  final String name;
  final String? color;
  final List<Variable> variables;
}

enum BundleFormat {
  postmanCollection,
  postmanEnvironment,
  openApi,
  reqly;

  /// Whether importing it adds requests (rather than only environments).
  bool get hasRequests => this != postmanEnvironment;
}

/// What an importer produced, or what an exporter writes: folders and
/// requests at the top level, environments and globals, and the report.
/// Pure data, so it can cross isolates and be checked without a database.
@immutable
class Bundle {
  const Bundle({
    required this.format,
    required this.formatLabel,
    required this.name,
    this.folders = const [],
    this.requests = const [],
    this.environments = const [],
    this.globals = const [],
    this.issues = const [],
  });

  final BundleFormat format;

  /// Such as `Postman Collection v2.1`.
  final String formatLabel;

  /// The collection, API or file title.
  final String name;
  final List<BundleFolder> folders;
  final List<RequestSpec> requests;
  final List<BundleEnvironment> environments;
  final List<Variable> globals;

  /// The compatibility report, in display order.
  final List<CompatIssue> issues;

  int get requestCount => requests.length + folders.fold(0, (n, f) => n + f.requestCount);
  int get folderCount => folders.length + folders.fold(0, (n, f) => n + f.folderCount);
}

/// A file that cannot be imported. [path] says where, such as `item[3].request.url`.
class ImportException implements Exception {
  const ImportException(this.message, {this.path});

  final String message;
  final String? path;

  @override
  String toString() => path == null ? message : '$message ($path)';
}

/// Size limits that protect the app from huge or hostile files.
abstract final class ImportLimits {
  static const maxBytes = 20 * 1024 * 1024;
  static const maxRequests = 10000;
  static const maxDepth = 32;
}

/// Counts what an importer saw and enforces [ImportLimits].
class ImportCounter {
  int requests = 0;

  void request(String path) {
    if (++requests > ImportLimits.maxRequests) {
      throw ImportException(
        'The file has more than ${ImportLimits.maxRequests} requests, which is more than Reqly imports at once.',
        path: path,
      );
    }
  }

  static void depth(int depth, String path) {
    if (depth > ImportLimits.maxDepth) {
      throw ImportException('Folders are nested more than ${ImportLimits.maxDepth} levels deep.', path: path);
    }
  }
}

/// Postman and OpenAPI dynamic values Reqly also supports, by their names.
const dynamicAliases = {
  r'$guid': r'$guid',
  r'$uuid': r'$uuid',
  r'$randomUUID': r'$uuid',
  r'$timestamp': r'$timestamp',
  r'$isoTimestamp': r'$isoTimestamp',
  r'$randomInt': r'$randomInt',
};
