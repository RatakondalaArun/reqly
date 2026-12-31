import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../response/response_view.dart';

/// Left panel: saved requests or history.
class Sidebar extends ConsumerWidget {
  const Sidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final view = ref.watch(sidebarViewProvider);
    return Container(
      width: RqSize.sidebar,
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
              SidebarView.collections => const _CollectionsView(),
              SidebarView.history => const _HistoryView(),
            },
          ),
        ],
      ),
    );
  }
}

class _CollectionsView extends ConsumerStatefulWidget {
  const _CollectionsView();

  @override
  ConsumerState<_CollectionsView> createState() => _CollectionsViewState();
}

class _CollectionsViewState extends ConsumerState<_CollectionsView> {
  final Set<String> _collapsed = {};

  Future<void> _newFolder() async {
    final name = await _prompt(context, 'New folder', 'Folder name');
    if (name == null) return;
    await ref.read(workspaceRepositoryProvider).createFolder(ref.read(projectIdProvider), name);
  }

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final tree = ref.watch(workspaceTreeProvider);
    final active = ref.watch(activeTabProvider);
    return tree.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(RqSpace.l),
        child: Text('Could not load: $e', style: t.caption),
      ),
      data: (tree) {
        final rows = <Widget>[];
        void addRequests(List<Request> requests, int depth) {
          for (final r in requests) {
            rows.add(
              RqTreeRow(
                key: ValueKey(r.id),
                label: r.name,
                method: r.method,
                depth: depth,
                selected: active?.savedRequestId == r.id,
                onTap: () => ref.read(tabsProvider.notifier).openSaved(WorkspaceRepository.specOf(r)),
                trailing: _RowMenu(
                  onRename: () async {
                    final name = await _prompt(context, 'Rename request', 'Name', initial: r.name);
                    if (name != null) await ref.read(workspaceRepositoryProvider).renameRequest(r.id, name);
                  },
                  onDelete: () => ref.read(workspaceRepositoryProvider).deleteRequest(r.id),
                ),
              ),
            );
          }
        }

        void addFolders(List<FolderNode> folders, int depth) {
          for (final f in folders) {
            final open = !_collapsed.contains(f.collection.id);
            void toggle() =>
                setState(() => open ? _collapsed.add(f.collection.id) : _collapsed.remove(f.collection.id));
            rows.add(
              RqTreeRow(
                key: ValueKey(f.collection.id),
                label: f.collection.name,
                icon: open ? Icons.folder_open_outlined : Icons.folder_outlined,
                depth: depth,
                expanded: open,
                onToggle: toggle,
                trailing: _RowMenu(
                  onRename: () async {
                    final name = await _prompt(context, 'Rename folder', 'Name', initial: f.collection.name);
                    if (name != null) await ref.read(workspaceRepositoryProvider).renameFolder(f.collection.id, name);
                  },
                  onDelete: () async {
                    final count = f.requests.length;
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => RqDialog(
                        title: 'Delete "${f.collection.name}"?',
                        width: 400,
                        actions: [
                          RqButton(
                            label: 'Cancel',
                            variant: RqButtonVariant.ghost,
                            onPressed: () => Navigator.pop(context, false),
                          ),
                          RqButton(
                            label: 'Delete',
                            variant: RqButtonVariant.danger,
                            onPressed: () => Navigator.pop(context, true),
                          ),
                        ],
                        child: Text(
                          'The folder, its subfolders and $count saved request${count == 1 ? '' : 's'} in it are removed.',
                          style: RqText.of(context).body,
                        ),
                      ),
                    );
                    if (ok ?? false) await ref.read(workspaceRepositoryProvider).deleteFolder(f.collection.id);
                  },
                  deleteLabel: 'Delete folder and its requests',
                ),
              ),
            );
            if (open) {
              addFolders(f.folders, depth + 1);
              addRequests(f.requests, depth + 1);
            }
          }
        }

        addFolders(tree.folders, 0);
        addRequests(tree.rootRequests, 0);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.xs, RqSpace.s, RqSpace.xs),
              child: RqSectionLabel(
                'My workspace',
                trailing: RqIconButton(
                  icon: Icons.create_new_folder_outlined,
                  tooltip: 'New folder',
                  size: 24,
                  onPressed: _newFolder,
                ),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? const RqEmptyState(
                      title: 'No saved requests',
                      message: 'Send a quick request, then press ⌘S to keep it here.',
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: RqSpace.l),
                      children: rows,
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _RowMenu extends StatelessWidget {
  const _RowMenu({required this.onRename, required this.onDelete, this.deleteLabel = 'Delete'});

  final VoidCallback onRename;
  final VoidCallback onDelete;
  final String deleteLabel;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    return PopupMenuButton<int>(
      tooltip: 'More',
      padding: EdgeInsets.zero,
      iconSize: 15,
      icon: Icon(Icons.more_horiz, size: 15, color: c.muted),
      constraints: const BoxConstraints(minWidth: 160),
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(22, 22)),
        maximumSize: WidgetStatePropertyAll(Size(22, 22)),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      onSelected: (v) => v == 0 ? onRename() : onDelete(),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 0, height: 32, child: Text('Rename')),
        PopupMenuItem(
          value: 1,
          height: 32,
          child: Text(deleteLabel, style: TextStyle(color: c.danger)),
        ),
      ],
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

Future<String?> _prompt(BuildContext context, String title, String hint, {String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.pop(context, v);
      }

      return RqDialog(
        title: title,
        width: 380,
        actions: [
          RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.pop(context)),
          RqButton(label: 'OK', variant: RqButtonVariant.primary, onPressed: submit),
        ],
        child: RqTextField(controller: controller, hint: hint, autofocus: true, onSubmitted: (_) => submit()),
      );
    },
  ).whenComplete(controller.dispose);
}
