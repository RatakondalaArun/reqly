import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../state/providers.dart';
import '../chaining/extraction.dart';
import '../response/response_view.dart';
import '../settings/settings_page.dart' show PrefField;
import '../shell/app_title_bar.dart';
import 'runner_controller.dart';

/// Opens the runner for a folder, or for the whole active project.
void openRunner(BuildContext context, {String? folderId, String? projectId}) =>
    context.go(Uri(path: '/runner', queryParameters: {'folder': ?folderId, 'project': ?projectId}).toString());

/// The Runner screen: setup on the left, results on the right.
class RunnerPage extends ConsumerStatefulWidget {
  const RunnerPage({super.key, required this.target});

  final RunTarget target;

  @override
  ConsumerState<RunnerPage> createState() => _RunnerPageState();
}

class _RunnerPageState extends ConsumerState<RunnerPage> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final state = ref.watch(runnerProvider(widget.target));
    final tree = ref.watch(workspaceTreeProvider).value;
    final projects = ref.watch(projectsProvider).value ?? const [];
    final folder = tree?.flatFolders.where((f) => f.$1.id == widget.target.folderId).firstOrNull?.$1;
    final title = widget.target.folderId != null
        ? folder?.name ?? 'Folder'
        : projects.where((p) => p.project.id == widget.target.projectId).firstOrNull?.project.name ?? 'Project';
    final all = tree == null ? const <Request>[] : widget.target.requestsIn(tree);
    final planned = state.config.plan(all);
    final selected = _selected != null && _selected! < state.rows.length ? state.rows[_selected!] : null;

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => context.go('/')},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              AppTitleBar(
                children: [
                  RqIconButton(icon: Icons.arrow_back, tooltip: 'Back (Esc)', onPressed: () => context.go('/')),
                  const SizedBox(width: RqSpace.s),
                  Text('Run · $title', style: t.bodyStrong),
                  const SizedBox(width: RqSpace.m),
                  Text('${planned.length} request${planned.length == 1 ? '' : 's'}', style: t.caption),
                ],
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 320,
                      decoration: BoxDecoration(
                        color: c.panel,
                        border: Border(right: BorderSide(color: c.line)),
                      ),
                      child: _Setup(target: widget.target, requests: all, planned: planned.length),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RqStatBar(
                            passed: state.passed,
                            failed: state.failed,
                            total: formatDuration(state.total),
                            note: switch (state.phase) {
                              RunPhase.idle => 'Not run yet',
                              RunPhase.running || RunPhase.cancelling =>
                                '${state.rows.length} of ${state.planned}'
                                    '${state.phase == RunPhase.cancelling ? ' · stopping after this request' : ''}',
                              RunPhase.finished => 'Finished · ${state.environmentName}',
                              RunPhase.cancelled => 'Cancelled · ${state.rows.length} of ${state.planned} ran',
                              RunPhase.stopped => 'Stopped at the first failure',
                            },
                            progress: state.planned == 0 || state.phase == RunPhase.idle
                                ? null
                                : state.rows.length / state.planned,
                            trailing: [
                              RqButton(
                                label: 'Copy JSON',
                                icon: Icons.copy,
                                size: RqButtonSize.compact,
                                variant: RqButtonVariant.ghost,
                                onPressed: state.rows.isEmpty
                                    ? null
                                    : () {
                                        Clipboard.setData(ClipboardData(text: state.toJson()));
                                        RqToaster.of(
                                          context,
                                        ).show('Results copied', duration: const Duration(seconds: 2));
                                      },
                              ),
                            ],
                          ),
                          Expanded(
                            child: state.rows.isEmpty
                                ? RqEmptyState(
                                    icon: Icons.play_circle_outline,
                                    title: state.busy ? 'Running…' : 'Run the requests in order',
                                    message:
                                        'Each request goes through the normal send pipeline. A value one request '
                                        'extracts is used by the next.',
                                  )
                                : selected == null
                                ? _Results(rows: state.rows, selected: _selected, onSelect: _select)
                                : RqSplitPane(
                                    axis: Axis.vertical,
                                    initialFraction: 0.45,
                                    minFirst: 120,
                                    minSecond: 160,
                                    first: _Results(rows: state.rows, selected: _selected, onSelect: _select),
                                    second: _RowDetail(key: ValueKey(_selected), row: selected),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _select(int i) => setState(() => _selected = _selected == i ? null : i);
}

class _Setup extends ConsumerWidget {
  const _Setup({required this.target, required this.requests, required this.planned});

  final RunTarget target;
  final List<Request> requests;
  final int planned;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final state = ref.watch(runnerProvider(target));
    final runner = ref.read(runnerProvider(target).notifier);
    final config = state.config;
    final envs = ref.watch(environmentsProvider).value ?? const [];
    final activeId = ref.watch(activeEnvironmentIdProvider);
    final envId = config.useActiveEnvironment ? activeId : config.environmentId;
    final envName = envs.where((e) => e.environment.id == envId).firstOrNull?.environment.name ?? 'No environment';
    final byId = {for (final r in requests) r.id: r};
    final ordered = [
      for (final id in config.order ?? const <String>[])
        if (byId[id] case final r?) r,
      ...requests.where((r) => !(config.order ?? const []).contains(r.id)),
    ];
    final busy = state.busy;

    Widget labelled(String label, Widget child) => Padding(
      padding: const EdgeInsets.symmetric(vertical: RqSpace.xs),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.body)),
          child,
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.l, RqSpace.l, RqSpace.s),
          child: RqSectionLabel('Requests', trailing: Text('$planned of ${requests.length}', style: t.caption)),
        ),
        Expanded(
          child: requests.isEmpty
              ? Center(child: Text('No requests here yet.', style: t.caption))
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  itemCount: ordered.length,
                  onReorderItem: busy
                      ? (_, _) {}
                      : (from, to) {
                          final ids = ordered.map((r) => r.id).toList();
                          final id = ids.removeAt(from);
                          ids.insert(to, id);
                          runner.configure((cfg) => cfg.copyWith(order: ids));
                        },
                  itemBuilder: (context, i) {
                    final r = ordered[i];
                    final on = !config.skipped.contains(r.id);
                    return Container(
                      key: ValueKey(r.id),
                      height: 34,
                      padding: const EdgeInsets.only(left: RqSpace.s, right: RqSpace.s),
                      child: Row(
                        children: [
                          Checkbox(
                            value: on,
                            visualDensity: VisualDensity.compact,
                            semanticLabel: 'Run ${r.name}',
                            onChanged: busy
                                ? null
                                : (v) => runner.configure(
                                    (cfg) => cfg.copyWith(
                                      skipped: v ?? false ? ({...cfg.skipped}..remove(r.id)) : {...cfg.skipped, r.id},
                                    ),
                                  ),
                          ),
                          RqMethodBadge(r.method),
                          const SizedBox(width: RqSpace.s),
                          Expanded(
                            child: Text(
                              r.name,
                              style: t.body.copyWith(color: on ? null : c.faint),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            enabled: !busy,
                            child: Tooltip(
                              message: 'Drag to reorder for this run',
                              child: Icon(Icons.drag_indicator, size: 16, color: c.faint),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(RqSpace.l),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              labelled(
                'Environment',
                Builder(
                  builder: (context) => RqButton(
                    label: config.useActiveEnvironment && envId != null ? '$envName (active)' : envName,
                    icon: Icons.expand_more,
                    size: RqButtonSize.compact,
                    variant: RqButtonVariant.ghost,
                    onPressed: busy
                        ? null
                        : () {
                            final box = context.findRenderObject()! as RenderBox;
                            showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 2)), [
                              RqMenuItem(
                                'Active environment',
                                () => runner.configure((cfg) => cfg.copyWith(useActiveEnvironment: true)),
                                checked: config.useActiveEnvironment,
                              ),
                              RqMenuItem(
                                'No environment',
                                () => runner.configure(
                                  (cfg) => cfg.copyWith(useActiveEnvironment: false, clearEnvironment: true),
                                ),
                                checked: !config.useActiveEnvironment && config.environmentId == null,
                              ),
                              for (final e in envs)
                                RqMenuItem(
                                  e.environment.name,
                                  () => runner.configure(
                                    (cfg) => cfg.copyWith(useActiveEnvironment: false, environmentId: e.environment.id),
                                  ),
                                  checked: !config.useActiveEnvironment && config.environmentId == e.environment.id,
                                ),
                            ]);
                          },
                  ),
                ),
              ),
              labelled(
                'Iterations',
                PrefField(
                  label: 'Iterations',
                  value: '${config.iterations}',
                  width: 70,
                  digits: true,
                  onCommit: (v) {
                    if (int.tryParse(v) case final n?) runner.configure((cfg) => cfg.copyWith(iterations: n));
                  },
                ),
              ),
              labelled(
                'Delay between requests, ms',
                PrefField(
                  label: 'Delay in milliseconds',
                  value: '${config.delayMs}',
                  width: 70,
                  digits: true,
                  onCommit: (v) {
                    if (int.tryParse(v) case final n?) runner.configure((cfg) => cfg.copyWith(delayMs: n));
                  },
                ),
              ),
              labelled(
                'Stop on first failure',
                RqSwitch(
                  label: 'Stop on first failure',
                  value: config.stopOnFailure,
                  onChanged: busy ? null : (v) => runner.configure((cfg) => cfg.copyWith(stopOnFailure: v)),
                ),
              ),
              labelled(
                '4xx/5xx count as passed',
                RqSwitch(
                  label: '4xx/5xx count as passed',
                  value: config.errorsPass,
                  onChanged: busy ? null : (v) => runner.configure((cfg) => cfg.copyWith(errorsPass: v)),
                ),
              ),
              const SizedBox(height: RqSpace.m),
              if (busy)
                RqButton(
                  label: state.phase == RunPhase.cancelling ? 'Stopping…' : 'Cancel',
                  icon: Icons.stop,
                  variant: RqButtonVariant.secondary,
                  onPressed: state.phase == RunPhase.cancelling ? null : runner.cancel,
                )
              else
                RqButton(
                  label: state.phase == RunPhase.idle ? 'Run' : 'Run again',
                  icon: Icons.play_arrow,
                  variant: RqButtonVariant.primary,
                  onPressed: planned == 0 ? null : runner.run,
                ),
              const SizedBox(height: RqSpace.m),
              Text(
                'Pass and fail come from status codes. Scripts are never run. Runs are not saved to history.',
                style: t.caption.copyWith(color: c.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.rows, required this.selected, required this.onSelect});

  final List<RunRow> rows;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final iterations = rows.map((r) => r.iteration).toSet().length > 1;
    return ListView.builder(
      itemCount: rows.length,
      itemExtent: 36,
      itemBuilder: (context, i) {
        final r = rows[i];
        final status = r.response?.statusCode;
        final note = [
          if (r.set.isNotEmpty) 'set ${r.set.join(', ')}',
          if (r.missed.isNotEmpty) '${r.missed.length} rule${r.missed.length == 1 ? '' : 's'} found nothing',
          if (r.error != null && r.response != null) r.error!,
        ].join(' · ');
        return Material(
          color: i == selected ? c.accentSoft : Colors.transparent,
          child: InkWell(
            onTap: () => onSelect(i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                children: [
                  Icon(
                    r.passed ? Icons.check_circle : Icons.cancel,
                    size: 15,
                    color: r.passed ? c.success : c.danger,
                    semanticLabel: r.passed ? 'Passed' : 'Failed',
                  ),
                  const SizedBox(width: RqSpace.m),
                  if (iterations) SizedBox(width: 30, child: Text('#${r.iteration}', style: t.caption)),
                  RqMethodBadge(r.method),
                  const SizedBox(width: RqSpace.s),
                  SizedBox(
                    width: 180,
                    child: Text(r.name, style: t.body, overflow: TextOverflow.ellipsis),
                  ),
                  SizedBox(
                    width: 64,
                    child: status == null
                        ? Text('—', style: t.caption)
                        : Text(
                            '$status',
                            style: t.code.copyWith(
                              fontSize: 12,
                              color: status >= 400 ? c.danger : c.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                  SizedBox(
                    width: 70,
                    child: Text(r.elapsed == null ? '' : formatDuration(r.elapsed!), style: t.caption),
                  ),
                  SizedBox(
                    width: 70,
                    child: Text(r.response == null ? '' : formatBytes(r.response!.bodyBytes), style: t.caption),
                  ),
                  Expanded(
                    child: Text(
                      r.response == null ? r.error ?? '' : note,
                      style: t.caption.copyWith(
                        color: r.response == null || r.missed.isNotEmpty || r.error != null ? c.warning : c.muted,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _DetailPart { body, headers, request }

final _sensitive = RegExp('authorization|cookie|token|secret|password|api[-_]?key', caseSensitive: false);

/// The selected row's response, read-only.
class _RowDetail extends StatefulWidget {
  const _RowDetail({super.key, required this.row});

  final RunRow row;

  @override
  State<_RowDetail> createState() => _RowDetailState();
}

class _RowDetailState extends State<_RowDetail> {
  _DetailPart _part = _DetailPart.body;
  String? _body;

  @override
  void initState() {
    super.initState();
    if (widget.row.response case final r?) {
      responseText(r, maxBytes: 2 * 1024 * 1024).then((text) {
        if (!mounted) return;
        setState(() => _body = canonicalJson(text ?? '') ?? text ?? '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final r = widget.row;
    final response = r.response;
    final resolved = r.resolved;
    Widget headers(List<(String, String)> list) => ListView(
      padding: const EdgeInsets.all(RqSpace.l),
      children: [
        for (final (k, v) in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 220,
                  child: SelectableText(k, style: t.code.copyWith(color: c.muted)),
                ),
                Expanded(child: SelectableText(v, style: t.code)),
              ],
            ),
          ),
      ],
    );
    return ColoredBox(
      color: c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RqUnderlineTabs<_DetailPart>(
            tabs: [
              const RqSegment(_DetailPart.body, 'Body'),
              RqSegment(_DetailPart.headers, 'Headers', badge: response == null ? null : '${response.headers.length}'),
              const RqSegment(_DetailPart.request, 'Request'),
            ],
            value: _part,
            onChanged: (p) => setState(() => _part = p),
          ),
          Expanded(
            child: switch (_part) {
              _DetailPart.body when response == null => Center(child: Text(r.error ?? 'No response', style: t.caption)),
              _DetailPart.body when !r.bodyKept => Center(
                child: Padding(
                  padding: const EdgeInsets.all(RqSpace.xl),
                  child: Text(
                    'The body of this row was not kept: the runner keeps bodies for the last '
                    '${RunnerController.keptBodies} rows and for failed rows. Status, headers and size are still here.',
                    style: t.caption,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              _DetailPart.body when _body == null => const Center(child: LinearProgressIndicator(minHeight: 2)),
              _DetailPart.body => RqCodeView(
                text: _body!,
                language: _body!.trimLeft().startsWith('{') || _body!.trimLeft().startsWith('[')
                    ? RqCodeLanguage.json
                    : RqCodeLanguage.plain,
              ),
              _DetailPart.headers => headers(response?.headers ?? const []),
              _DetailPart.request => ListView(
                padding: const EdgeInsets.all(RqSpace.l),
                children: [
                  SelectableText('${r.method} ${r.url ?? ''}', style: t.code),
                  const SizedBox(height: RqSpace.m),
                  for (final (k, v) in resolved?.headers ?? const <(String, String)>[])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 220,
                            child: Text(k, style: t.code.copyWith(color: c.muted)),
                          ),
                          Expanded(
                            child: Text(
                              // Credentials are shown masked.
                              _sensitive.hasMatch(k) ? maskSecret(v) : v,
                              style: t.code,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }
}
