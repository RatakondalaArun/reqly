import 'dart:convert';

import '../../model/auth_config.dart';
import '../../model/request_spec.dart';
import '../../model/variable.dart';
import '../../util/ids.dart';
import '../bundle.dart';
import '../compat.dart';

/// Reqly's own export file (`.reqly.json`), version 1. Lossless.
abstract final class ReqlyExporter {
  static const version = 1;

  /// Secret values are written only when [includeSecrets] is true; otherwise
  /// secret variables keep their name and are marked secret, with no value.
  static String export(Bundle bundle, {bool includeSecrets = false}) {
    Map<String, Object?> variable(Variable v) => v.toJson(includeSecrets: includeSecrets);
    Map<String, Object?> request(RequestSpec r) {
      final json = r.toJson(includeSecrets: includeSecrets)..remove('collectionId');
      return json;
    }

    Map<String, Object?> folder(BundleFolder f) => {
      'name': f.name,
      if (f.description != null) 'description': f.description,
      'auth': f.auth.toJson(),
      'variables': [for (final v in f.variables) variable(v)],
      'folders': [for (final c in f.folders) folder(c)],
      'requests': [for (final r in f.requests) request(r)],
    };

    return const JsonEncoder.withIndent('  ').convert({
      'reqly': version,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'name': bundle.name,
      'secretsIncluded': includeSecrets,
      'folders': [for (final f in bundle.folders) folder(f)],
      'requests': [for (final r in bundle.requests) request(r)],
      'environments': [
        for (final e in bundle.environments)
          {
            'name': e.name,
            if (e.color != null) 'color': e.color,
            'variables': [for (final v in e.variables) variable(v)],
          },
      ],
      'globals': [for (final v in bundle.globals) variable(v)],
    });
  }
}

/// Reads a Reqly export. Every request and variable gets a new id, so
/// importing a file twice gives two independent copies.
abstract final class ReqlyImporter {
  static Bundle parse(Map<String, Object?> doc) {
    final version = doc['reqly'];
    if (version is! int || version > ReqlyExporter.version) {
      throw ImportException(
        'This Reqly file is version $version; this app reads up to version ${ReqlyExporter.version}.',
      );
    }
    final counter = ImportCounter();
    var secretsMissing = 0;

    List<Variable> variables(Object? raw) => [
      for (final v in _maps(raw))
        () {
          final parsed = Variable.fromJson(v);
          if (parsed.secret && parsed.value == null) secretsMissing++;
          return Variable(
            key: parsed.key,
            value: parsed.value ?? (parsed.secret ? '' : null),
            enabled: parsed.enabled,
            secret: parsed.secret,
            description: parsed.description,
          );
        }(),
    ];

    List<RequestSpec> requests(Object? raw, String path) {
      final list = _maps(raw);
      return [
        for (var i = 0; i < list.length; i++)
          () {
            counter.request('$path[$i]');
            final spec = RequestSpec.fromJson(list[i]);
            secretsMissing += spec.variables.where((v) => v.secret && v.value == null).length;
            return spec.copyWith(
              id: newId(),
              clearCollection: true,
              variables: [for (final v in spec.variables) v.withNewId()],
            );
          }(),
      ];
    }

    BundleFolder folder(Map<String, Object?> f, String path, int depth) {
      ImportCounter.depth(depth, path);
      final children = _maps(f['folders']);
      return BundleFolder(
        name: f['name'] is String ? f['name']! as String : 'Folder',
        description: f['description'] is String ? f['description']! as String : null,
        auth: AuthConfig.fromJson(f['auth'] is Map ? (f['auth']! as Map).cast<String, Object?>() : null),
        variables: variables(f['variables']),
        folders: [for (var i = 0; i < children.length; i++) folder(children[i], '$path.folders[$i]', depth + 1)],
        requests: requests(f['requests'], '$path.requests'),
      );
    }

    final top = _maps(doc['folders']);
    final folders = [for (var i = 0; i < top.length; i++) folder(top[i], 'folders[$i]', 1)];
    final rootRequests = requests(doc['requests'], 'requests');
    final environments = [
      for (final e in _maps(doc['environments']))
        BundleEnvironment(
          name: e['name'] is String ? e['name']! as String : 'Environment',
          color: e['color'] is String ? e['color']! as String : null,
          variables: variables(e['variables']),
        ),
    ];
    final globals = variables(doc['globals']);
    final name = doc['name'] is String ? doc['name']! as String : 'Reqly export';
    final bundle = Bundle(
      format: BundleFormat.reqly,
      formatLabel: 'Reqly export v$version',
      name: name,
      folders: folders,
      requests: rootRequests,
      environments: environments,
      globals: globals,
    );
    return Bundle(
      format: bundle.format,
      formatLabel: bundle.formatLabel,
      name: name,
      folders: folders,
      requests: rootRequests,
      environments: environments,
      globals: globals,
      issues: [
        CompatIssue(
          IssueSeverity.info,
          '${bundle.requestCount} requests, ${bundle.folderCount} folders',
          note: 'imported',
        ),
        if (environments.isNotEmpty || globals.isNotEmpty)
          CompatIssue(
            IssueSeverity.info,
            '${environments.length} environments, ${globals.length} globals',
            note: 'imported',
          ),
        if (secretsMissing > 0)
          CompatIssue(
            IssueSeverity.warning,
            '$secretsMissing secret variables without values',
            note: 'exported without secrets; fill them in',
          ),
      ],
    );
  }

  static List<Map<String, Object?>> _maps(Object? raw) => [
    if (raw is List)
      for (final e in raw)
        if (e is Map) e.cast<String, Object?>(),
  ];
}

extension on Variable {
  Variable withNewId() => Variable(key: key, value: value, enabled: enabled, secret: secret, description: description);
}
