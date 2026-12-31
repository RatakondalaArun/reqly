import 'dart:convert';

import 'package:meta/meta.dart';

import '../model/json.dart';
import '../util/ids.dart';
import 'json_path.dart';

enum ExtractSource {
  jsonBody('JSON body'),
  header('Header'),
  status('Status code'),
  regex('Regex on body');

  const ExtractSource(this.label);

  final String label;
}

enum ExtractTarget {
  /// The active environment, or globals when none is active.
  environment('Active environment'),
  globals('Globals');

  const ExtractTarget(this.label);

  final String label;
}

/// A rule that copies a value from a response into a variable. Rules only
/// read the response; nothing is evaluated.
@immutable
class Extractor {
  Extractor({
    String? id,
    this.enabled = true,
    this.source = ExtractSource.jsonBody,
    this.expression = '',
    this.variable = '',
    this.target = ExtractTarget.environment,
    this.secret = false,
  }) : id = id ?? newId();

  factory Extractor.fromJson(Map<String, Object?> json) => Extractor(
    id: json.str('id'),
    enabled: json.boolean('enabled') ?? true,
    source: ExtractSource.values.asNameMap()[json.str('source')] ?? ExtractSource.jsonBody,
    expression: json.str('expression') ?? '',
    variable: json.str('variable') ?? '',
    target: ExtractTarget.values.asNameMap()[json.str('target')] ?? ExtractTarget.environment,
    secret: json.boolean('secret') ?? false,
  );

  final String id;
  final bool enabled;
  final ExtractSource source;

  /// A JSON path, header name or regular expression. Unused for [ExtractSource.status].
  final String expression;
  final String variable;
  final ExtractTarget target;
  final bool secret;

  /// Enabled and complete enough to run.
  bool get active =>
      enabled && variable.trim().isNotEmpty && (source == ExtractSource.status || expression.trim().isNotEmpty);

  /// For messages: `header X-Request-Id`, `$.data.token`.
  String get describe => switch (source) {
    ExtractSource.jsonBody => expression,
    ExtractSource.header => 'header $expression',
    ExtractSource.status => 'status code',
    ExtractSource.regex => 'regex /$expression/',
  };

  Extractor copyWith({
    bool? enabled,
    ExtractSource? source,
    String? expression,
    String? variable,
    ExtractTarget? target,
    bool? secret,
  }) => Extractor(
    id: id,
    enabled: enabled ?? this.enabled,
    source: source ?? this.source,
    expression: expression ?? this.expression,
    variable: variable ?? this.variable,
    target: target ?? this.target,
    secret: secret ?? this.secret,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    if (!enabled) 'enabled': false,
    'source': source.name,
    if (expression.isNotEmpty) 'expression': expression,
    'variable': variable,
    'target': target.name,
    if (secret) 'secret': true,
  };

  @override
  bool operator ==(Object other) =>
      other is Extractor &&
      other.id == id &&
      other.enabled == enabled &&
      other.source == source &&
      other.expression == expression &&
      other.variable == variable &&
      other.target == target &&
      other.secret == secret;

  @override
  int get hashCode => Object.hash(id, enabled, source, expression, variable, target, secret);
}

/// What one rule found. [value] is null when it found nothing; [problem]
/// then says why (never containing response content).
@immutable
class ExtractResult {
  const ExtractResult(this.rule, this.value, [this.problem]);

  final Extractor rule;
  final String? value;
  final String? problem;

  bool get found => value != null;
}

abstract final class Extractors {
  /// Runs the active [rules] against a response. Pure: the caller writes the
  /// values. [body] is the decoded body text (null when not available).
  static List<ExtractResult> apply(
    List<Extractor> rules, {
    required int status,
    required List<(String, String)> headers,
    required String? body,
  }) {
    Object? json;
    var jsonTried = false;
    final results = <ExtractResult>[];
    for (final rule in rules.where((r) => r.active)) {
      switch (rule.source) {
        case ExtractSource.status:
          results.add(ExtractResult(rule, '$status'));
        case ExtractSource.header:
          final name = rule.expression.trim().toLowerCase();
          final hit = headers.where((h) => h.$1.toLowerCase() == name).firstOrNull;
          results.add(ExtractResult(rule, hit?.$2, hit == null ? 'no ${rule.expression} header' : null));
        case ExtractSource.jsonBody:
          if (!jsonTried) {
            jsonTried = true;
            try {
              json = body == null ? JsonPathLite.missing : jsonDecode(body);
            } on FormatException {
              json = JsonPathLite.missing;
            }
          }
          if (identical(json, JsonPathLite.missing)) {
            results.add(ExtractResult(rule, null, 'the body is not JSON'));
            continue;
          }
          try {
            final v = JsonPathLite.read(json, rule.expression);
            if (identical(v, JsonPathLite.missing)) {
              results.add(ExtractResult(rule, null, 'nothing at ${rule.expression}'));
            } else {
              results.add(
                ExtractResult(rule, switch (v) {
                  String() => v,
                  num() || bool() || null => '$v',
                  _ => jsonEncode(v),
                }),
              );
            }
          } on FormatException catch (e) {
            results.add(ExtractResult(rule, null, e.message));
          }
        case ExtractSource.regex:
          final RegExp re;
          try {
            re = RegExp(rule.expression, multiLine: true);
          } on FormatException {
            results.add(ExtractResult(rule, null, 'invalid regular expression'));
            continue;
          }
          final m = body == null ? null : re.firstMatch(body);
          results.add(
            m == null
                ? ExtractResult(rule, null, 'no match')
                : ExtractResult(rule, m.groupCount >= 1 ? (m.group(1) ?? '') : m.group(0)),
          );
      }
    }
    return results;
  }
}
