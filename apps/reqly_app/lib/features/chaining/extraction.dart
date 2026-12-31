import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/environment_repository.dart';
import '../../state/providers.dart';

/// Reads up to [maxBytes] of a response body as text.
Future<String?> responseText(ResponseData response, {int maxBytes = 10 * 1024 * 1024}) async {
  try {
    final bytes = await response.body.readPrefix(maxBytes);
    return response.encoding.decode(bytes);
  } on Object {
    return null;
  }
}

/// One scope that extract rules wrote to, with its variables before, for Undo.
@immutable
class ExtractWrite {
  const ExtractWrite(this.scope, this.scopeId, this.label, this.before);

  final VarScope scope;
  final String scopeId;

  /// The environment's name, or "Globals".
  final String label;
  final List<Variable> before;
}

/// What a send's extract rules did.
@immutable
class ExtractionOutcome {
  const ExtractionOutcome({required this.results, required this.targets, required this.writes, this.error});

  final List<ExtractResult> results;

  /// Where each found result went ("Development", "Globals"), by rule id.
  final Map<String, String> targets;
  final List<ExtractWrite> writes;

  /// Set when values could not be saved (keychain unavailable).
  final String? error;

  List<ExtractResult> get found => results.where((r) => r.found).toList();
  List<ExtractResult> get missed => results.where((r) => !r.found).toList();
}

/// The environment a request ran with, if any.
typedef ActiveEnv = ({String id, String name});

/// Writes extract results into variables. Secrets go to the keychain through
/// the repository, like any secret variable.
class ExtractionService {
  ExtractionService(this._envs);

  final EnvironmentRepository _envs;

  Future<ExtractionOutcome> apply(
    List<ExtractResult> results, {
    required String projectId,
    required ActiveEnv? environment,
  }) async {
    final groups = <(VarScope, String, String), List<ExtractResult>>{};
    final targets = <String, String>{};
    for (final r in results.where((r) => r.found)) {
      final toEnv = r.rule.target == ExtractTarget.environment && environment != null;
      final key = toEnv
          ? (VarScope.environment, environment.id, environment.name)
          : (VarScope.global, projectId, 'Globals');
      (groups[key] ??= []).add(r);
      targets[r.rule.id] = key.$3;
    }
    final writes = <ExtractWrite>[];
    try {
      for (final MapEntry(key: (scope, id, label), value: list) in groups.entries) {
        final before = await _envs.variables(scope, id);
        final next = [...before];
        for (final r in list) {
          final name = r.rule.variable.trim();
          final at = next.indexWhere((v) => v.key == name);
          if (at >= 0) {
            final old = next[at];
            // Never turn a secret into plain text.
            next[at] = old.copyWith(value: r.value, enabled: true, secret: old.secret || r.rule.secret);
          } else {
            next.add(Variable(key: name, value: r.value, secret: r.rule.secret));
          }
        }
        await _envs.saveVariables(scope, id, next);
        writes.add(ExtractWrite(scope, id, label, before));
      }
    } on Object catch (e) {
      return ExtractionOutcome(
        results: results,
        targets: targets,
        writes: writes,
        error: e.runtimeType.toString().contains('SecretStore')
            ? 'Secret values could not be saved: the system keychain is not available.'
            : 'The values could not be saved.',
      );
    }
    return ExtractionOutcome(results: results, targets: targets, writes: writes);
  }

  /// Puts every written scope back as it was.
  Future<void> undo(ExtractionOutcome outcome) async {
    for (final w in outcome.writes.reversed) {
      await _envs.saveVariables(w.scope, w.scopeId, w.before);
    }
  }
}

/// The latest extraction from a send, for the toast. [seq] makes repeats
/// distinct.
@immutable
class ExtractionEvent {
  const ExtractionEvent(this.seq, this.outcome);

  final int seq;
  final ExtractionOutcome outcome;
}

class ExtractionEventController extends Notifier<ExtractionEvent?> {
  var _seq = 0;

  @override
  ExtractionEvent? build() => null;

  void emit(ExtractionOutcome outcome) => state = ExtractionEvent(++_seq, outcome);
}

final extractionEventProvider = NotifierProvider<ExtractionEventController, ExtractionEvent?>(
  ExtractionEventController.new,
);

final extractionServiceProvider = Provider((ref) => ExtractionService(ref.watch(environmentRepositoryProvider)));

/// Shows what a send's extract rules did: a toast with Undo, a warning for
/// rules that found nothing, or the save error.
void showExtractionToast(BuildContext context, WidgetRef ref, ExtractionOutcome o) {
  final toaster = RqToaster.of(context);
  if (o.error != null) {
    toaster.show(o.error!, tone: RqToastTone.danger);
    return;
  }
  final found = o.found;
  if (found.isNotEmpty) {
    final where = {for (final r in found) o.targets[r.rule.id]}.whereType<String>().join(' and ');
    String shown(ExtractResult r) {
      final v = r.value!;
      if (r.rule.secret) return maskSecret(v);
      return v.length > 24 ? '${v.substring(0, 24)}…' : v;
    }

    toaster.show(
      found.length == 1 ? 'Set ${found.single.rule.variable} in $where' : 'Set ${found.length} variables in $where',
      detail: found.map((r) => '${r.rule.variable} = ${shown(r)}').join('\n'),
      tone: RqToastTone.success,
      actions: [RqToastAction('Undo', () => ref.read(extractionServiceProvider).undo(o))],
    );
  }
  final missed = o.missed;
  if (missed.isNotEmpty) {
    toaster.show(
      missed.length == 1
          ? '1 extract rule found nothing: ${missed.single.rule.variable}'
          : '${missed.length} extract rules found nothing',
      detail: missed.map((r) => '${r.rule.variable} (${r.rule.describe}): ${r.problem}').join('\n'),
      tone: RqToastTone.warning,
    );
  }
}
