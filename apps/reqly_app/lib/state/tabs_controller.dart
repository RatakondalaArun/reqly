import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_core/reqly_core.dart';

import '../data/body_files.dart';
import '../data/repositories/repositories.dart';
import '../features/chaining/extraction.dart';
import 'providers.dart';

/// What the response panel shows for a tab.
sealed class RunState {
  const RunState();
}

final class RunIdle extends RunState {
  const RunIdle();
}

final class RunInFlight extends RunState {
  const RunInFlight(this.cancel, this.startedAt);

  final CancelToken cancel;
  final DateTime startedAt;
}

final class RunDone extends RunState {
  const RunDone(this.outcome, this.resolved);

  final ExecutionOutcome outcome;

  /// What was actually sent; null when the request could not be built.
  final ResolvedRequest? resolved;
}

/// One open request.
/// A response kept in a tab's memory for Compare.
class ResponseSnapshot {
  const ResponseSnapshot(this.seq, this.at, this.response, this.elapsed);

  /// 1, 2, 3… within the tab.
  final int seq;
  final DateTime at;
  final ResponseData response;
  final Duration elapsed;
}

class RequestTab {
  const RequestTab({
    required this.id,
    required this.spec,
    this.savedRequestId,
    this.savedSnapshot,
    this.run = const RunIdle(),
    this.warnings = const [],
    this.responses = const [],
  });

  /// How many responses a tab keeps for Compare.
  static const keptResponses = 5;

  /// In-memory body bytes a tab keeps for Compare. Bodies spilled to disk do
  /// not count.
  static const keptBytes = 32 * 1024 * 1024;

  /// Drops the oldest responses until the in-memory bodies fit [keptBytes].
  /// The newest is always kept.
  static List<ResponseSnapshot> capResponses(List<ResponseSnapshot> list) {
    int memory(ResponseSnapshot s) => s.response.body is InMemoryBody ? s.response.bodyBytes : 0;
    var total = list.fold<int>(0, (sum, s) => sum + memory(s));
    var start = 0;
    while (total > keptBytes && start < list.length - 1) {
      total -= memory(list[start]);
      start++;
    }
    return start == 0 ? list : list.sublist(start);
  }

  final String id;
  final RequestSpec spec;

  /// Set when the tab edits a saved request.
  final String? savedRequestId;

  /// The spec as last saved, for the unsaved-changes dot.
  final RequestSpec? savedSnapshot;
  final RunState run;
  final List<String> warnings;

  /// The last [keptResponses] successful responses, oldest first. In memory only.
  final List<ResponseSnapshot> responses;

  bool get isQuick => savedRequestId == null;

  bool get dirty {
    final snap = savedSnapshot;
    if (snap == null) return false;
    return !spec.sameContentAs(snap);
  }

  bool get isRunning => run is RunInFlight;

  RequestTab copyWith({
    RequestSpec? spec,
    String? savedRequestId,
    RequestSpec? savedSnapshot,
    RunState? run,
    List<String>? warnings,
    List<ResponseSnapshot>? responses,
  }) => RequestTab(
    id: id,
    spec: spec ?? this.spec,
    savedRequestId: savedRequestId ?? this.savedRequestId,
    savedSnapshot: savedSnapshot ?? this.savedSnapshot,
    run: run ?? this.run,
    warnings: warnings ?? this.warnings,
    responses: responses ?? this.responses,
  );
}

class TabsState {
  const TabsState(this.tabs, this.activeId);

  final List<RequestTab> tabs;
  final String? activeId;

  RequestTab? get active {
    for (final t in tabs) {
      if (t.id == activeId) return t;
    }
    return tabs.isEmpty ? null : tabs.first;
  }
}

/// Open tabs, their edits and their sends.
class TabsController extends Notifier<TabsState> {
  TabsController([this._restored = const []]);

  final List<StoredTab> _restored;
  Timer? _persist;

  @override
  TabsState build() {
    ref.onDispose(() => _persist?.cancel());
    if (_restored.isEmpty) {
      final tab = RequestTab(id: newId(), spec: RequestSpec());
      return TabsState([tab], tab.id);
    }
    final tabs = [
      for (final s in _restored)
        RequestTab(
          id: s.id,
          spec: s.spec,
          savedRequestId: s.savedRequestId,
          savedSnapshot: s.savedRequestId == null ? null : s.spec,
        ),
    ];
    final active = _restored.where((s) => s.active).map((s) => s.id).firstOrNull ?? tabs.first.id;
    return TabsState(tabs, active);
  }

  void _set(TabsState next, {bool persist = true}) {
    final before = state.tabs;
    state = next;
    _holdBodies(before, next.tabs);
    if (persist) {
      _persist?.cancel();
      _persist = Timer(const Duration(milliseconds: 400), _save);
    }
  }

  /// Tells [BodyFiles] which spilled response files each tab still holds.
  void _holdBodies(List<RequestTab> before, List<RequestTab> after) {
    final files = ref.read(bodyFilesProvider);
    final ids = {for (final t in after) t.id};
    for (final t in before) {
      if (!ids.contains(t.id)) files.release('tab:${t.id}');
    }
    for (final t in after) {
      final run = t.run;
      files.hold('tab:${t.id}', [
        if (run case RunDone(outcome: ExecutionSuccess(:final response))) response,
        for (final r in t.responses) r.response,
      ]);
    }
  }

  Future<void> _save() => ref.read(tabsRepositoryProvider).save([
    for (final t in state.tabs) StoredTab(t.id, t.spec, t.savedRequestId, active: t.id == state.activeId),
  ]);

  /// Saves tabs now (on quit).
  Future<void> flush() async {
    _persist?.cancel();
    await _save();
  }

  RequestTab? tab(String id) => state.tabs.where((t) => t.id == id).firstOrNull;

  /// Opens a new quick-request tab and returns its id.
  String newTab([RequestSpec? spec]) {
    final tab = RequestTab(id: newId(), spec: spec ?? RequestSpec());
    final active = state.tabs.indexWhere((t) => t.id == state.activeId);
    final tabs = [...state.tabs]..insert(active < 0 ? state.tabs.length : active + 1, tab);
    _set(TabsState(tabs, tab.id));
    return tab.id;
  }

  /// Opens a saved request, focusing its tab if already open (unless
  /// [newTab] asks for a second tab).
  void openSaved(RequestSpec spec, {bool newTab = false}) {
    final existing = state.tabs.where((t) => t.savedRequestId == spec.id).firstOrNull;
    if (existing != null && !newTab) {
      select(existing.id);
      return;
    }
    final tab = RequestTab(id: newId(), spec: spec, savedRequestId: spec.id, savedSnapshot: spec);
    _set(TabsState([...state.tabs, tab], tab.id));
  }

  void select(String id) => _set(TabsState(state.tabs, id));

  void close(String id) {
    final index = state.tabs.indexWhere((t) => t.id == id);
    if (index < 0) return;
    final closing = state.tabs[index];
    if (closing.run case RunInFlight(:final cancel)) cancel.cancel();
    final tabs = [...state.tabs]..removeAt(index);
    if (tabs.isEmpty) {
      final fresh = RequestTab(id: newId(), spec: RequestSpec());
      _set(TabsState([fresh], fresh.id));
      return;
    }
    final activeId = state.activeId == id ? tabs[index.clamp(0, tabs.length - 1)].id : state.activeId;
    _set(TabsState(tabs, activeId));
  }

  void _replace(String id, RequestTab Function(RequestTab) update, {bool persist = true}) {
    _set(TabsState([for (final t in state.tabs) t.id == id ? update(t) : t], state.activeId), persist: persist);
  }

  void updateSpec(String id, RequestSpec Function(RequestSpec) update) =>
      _replace(id, (t) => t.copyWith(spec: update(t.spec)));

  /// Replaces the whole spec (cURL paste), keeping the tab's identity, name
  /// and saved link. Returns the previous spec for undo.
  RequestSpec? replaceSpec(String id, RequestSpec next) {
    final t = tab(id);
    if (t == null) return null;
    final previous = t.spec;
    _replace(
      id,
      (t) => t.copyWith(
        spec: next.copyWith(
          id: previous.id,
          name: previous.name,
          collectionId: previous.collectionId,
          createdAt: previous.createdAt,
        ),
      ),
    );
    return previous;
  }

  /// Tabs of saved requests that were deleted become quick requests, so
  /// nothing typed in them is lost.
  void detachSaved(Set<String> requestIds) {
    if (!state.tabs.any((t) => requestIds.contains(t.savedRequestId))) return;
    _set(
      TabsState([
        for (final t in state.tabs)
          requestIds.contains(t.savedRequestId)
              ? RequestTab(id: t.id, spec: t.spec, run: t.run, warnings: t.warnings)
              : t,
      ], state.activeId),
    );
  }

  /// Links quick tabs back to a restored request (undo of a delete).
  void reattach(RequestSpec stored) {
    if (!state.tabs.any((t) => t.isQuick && t.spec.id == stored.id)) return;
    _set(
      TabsState([
        for (final t in state.tabs)
          t.isQuick && t.spec.id == stored.id ? t.copyWith(savedRequestId: stored.id, savedSnapshot: stored) : t,
      ], state.activeId),
    );
  }

  /// A saved request changed outside its tab (rename, move, tags): carry the
  /// change into an open tab, keeping that tab's unsaved edits.
  void syncSaved(RequestSpec stored) {
    if (!state.tabs.any((t) => t.savedRequestId == stored.id)) return;
    _set(
      TabsState([
        for (final t in state.tabs)
          if (t.savedRequestId == stored.id)
            t.copyWith(
              spec: t.spec.copyWith(
                name: stored.name,
                collectionId: stored.collectionId,
                clearCollection: stored.collectionId == null,
                tags: stored.tags,
                favorite: stored.favorite,
              ),
              savedSnapshot: (t.savedSnapshot ?? stored).copyWith(
                name: stored.name,
                collectionId: stored.collectionId,
                clearCollection: stored.collectionId == null,
                tags: stored.tags,
                favorite: stored.favorite,
              ),
            )
          else
            t,
      ], state.activeId),
    );
  }

  /// Marks [id] as saved as [stored].
  void markSaved(String id, RequestSpec stored) =>
      _replace(id, (t) => t.copyWith(spec: stored, savedRequestId: stored.id, savedSnapshot: stored));

  /// Builds and sends the tab's request; records history.
  Future<void> send(String id) async {
    final t = tab(id);
    if (t == null || t.isRunning) return;
    final spec = t.spec;
    final startedAt = DateTime.now();
    final builder = RequestBuilder(defaults: ref.read(defaultSettingsProvider));
    final ResolvedRequest resolved;
    try {
      final inherited = await ref.read(workspaceRepositoryProvider).inheritedAuth(spec.collectionId);
      resolved = builder.resolve(spec, ref.read(variableChainProvider(spec.collectionId)), inheritedAuth: inherited);
    } on RequestBuildException catch (e) {
      _replace(
        id,
        (t) => t.copyWith(
          run: RunDone(ExecutionFailure(e.error, startedAt: startedAt, elapsed: Duration.zero), null),
          warnings: const [],
        ),
        persist: false,
      );
      return;
    }
    final cancel = CancelToken();
    _replace(id, (t) => t.copyWith(run: RunInFlight(cancel, startedAt), warnings: resolved.warnings), persist: false);
    final outcome = await ref.read(executorProvider).execute(resolved, cancel: cancel);
    if (!ref.mounted) return;
    if (tab(id) != null) {
      _replace(id, (t) {
        var responses = t.responses;
        if (outcome case ExecutionSuccess(:final response, :final elapsed)) {
          final seq = (responses.lastOrNull?.seq ?? 0) + 1;
          responses = RequestTab.capResponses([
            ...responses.skip(responses.length >= RequestTab.keptResponses ? 1 : 0),
            ResponseSnapshot(seq, DateTime.now(), response, elapsed),
          ]);
        }
        return t.copyWith(run: RunDone(outcome, resolved), responses: responses);
      }, persist: false);
    }
    if (outcome case ExecutionFailure(error: ExecutionError(kind: ExecutionErrorKind.cancelled))) return;
    await ref.read(historyRepositoryProvider).add(spec, outcome, savedRequestId: t.savedRequestId);
    if (outcome case ExecutionSuccess(:final response) when response.statusCode < 400) {
      await _extract(spec, response);
    }
  }

  /// Runs the request's extract rules and saves what they found.
  Future<void> _extract(RequestSpec spec, ResponseData response) async {
    if (!spec.extractors.any((e) => e.active)) return;
    final results = Extractors.apply(
      spec.extractors,
      status: response.statusCode,
      headers: response.headers,
      body: await responseText(response),
    );
    if (results.isEmpty || !ref.mounted) return;
    final env = ref.read(activeEnvironmentProvider);
    final outcome = await ref
        .read(extractionServiceProvider)
        .apply(
          results,
          projectId: ref.read(projectIdProvider),
          environment: env == null ? null : (id: env.environment.id, name: env.environment.name),
        );
    if (ref.mounted) ref.read(extractionEventProvider.notifier).emit(outcome);
  }

  void cancel(String id) {
    if (tab(id)?.run case RunInFlight(:final cancel)) cancel.cancel();
  }
}

/// Overridden in `main` with restored tabs.
final tabsProvider = NotifierProvider<TabsController, TabsState>(TabsController.new);

final activeTabProvider = Provider<RequestTab?>((ref) => ref.watch(tabsProvider).active);
