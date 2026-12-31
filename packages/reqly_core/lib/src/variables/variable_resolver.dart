import 'dart:math';

import 'package:meta/meta.dart';

import '../model/variable.dart';
import '../util/ids.dart';

/// The scopes a value can come from, highest precedence first.
enum ScopeKind { local, environment, collection, global }

/// One scope's enabled values.
@immutable
class VariableScope {
  const VariableScope(this.kind, this.values, {this.label});

  /// Builds a scope from [variables], skipping disabled ones and blank keys.
  /// [secretValues] supplies values for secret variables by variable id.
  factory VariableScope.fromVariables(
    ScopeKind kind,
    Iterable<Variable> variables, {
    String? label,
    Map<String, String> secretValues = const {},
  }) {
    final values = <String, String>{};
    for (final v in variables) {
      if (!v.enabled || v.key.trim().isEmpty) continue;
      final value = v.secret ? (secretValues[v.id] ?? v.value) : v.value;
      if (value == null) continue;
      values.putIfAbsent(v.key.trim(), () => value);
    }
    return VariableScope(kind, values, label: label);
  }

  final ScopeKind kind;
  final Map<String, String> values;

  /// For display: the environment or collection name.
  final String? label;
}

/// Where a resolved name came from.
@immutable
class VariableHit {
  const VariableHit(this.value, this.scope);

  final String value;

  /// Null for dynamic values such as `$uuid`.
  final VariableScope? scope;
}

/// The result of resolving a string.
@immutable
class Resolved {
  const Resolved(this.text, this.unresolved);

  final String text;

  /// Names that had no value, in order of first appearance.
  final List<String> unresolved;
}

/// Ordered scopes: Local > Environment > Collection (nearest folder first) > Global.
class VariableScopeChain {
  VariableScopeChain(List<VariableScope> scopes)
    : scopes = List<VariableScope>.unmodifiable(
        <VariableScope>[...scopes]..sort((a, b) => a.kind.index.compareTo(b.kind.index)),
      );

  /// A chain with no scopes. Only dynamic values resolve.
  static final VariableScopeChain empty = VariableScopeChain(const []);

  final List<VariableScope> scopes;

  static final RegExp pattern = RegExp(r'\{\{\s*([^{}\s][^{}]*?)\s*\}\}');
  static final Random _random = Random();

  /// Looks up one name. Names starting with `$` are dynamic values.
  VariableHit? lookup(String name) {
    if (name.startsWith(r'$')) {
      final dynamicValue = _dynamic(name);
      return dynamicValue == null ? null : VariableHit(dynamicValue, null);
    }
    for (final scope in scopes) {
      final value = scope.values[name];
      if (value != null) return VariableHit(value, scope);
    }
    return null;
  }

  /// Replaces every `{{name}}` in [input]. Unknown names stay as written.
  /// Values are not resolved again, so a value containing `{{x}}` is literal.
  Resolved resolve(String input) {
    if (!input.contains('{{')) return Resolved(input, const []);
    final missing = <String>[];
    final text = input.replaceAllMapped(pattern, (m) {
      final name = m.group(1)!;
      final hit = lookup(name);
      if (hit == null) {
        if (!missing.contains(name)) missing.add(name);
        return m.group(0)!;
      }
      return hit.value;
    });
    return Resolved(text, missing);
  }

  /// All names defined in any scope, for autocomplete.
  Set<String> get names => {for (final s in scopes) ...s.values.keys};

  static String? _dynamic(String name) => switch (name) {
    r'$uuid' || r'$guid' => newRandomUuid(),
    r'$timestamp' => (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString(),
    r'$isoTimestamp' => DateTime.now().toUtc().toIso8601String(),
    r'$randomInt' => _random.nextInt(1000).toString(),
    _ => null,
  };

  /// The dynamic names supported, for autocomplete.
  static const List<String> dynamicNames = [r'$uuid', r'$timestamp', r'$isoTimestamp', r'$randomInt'];
}

/// Finds `{{name}}` references in [text], for highlighting.
Iterable<({int start, int end, String name})> findVariableRefs(String text) sync* {
  for (final m in VariableScopeChain.pattern.allMatches(text)) {
    yield (start: m.start, end: m.end, name: m.group(1)!);
  }
}
