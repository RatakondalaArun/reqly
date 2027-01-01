import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../import_export/import_dialog.dart';
import '../response/response_view.dart';
import 'collections_view.dart';

/// Left panel: saved requests or history. Its width comes from the parent.
class Sidebar extends ConsumerWidget {
  const Sidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final view = ref.watch(sidebarViewProvider);
    return Container(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(RqSpace.m),
            child: Row(
              children: [
                Expanded(
                  child: RqSegmented<SidebarView>(
                    semanticLabel: 'Sidebar view',
                    expand: true,
                    segments: const [
                      RqSegment(SidebarView.collections, 'Collections', icon: Icons.folder_outlined),
                      RqSegment(SidebarView.history, 'History', icon: Icons.history),
                    ],
                    value: view,
                    onChanged: ref.read(sidebarViewProvider.notifier).set,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (view) {
              SidebarView.collections => const CollectionsView(),
              SidebarView.history => const _HistoryView(),
            },
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: RqSpace.xs),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                RqButton(
                  label: 'Import',
                  icon: Icons.download_outlined,
                  variant: RqButtonVariant.ghost,
                  size: RqButtonSize.compact,
                  onPressed: () => showImportDialog(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryView extends ConsumerWidget {
  const _HistoryView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final history = ref.watch(historyProvider);
    return history.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Text('Could not load history: $e', style: t.caption),
      data: (entries) {
        if (entries.isEmpty) {
          return const RqEmptyState(title: 'No history yet', message: 'Every request you send appears here.');
        }
        String? lastDay;
        final rows = <Widget>[];
        for (final e in entries) {
          final when = DateTime.fromMillisecondsSinceEpoch(e.createdAt).toLocal();
          final day = _dayLabel(when);
          if (day != lastDay) {
            lastDay = day;
            rows.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.m, RqSpace.l, RqSpace.xs),
                child: Text(day.toUpperCase(), style: t.label),
              ),
            );
          }
          rows.add(_HistoryRow(entry: e, time: when));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: ListView(children: rows)),
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              padding: const EdgeInsets.all(RqSpace.s),
              child: RqButton(
                label: 'Clear history',
                variant: RqButtonVariant.ghost,
                size: RqButtonSize.compact,
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (context) => RqDialog(
                      title: 'Clear history?',
                      actions: [
                        RqButton(
                          label: 'Cancel',
                          variant: RqButtonVariant.ghost,
                          onPressed: () => Navigator.pop(context, false),
                        ),
                        RqButton(
                          label: 'Clear',
                          variant: RqButtonVariant.danger,
                          onPressed: () => Navigator.pop(context, true),
                        ),
                      ],
                      child: Text(
                        'This removes ${entries.length} entries. Saved requests are not affected.',
                        style: t.body,
                      ),
                    ),
                  );
                  if (ok ?? false) await ref.read(historyRepositoryProvider).clear();
                },
              ),
            ),
          ],
        );
      },
    );
  }

  static String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }
}

class _HistoryRow extends ConsumerStatefulWidget {
  const _HistoryRow({required this.entry, required this.time});

  final HistoryEntry entry;
  final DateTime time;

  @override
  ConsumerState<_HistoryRow> createState() => _HistoryRowState();
}

class _HistoryRowState extends ConsumerState<_HistoryRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final e = widget.entry;
    final path = e.url.replaceFirst(RegExp(r'^[a-zA-Z]+://'), '');
    return Semantics(
      button: true,
      label: '${e.method} $path, ${e.status ?? e.errorKind}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () {
            final spec = HistoryRepository.specOf(e);
            ref.read(tabsProvider.notifier).newTab(spec.copyWith(id: newId(), origin: RequestOrigin.history));
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: RqSpace.xs + 1),
            decoration: BoxDecoration(
              color: _hover ? c.text.withValues(alpha: 0.05) : Colors.transparent,
              borderRadius: RqRadius.mAll,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    RqMethodBadge(e.method, width: 40, fontSize: 10.5),
                    Expanded(
                      child: Text(
                        path.isEmpty ? '(no URL)' : path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.code.copyWith(fontSize: 11.5, color: c.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const SizedBox(width: 40),
                    Text(
                      e.status?.toString() ?? (e.errorKind ?? 'error'),
                      style: t.codeSmall.copyWith(
                        color: e.status == null ? c.danger : c.status(e.status!),
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(width: RqSpace.s),
                    Text(
                      '${formatDuration(Duration(milliseconds: e.durationMs))}${e.sizeBytes == null ? '' : ' · ${formatBytes(e.sizeBytes!)}'}',
                      style: t.codeSmall.copyWith(fontSize: 11, color: c.faint),
                    ),
                    const Spacer(),
                    Text(
                      '${widget.time.hour.toString().padLeft(2, '0')}:${widget.time.minute.toString().padLeft(2, '0')}',
                      style: t.codeSmall.copyWith(fontSize: 11, color: c.faint),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
