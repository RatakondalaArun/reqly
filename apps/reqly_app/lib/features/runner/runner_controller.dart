import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_core/reqly_core.dart';

import '../../data/body_files.dart';
import '../../data/db/database.dart';
import '../../data/repositories/environment_repository.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../chaining/extraction.dart';

/// What a runner runs: one folder (with its subfolders) or a whole project.
@immutable
class RunTarget {
  const RunTarget.folder(String this.folderId) : projectId = null;
  const RunTarget.project(String this.projectId) : folderId = null;

  final String? folderId;
  final String? projectId;

  /// The requests of this target in tree order.
  List<Request> requestsIn(WorkspaceTree tree) {
    if (folderId == null) return tree.allRequests.toList();
    FolderNode? find(List<FolderNode> nodes) {
      for (final n in nodes) {
        if (n.collection.id == folderId) return n;
        if (find(n.folders) case final hit?) return hit;
      }
      return null;
    }

    final node = find(tree.folders);
    if (node == null) return const [];
    return WorkspaceTree(tree.projectId, [node], const []).allRequests.toList();
  }

  @override
  bool operator ==(Object other) => other is RunTarget && other.folderId == folderId && other.projectId == projectId;

  @override
  int get hashCode => Object.hash(folderId, projectId);
}

/// The setup of a run.
@immutable
class RunConfig {
  const RunConfig({
    this.order,
    this.skipped = const {},
    this.environmentId,
    this.useActiveEnvironment = true,
    this.iterations = 1,
    this.delayMs = 0,
    this.stopOnFailure = false,
    this.errorsPass = false,
  });

  static const maxIterations = 100;
  static const maxDelayMs = 60000;

  /// Request ids in the order to run, for this run only; null keeps tree order.
  final List<String>? order;
  final Set<String> skipped;

  /// The environment to run with when [useActiveEnvironment] is false (null: none).
  final String? environmentId;
  final bool useActiveEnvironment;
  final int iterations;
  final int delayMs;
  final bool stopOnFailure;

  /// Treat 4xx and 5xx responses as passing.
  final bool errorsPass;

  /// [requests] in run order, skipped ones left out.
  List<Request> plan(List<Request> requests) {
    final byId = {for (final r in requests) r.id: r};
    final ordered = <Request>[
      for (final id in order ?? const <String>[])
        if (byId.remove(id) case final r?) r,
      // Requests added since the order was set go last, in tree order.
      ...requests.where((r) => byId.containsKey(r.id)),
    ];
    return ordered.where((r) => !skipped.contains(r.id)).toList();
  }

  RunConfig copyWith({
    List<String>? order,
    Set<String>? skipped,
    String? environmentId,
    bool clearEnvironment = false,
    bool? useActiveEnvironment,
    int? iterations,
    int? delayMs,
    bool? stopOnFailure,
    bool? errorsPass,
  }) => RunConfig(
    order: order ?? this.order,
    skipped: skipped ?? this.skipped,
    environmentId: clearEnvironment ? null : environmentId ?? this.environmentId,
    useActiveEnvironment: useActiveEnvironment ?? this.useActiveEnvironment,
    iterations: (iterations ?? this.iterations).clamp(1, maxIterations),
    delayMs: (delayMs ?? this.delayMs).clamp(0, maxDelayMs),
    stopOnFailure: stopOnFailure ?? this.stopOnFailure,
    errorsPass: errorsPass ?? this.errorsPass,
  );
}

/// One request of one iteration.
@immutable
class RunRow {
  const RunRow({
    required this.iteration,
    required this.requestId,
    required this.name,
    required this.method,
    required this.passed,
    this.url,
    this.response,
    this.resolved,
    this.elapsed,
    this.error,
    this.set = const [],
    this.missed = const [],
  });

  final int iteration;
  final String requestId;
  final String name;
  final String method;
  final String? url;
  final bool passed;
  final ResponseData? response;
  final ResolvedRequest? resolved;
  final Duration? elapsed;

  /// Why it failed before or without a response.
  final String? error;

  /// Variables its extract rules set.
  final List<String> set;

  /// Extract rules that found nothing, as "name: problem".
  final List<String> missed;

  /// False once the body was let go to save memory; status, headers and size stay.
  bool get bodyKept => response == null || response!.body is! DroppedBody;

  RunRow dropBody() => RunRow(
    iteration: iteration,
    requestId: requestId,
    name: name,
    method: method,
    passed: passed,
    url: url,
    response: response?.withBody(DroppedBody(response!.bodyBytes)),
    resolved: resolved,
    elapsed: elapsed,
    error: error,
    set: set,
    missed: missed,
  );

  Map<String, Object?> toJson() => {
    'iteration': iteration,
    'name': name,
    'method': method,
    'url': ?url,
    'status': ?response?.statusCode,
    'passed': passed,
    'timeMs': ?elapsed?.inMilliseconds,
    'bytes': ?response?.bodyBytes,
    'error': ?error,
    if (set.isNotEmpty) 'set': set,
    if (missed.isNotEmpty) 'missed': missed,
  };
}

enum RunPhase { idle, running, cancelling, finished, cancelled, stopped }

@immutable
class RunnerState {
  const RunnerState({
    this.config = const RunConfig(),
    this.phase = RunPhase.idle,
    this.rows = const [],
    this.planned = 0,
    this.startedAt,
    this.total = Duration.zero,
    this.environmentName,
  });

  final RunConfig config;
  final RunPhase phase;
  final List<RunRow> rows;

  /// Rows the run will make: requests × iterations.
  final int planned;
  final DateTime? startedAt;
  final Duration total;

  /// The environment the last run used.
  final String? environmentName;

  bool get busy => phase == RunPhase.running || phase == RunPhase.cancelling;
  int get passed => rows.where((r) => r.passed).length;
  int get failed => rows.length - passed;

  RunnerState copyWith({
    RunConfig? config,
    RunPhase? phase,
    List<RunRow>? rows,
    int? planned,
    DateTime? startedAt,
    Duration? total,
    String? environmentName,
  }) => RunnerState(
    config: config ?? this.config,
    phase: phase ?? this.phase,
    rows: rows ?? this.rows,
    planned: planned ?? this.planned,
    startedAt: startedAt ?? this.startedAt,
    total: total ?? this.total,
    environmentName: environmentName ?? this.environmentName,
  );

  /// The results as JSON, for Copy. Secret values are never included.
  String toJson() => const JsonEncoder.withIndent('  ').convert({
    'environment': environmentName,
    'iterations': config.iterations,
    'passed': passed,
    'failed': failed,
    'totalMs': total.inMilliseconds,
    'results': [for (final r in rows) r.toJson()],
  });
}

/// Runs a folder's requests one after another. Kept until the app quits, so
/// the last run of each folder is still there when the screen is reopened.
class RunnerController extends Notifier<RunnerState> {
  RunnerController(this.target);

  /// Rows that keep their response body, besides failed rows.
  static const keptBodies = 200;

  final RunTarget target;

  String get _owner => 'runner:${target.folderId ?? 'p:${target.projectId}'}';

  /// Adds [row], lets go of the body of the row that falls out of the last
  /// [keptBodies] (unless it failed), and tells [BodyFiles] what is held.
  List<RunRow> _append(List<RunRow> rows, RunRow row) {
    final next = [...rows, row];
    final out = next.length - keptBodies - 1;
    if (out >= 0 && next[out].passed && next[out].bodyKept) next[out] = next[out].dropBody();
    ref.read(bodyFilesProvider).hold(_owner, [
      for (final r in next)
        if (r.bodyKept) r.response,
    ]);
    return next;
  }

  var _cancel = false;

  @override
  RunnerState build() => const RunnerState();

  void configure(RunConfig Function(RunConfig) change) {
    if (state.busy) return;
    state = state.copyWith(config: change(state.config));
  }

  /// Stops after the current request.
  void cancel() {
    if (state.phase != RunPhase.running) return;
    _cancel = true;
    state = state.copyWith(phase: RunPhase.cancelling);
  }

  /// The environment a run uses: the chosen one, or the active one.
  Future<({String id, String name})?> _environment() async {
    final config = state.config;
    final list = await ref.read(environmentRepositoryProvider).watchEnvironments(ref.read(projectIdProvider)).first;
    final id = config.useActiveEnvironment ? ref.read(activeEnvironmentIdProvider) : config.environmentId;
    final env = list.where((e) => e.environment.id == id).firstOrNull;
    return env == null ? null : (id: env.environment.id, name: env.environment.name);
  }

  /// Variables for a request in [folderId]: overlay > environment > folders
  /// (nearest first) > globals. Read fresh from the database for each request.
  Future<VariableScopeChain> _chain(
    WorkspaceTree tree,
    String? folderId,
    ({String id, String name})? env,
    Map<ExtractTarget, VariableScope> overlay,
  ) async {
    final envs = ref.read(environmentRepositoryProvider);
    final scopes = <VariableScope>[];
    if (overlay[ExtractTarget.environment] case final o?) scopes.add(o);
    if (env != null) {
      scopes.add(
        VariableScope.fromVariables(
          ScopeKind.environment,
          await envs.variables(VarScope.environment, env.id),
          label: env.name,
        ),
      );
    }
    final folders = {for (final (f, _) in tree.flatFolders) f.id: f};
    String? id = folderId;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final folder = folders[id];
      if (folder == null) break;
      final vars = await envs.variables(VarScope.collection, id);
      if (vars.isNotEmpty) scopes.add(VariableScope.fromVariables(ScopeKind.collection, vars, label: folder.name));
      id = folder.parentId;
    }
    if (overlay[ExtractTarget.globals] case final o?) scopes.add(o);
    final globals = await envs.variables(VarScope.global, tree.projectId);
    if (globals.isNotEmpty) scopes.add(VariableScope.fromVariables(ScopeKind.global, globals, label: 'Global'));
    return VariableScopeChain(scopes);
  }

  Future<void> run() async {
    if (state.busy) return;
    final tree = await ref.read(workspaceRepositoryProvider).watchTree(ref.read(projectIdProvider)).first;
    final requests = state.config.plan(target.requestsIn(tree));
    final config = state.config;
    final env = await _environment();
    _cancel = false;
    ref.read(bodyFilesProvider).release(_owner);
    final started = DateTime.now();
    state = state.copyWith(
      phase: RunPhase.running,
      rows: const [],
      planned: requests.length * config.iterations,
      startedAt: started,
      total: Duration.zero,
      environmentName: env?.name ?? 'No environment',
    );
    if (requests.isEmpty) {
      state = state.copyWith(phase: RunPhase.finished);
      return;
    }

    final repo = ref.read(workspaceRepositoryProvider);
    final executor = ref.read(executorProvider);
    final extraction = ref.read(extractionServiceProvider);
    final builder = RequestBuilder(defaults: ref.read(defaultSettingsProvider));
    // Values extracted during this run, used even if saving them failed.
    final overlayValues = {for (final t in ExtractTarget.values) t: <String, String>{}};
    final overlaySecrets = {for (final t in ExtractTarget.values) t: <String>{}};
    Map<ExtractTarget, VariableScope> overlay() => {
      for (final t in ExtractTarget.values)
        if (overlayValues[t]!.isNotEmpty)
          t: VariableScope(
            t == ExtractTarget.globals || env == null ? ScopeKind.global : ScopeKind.environment,
            Map.of(overlayValues[t]!),
            label: 'This run',
            secretNames: Set.of(overlaySecrets[t]!),
          ),
    };

    var stopped = false;
    outer:
    for (var i = 1; i <= config.iterations; i++) {
      for (final row in requests) {
        if (_cancel || !ref.mounted) break outer;
        final spec = repo.hydrated(row);
        final result = await _runOne(
          i,
          row,
          spec,
          builder: builder,
          chain: await _chain(tree, spec.collectionId, env, overlay()),
          inheritedAuth: await repo.inheritedAuth(spec.collectionId),
          executor: executor,
          errorsPass: config.errorsPass,
        );
        if (!ref.mounted) return;
        var rowOut = result.row;
        if (result.extracted.isNotEmpty) {
          final outcome = await extraction.apply(result.extracted, projectId: tree.projectId, environment: env);
          for (final r in outcome.found) {
            final t = env == null ? ExtractTarget.globals : r.rule.target;
            overlayValues[t]![r.rule.variable.trim()] = r.value!;
            if (r.rule.secret) overlaySecrets[t]!.add(r.rule.variable.trim());
          }
          rowOut = RunRow(
            iteration: rowOut.iteration,
            requestId: rowOut.requestId,
            name: rowOut.name,
            method: rowOut.method,
            url: rowOut.url,
            passed: rowOut.passed,
            response: rowOut.response,
            resolved: rowOut.resolved,
            elapsed: rowOut.elapsed,
            error: outcome.error,
            set: [for (final r in outcome.found) r.rule.variable.trim()],
            missed: [for (final r in outcome.missed) '${r.rule.variable}: ${r.problem}'],
          );
        }
        if (!ref.mounted) return;
        state = state.copyWith(rows: _append(state.rows, rowOut), total: DateTime.now().difference(started));
        if (!rowOut.passed && config.stopOnFailure) {
          stopped = true;
          break outer;
        }
        if (config.delayMs > 0 && !(i == config.iterations && row == requests.last)) {
          final until = DateTime.now().add(Duration(milliseconds: config.delayMs));
          while (!_cancel && DateTime.now().isBefore(until)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      phase: stopped
          ? RunPhase.stopped
          : _cancel
          ? RunPhase.cancelled
          : RunPhase.finished,
      total: DateTime.now().difference(started),
    );
  }

  Future<({RunRow row, List<ExtractResult> extracted})> _runOne(
    int iteration,
    Request row,
    RequestSpec spec, {
    required RequestBuilder builder,
    required VariableScopeChain chain,
    required AuthConfig? inheritedAuth,
    required RequestExecutor executor,
    required bool errorsPass,
  }) async {
    RunRow failed(String error, {String? url}) => RunRow(
      iteration: iteration,
      requestId: row.id,
      name: spec.displayName,
      method: spec.method.name,
      url: url,
      passed: false,
      error: error,
    );
    final ResolvedRequest resolved;
    try {
      resolved = builder.resolve(spec, chain, inheritedAuth: inheritedAuth);
    } on RequestBuildException catch (e) {
      return (row: failed(e.error.message), extracted: const <ExtractResult>[]);
    }
    final url = resolved.uri.toString();
    final outcome = await executor.execute(resolved);
    switch (outcome) {
      case ExecutionFailure(:final error, :final elapsed):
        final r = failed(error.message, url: url);
        return (
          row: RunRow(
            iteration: iteration,
            requestId: row.id,
            name: r.name,
            method: r.method,
            url: url,
            passed: false,
            resolved: resolved,
            elapsed: elapsed,
            error: error.message,
          ),
          extracted: const <ExtractResult>[],
        );
      case ExecutionSuccess(:final response, :final elapsed):
        var extracted = const <ExtractResult>[];
        if (response.statusCode < 400 && spec.extractors.any((e) => e.active)) {
          extracted = Extractors.apply(
            spec.extractors,
            status: response.statusCode,
            headers: response.headers,
            body: await responseText(response),
          );
        }
        return (
          row: RunRow(
            iteration: iteration,
            requestId: row.id,
            name: spec.displayName,
            method: spec.method.name,
            url: url,
            passed: response.statusCode < 400 || errorsPass,
            response: response,
            resolved: resolved,
            elapsed: elapsed,
          ),
          extracted: extracted,
        );
    }
  }
}

final runnerProvider = NotifierProvider.family<RunnerController, RunnerState, RunTarget>(RunnerController.new);
