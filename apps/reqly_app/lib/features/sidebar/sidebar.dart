import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../import_export/import_dialog.dart';
import '../request/request_editor.dart';
import '../response/response_view.dart';
import '../shell/shortcut_map.dart';
import 'collections_view.dart';
import 'sidebar_search.dart';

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
          Padding(
            padding: const EdgeInsets.fromLTRB(RqSpace.m, 0, RqSpace.m, RqSpace.s),
            child: _SearchField(history: view == SidebarView.history),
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

/// One search field for both views. ⌘F focuses it, Down moves into the
/// results, Esc clears it (and leaves it when already empty).
class _SearchField extends ConsumerStatefulWidget {
  const _SearchField({required this.history});

  final bool history;

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  late final _controller = TextEditingController(text: ref.read(sidebarQueryProvider));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (_controller.text.isEmpty) {
        urlFocusNode.requestFocus();
      } else {
        ref.read(sidebarQueryProvider.notifier).clear();
      }
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (widget.history) {
        node.nextFocus();
      } else {
        collectionsTreeFocusNode.requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final query = ref.watch(sidebarQueryProvider);
    if (_controller.text != query) _controller.text = query;
    final label = widget.history ? 'Search history' : 'Search requests';
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: RqTextField(
        controller: _controller,
        focusNode: sidebarSearchFocusNode,
        hint: label,
        semanticLabel: label,
        height: RqSize.controlCompact,
        prefix: Icon(Icons.search, size: 14, color: c.faint),
        suffix: query.isEmpty
            ? ExcludeSemantics(child: RqKbd(keys('⌘F')))
            : RqIconButton(
                icon: Icons.close,
                tooltip: 'Clear search',
                size: 20,
                onPressed: ref.read(sidebarQueryProvider.notifier).clear,
              ),
        onChanged: ref.read(sidebarQueryProvider.notifier).set,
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
    final words = searchWords(ref.watch(sidebarQueryProvider));
    return history.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Text('Could not load history: $e', style: t.caption),
      data: (all) {
        if (all.isEmpty) {
          return const RqEmptyState(title: 'No history yet', message: 'Every request you send appears here.');
        }
        final entries = [
          for (final e in all)
            if (matchesWords(words, [e.method, e.url, e.status?.toString() ?? e.errorKind ?? 'error'])) e,
        ];
        if (entries.isEmpty) {
          return RqEmptyState(
            title: 'Nothing in history matches “${words.join(' ')}”',
            message: 'URLs, methods and status codes are searched.',
            actions: [
              RqButton(
                label: 'Clear search',
                size: RqButtonSize.compact,
                onPressed: ref.read(sidebarQueryProvider.notifier).clear,
              ),
            ],
          );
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
          rows.add(_HistoryRow(entry: e, time: when, highlight: words));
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
                        'This removes ${all.length} entries. Saved requests are not affected.',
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
  const _HistoryRow({required this.entry, required this.time, this.highlight = const []});

  final HistoryEntry entry;
  final DateTime time;
  final List<String> highlight;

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
                      child: RqHighlightText(
                        path.isEmpty ? '(no URL)' : path,
                        words: widget.highlight,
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
                    // Gives way first in a narrow sidebar.
                    Expanded(
                      child: Text(
                        '${formatDuration(Duration(milliseconds: e.durationMs))}${e.sizeBytes == null ? '' : ' · ${formatBytes(e.sizeBytes!)}'}',
                        style: t.codeSmall.copyWith(fontSize: 11, color: c.faint),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: RqSpace.s),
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
