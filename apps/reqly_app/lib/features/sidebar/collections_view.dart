import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../codegen/codegen_dialog.dart';
import '../import_export/export_dialog.dart';
import '../runner/runner_page.dart';
import '../shell/shortcut_map.dart';
import '../variables/folder_settings_dialog.dart';
import '../workspace/workspace_actions.dart';
import 'project_switcher.dart';
import 'sidebar_search.dart';

/// One visible row of the tree.
sealed class _Entry {
  const _Entry(this.depth, this.parentId);

  final int depth;

  /// The folder holding this row; null at the project root.
  final String? parentId;

  String get key;
}

class _FolderEntry extends _Entry {
  const _FolderEntry(this.node, super.depth, super.parentId);

  final FolderNode node;

  @override
  String get key => 'f:${node.collection.id}';
}

class _RequestEntry extends _Entry {
  const _RequestEntry(this.row, super.depth, super.parentId);

  final Request row;

  @override
  String get key => 'r:${row.id}';
}

/// What is being dragged.
class _Drag {
  const _Drag.folder(this.id) : isFolder = true;
  const _Drag.request(this.id) : isFolder = false;

  final bool isFolder;
  final String id;
}

enum _Zone { before, after, into }

/// Folders and saved requests of the active project.
class CollectionsView extends ConsumerStatefulWidget {
  const CollectionsView({super.key});

  @override
  ConsumerState<CollectionsView> createState() => _CollectionsViewState();
}

class _CollectionsViewState extends ConsumerState<CollectionsView> {
  final Set<String> _collapsed = {};
  FocusNode get _focus => collectionsTreeFocusNode;

  /// The rows shown in the last build, for picking one when the tree gets
  /// focus from the search field.
  List<_Entry> _entries = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (!mounted) return;
    if (_focus.hasFocus && _entries.isNotEmpty && !_entries.any((e) => e.key == _selected)) {
      _selected = (_entries.whereType<_RequestEntry>().firstOrNull ?? _entries.first).key;
    }
    setState(() {});
  }

  String? _selected;
  String? _editing;

  // Drag state: the row under the pointer and where it would drop.
  String? _dropKey;
  _Zone? _dropZone;
  String? _dragging;
  Timer? _expandTimer;

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _expandTimer?.cancel();
    super.dispose();
  }

  // ---- tree helpers ----

  /// The visible rows. A tag [filter] keeps requests with any of its tags. A
  /// search keeps requests whose name, method or URL holds every word, and
  /// every request in a folder whose name holds them all. While either is on,
  /// folders with a match are open and the others are hidden.
  List<_Entry> _flatten(WorkspaceTree tree, Map<String, List<String>> tags, Set<String> filter, List<String> words) {
    final out = <_Entry>[];
    final narrowing = filter.isNotEmpty || words.isNotEmpty;
    bool tagged(Request r) => filter.isEmpty || (tags[r.id] ?? const []).any(filter.contains);
    bool matches(Request r, bool folderHit) =>
        tagged(r) && (folderHit || matchesWords(words, [r.name, r.method, r.url]));
    bool folderHit(FolderNode n) => words.isNotEmpty && matchesWords(words, [n.collection.name]);
    bool hasMatch(FolderNode n, bool inHit) {
      final hit = inHit || folderHit(n);
      return n.requests.any((r) => matches(r, hit)) || n.folders.any((f) => hasMatch(f, hit));
    }

    void walk(List<FolderNode> folders, List<Request> requests, int depth, String? parent, bool inHit) {
      for (final f in folders) {
        final hit = inHit || folderHit(f);
        if (narrowing && !hasMatch(f, inHit)) continue;
        out.add(_FolderEntry(f, depth, parent));
        if (narrowing || !_collapsed.contains(f.collection.id)) {
          walk(f.folders, f.requests, depth + 1, f.collection.id, hit);
        }
      }
      for (final r in requests) {
        if (matches(r, inHit)) out.add(_RequestEntry(r, depth, parent));
      }
    }

    walk(tree.folders, tree.rootRequests, 0, null, false);
    return out;
  }

  static String _summary(List<_Entry> entries) {
    final requests = entries.whereType<_RequestEntry>().toList();
    final folders = {for (final r in requests) r.parentId}..remove(null);
    final n = requests.length;
    return '$n request${n == 1 ? '' : 's'}'
        '${folders.isEmpty ? '' : ' in ${folders.length} folder${folders.length == 1 ? '' : 's'}'}';
  }

  static FolderNode? _findFolder(List<FolderNode> nodes, String id) {
    for (final n in nodes) {
      if (n.collection.id == id) return n;
      final inner = _findFolder(n.folders, id);
      if (inner != null) return inner;
    }
    return null;
  }

  static Set<String> _subtreeIds(FolderNode n) => {n.collection.id, for (final f in n.folders) ..._subtreeIds(f)};

  List<FolderNode> _folderSiblings(WorkspaceTree tree, String? parentId) =>
      parentId == null ? tree.folders : (_findFolder(tree.folders, parentId)?.folders ?? const []);

  List<Request> _requestSiblings(WorkspaceTree tree, String? parentId) =>
      parentId == null ? tree.rootRequests : (_findFolder(tree.folders, parentId)?.requests ?? const []);

  // ---- drag and drop ----

  bool _canDrop(WorkspaceTree tree, _Drag drag, _Entry target, _Zone zone) {
    switch (target) {
      case _RequestEntry(:final row):
        return !drag.isFolder && zone != _Zone.into && row.id != drag.id;
      case _FolderEntry(:final node):
        if (!drag.isFolder) return zone == _Zone.into;
        final dragged = _findFolder(tree.folders, drag.id);
        if (dragged == null) return false;
        final banned = _subtreeIds(dragged);
        // Into: not itself or below. Beside: the new parent must not be inside.
        if (zone == _Zone.into) return !banned.contains(node.collection.id);
        return node.collection.id != drag.id && (target.parentId == null || !banned.contains(target.parentId));
    }
  }

  _Zone _zoneFor(_Drag drag, _Entry target, double dy, double height) {
    final f = dy / height;
    if (target is _RequestEntry) return f < 0.5 ? _Zone.before : _Zone.after;
    if (!drag.isFolder) return _Zone.into;
    if (f < 0.3) return _Zone.before;
    if (f > 0.7) return _Zone.after;
    return _Zone.into;
  }

  void _hover(WorkspaceTree tree, _Drag drag, _Entry target, _Zone zone) {
    final ok = _canDrop(tree, drag, target, zone);
    final key = ok ? target.key : null;
    final z = ok ? zone : null;
    if (key == _dropKey && z == _dropZone) return;
    setState(() {
      _dropKey = key;
      _dropZone = z;
    });
    _expandTimer?.cancel();
    if (ok && zone == _Zone.into && target is _FolderEntry && _collapsed.contains(target.node.collection.id)) {
      final id = target.node.collection.id;
      _expandTimer = Timer(const Duration(milliseconds: 600), () {
        if (mounted && _dropKey == 'f:$id') setState(() => _collapsed.remove(id));
      });
    }
  }

  void _clearHover() {
    _expandTimer?.cancel();
    if (_dropKey != null || _dropZone != null) {
      setState(() {
        _dropKey = null;
        _dropZone = null;
      });
    }
  }

  Future<void> _drop(WorkspaceTree tree, _Drag drag, _Entry target, _Zone zone) async {
    _clearHover();
    if (!_canDrop(tree, drag, target, zone)) return;
    final project = tree.projectId;
    if (drag.isFolder) {
      final t = target as _FolderEntry;
      if (zone == _Zone.into) {
        await WorkspaceActions.moveFolder(ref, drag.id, projectId: project, parentId: t.node.collection.id);
        setState(() => _collapsed.remove(t.node.collection.id));
        return;
      }
      final sibs = _folderSiblings(tree, t.parentId).where((f) => f.collection.id != drag.id).toList();
      final at = sibs.indexWhere((f) => f.collection.id == t.node.collection.id) + (zone == _Zone.after ? 1 : 0);
      await WorkspaceActions.moveFolder(ref, drag.id, projectId: project, parentId: t.parentId, index: at);
      return;
    }
    switch (target) {
      case _FolderEntry(:final node):
        await WorkspaceActions.moveRequest(ref, drag.id, projectId: project, folderId: node.collection.id);
        setState(() => _collapsed.remove(node.collection.id));
      case _RequestEntry(:final row):
        final sibs = _requestSiblings(tree, target.parentId).where((r) => r.id != drag.id).toList();
        final at = sibs.indexWhere((r) => r.id == row.id) + (zone == _Zone.after ? 1 : 0);
        await WorkspaceActions.moveRequest(ref, drag.id, projectId: project, folderId: target.parentId, index: at);
    }
  }

  Future<void> _dropAtRoot(WorkspaceTree tree, _Drag drag) async {
    _clearHover();
    if (drag.isFolder) {
      await WorkspaceActions.moveFolder(ref, drag.id, projectId: tree.projectId);
    } else {
      await WorkspaceActions.moveRequest(ref, drag.id, projectId: tree.projectId);
    }
  }

  // ---- menus and keyboard ----

  List<RqMenuEntry> _menuFor(_Entry e) {
    final project = ref.read(projectIdProvider);
    return switch (e) {
      _RequestEntry(:final row) => [
        RqMenuItem('Open in new tab', () => WorkspaceActions.open(ref, row, newTab: true), icon: Icons.open_in_new),
        RqMenuItem(
          row.favorite ? 'Remove from favourites' : 'Add to favourites',
          () => WorkspaceActions.toggleFavorite(ref, row.id),
          icon: row.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
          shortcut: keys('⇧⌘F'),
        ),
        RqMenuItem('Rename', () => setState(() => _editing = e.key), shortcut: 'F2', icon: Icons.edit_outlined),
        RqMenuItem(
          'Duplicate',
          () => WorkspaceActions.duplicateRequest(ref, row.id).then((id) => _select('r:$id')),
          shortcut: keys('⌘D'),
          icon: Icons.copy_outlined,
        ),
        RqMenuItem(
          'Move to…',
          () => WorkspaceActions.moveRequestTo(context, ref, row),
          icon: Icons.drive_file_move_outline,
        ),
        RqMenuItem('Tags…', () => WorkspaceActions.editTags(context, ref, row), icon: Icons.sell_outlined),
        RqMenuItem('Copy as cURL', () => WorkspaceActions.copyCurl(context, ref, row), icon: Icons.terminal),
        RqMenuItem(
          'Generate code…',
          () => showCodegenDialog(context, ref.read(workspaceRepositoryProvider).hydrated(row)),
          icon: Icons.code,
        ),
        const RqMenuDivider(),
        RqMenuItem(
          'Delete',
          () => WorkspaceActions.deleteRequest(context, ref, row),
          shortcut: '⌫',
          icon: Icons.delete_outline,
          danger: true,
        ),
      ],
      _FolderEntry(:final node) => [
        RqMenuItem(
          'New request here',
          () => WorkspaceActions.newRequestIn(context, ref, project, node.collection.id),
          icon: Icons.add,
        ),
        RqMenuItem('New folder inside', () async {
          final id = await WorkspaceActions.newFolder(context, ref, project, parentId: node.collection.id);
          if (id != null) setState(() => _collapsed.remove(node.collection.id));
        }, icon: Icons.create_new_folder_outlined),
        RqMenuItem(
          'Run folder…',
          () => openRunner(context, folderId: node.collection.id),
          icon: Icons.play_circle_outline,
        ),
        RqMenuItem('Folder settings…', () => showFolderSettings(context, ref, node.collection), icon: Icons.tune),
        RqMenuItem(
          'Export…',
          () => showExportDialog(context, FolderExport(project, node.collection.id, node.collection.name)),
          icon: Icons.upload_outlined,
        ),
        const RqMenuDivider(),
        RqMenuItem('Rename', () => setState(() => _editing = e.key), shortcut: 'F2', icon: Icons.edit_outlined),
        RqMenuItem(
          'Duplicate',
          () => WorkspaceActions.duplicateFolder(ref, node.collection.id),
          shortcut: keys('⌘D'),
          icon: Icons.copy_outlined,
        ),
        RqMenuItem(
          'Move to…',
          () => WorkspaceActions.moveFolderTo(context, ref, node.collection),
          icon: Icons.drive_file_move_outline,
        ),
        const RqMenuDivider(),
        RqMenuItem(
          'Delete folder and its requests…',
          () => WorkspaceActions.deleteFolder(context, ref, node),
          icon: Icons.delete_outline,
          danger: true,
        ),
      ],
    };
  }

  void _select(String key) {
    setState(() => _selected = key);
    _focus.requestFocus();
  }

  Future<void> _rename(_Entry e, String? name) async {
    setState(() => _editing = null);
    if (name == null) return;
    switch (e) {
      case _RequestEntry(:final row):
        await WorkspaceActions.renameRequest(ref, row.id, name);
      case _FolderEntry(:final node):
        await WorkspaceActions.renameFolder(ref, node.collection.id, name);
    }
  }

  Future<void> _nudge(WorkspaceTree tree, _Entry e, int delta) async {
    switch (e) {
      case _RequestEntry(:final row):
        final sibs = _requestSiblings(tree, e.parentId);
        final at = sibs.indexWhere((r) => r.id == row.id) + delta;
        if (at < 0 || at >= sibs.length) return;
        await WorkspaceActions.moveRequest(ref, row.id, projectId: tree.projectId, folderId: e.parentId, index: at);
      case _FolderEntry(:final node):
        final sibs = _folderSiblings(tree, e.parentId);
        final at = sibs.indexWhere((f) => f.collection.id == node.collection.id) + delta;
        if (at < 0 || at >= sibs.length) return;
        await WorkspaceActions.moveFolder(
          ref,
          node.collection.id,
          projectId: tree.projectId,
          parentId: e.parentId,
          index: at,
        );
    }
  }

  KeyEventResult _onKey(WorkspaceTree tree, List<_Entry> entries, KeyEvent event) {
    if (event is! KeyDownEvent || _editing != null) return KeyEventResult.ignored;
    final at = entries.indexWhere((e) => e.key == _selected);
    if (at < 0) return KeyEventResult.ignored;
    final e = entries[at];
    final keys = HardwareKeyboard.instance;
    final meta = keys.isMetaPressed || keys.isControlPressed;
    final key = event.logicalKey;
    if (keys.isAltPressed && (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown)) {
      _nudge(tree, e, key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      final next = (at + (key == LogicalKeyboardKey.arrowUp ? -1 : 1)).clamp(0, entries.length - 1);
      setState(() => _selected = entries[next].key);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f2) {
      setState(() => _editing = e.key);
      return KeyEventResult.handled;
    }
    if (meta && key == LogicalKeyboardKey.keyD) {
      switch (e) {
        case _RequestEntry(:final row):
          WorkspaceActions.duplicateRequest(ref, row.id).then((id) => _select('r:$id'));
        case _FolderEntry(:final node):
          WorkspaceActions.duplicateFolder(ref, node.collection.id);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      switch (e) {
        case _RequestEntry(:final row):
          WorkspaceActions.deleteRequest(context, ref, row);
        case _FolderEntry(:final node):
          WorkspaceActions.deleteFolder(context, ref, node);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      switch (e) {
        case _RequestEntry(:final row):
          WorkspaceActions.open(ref, row);
        case _FolderEntry(:final node):
          final id = node.collection.id;
          setState(() => _collapsed.contains(id) ? _collapsed.remove(id) : _collapsed.add(id));
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openTagFilter(BuildContext context) {
    final counts = ref.read(tagCountsProvider).value ?? const [];
    final filter = ref.read(tagFilterProvider);
    final box = context.findRenderObject()! as RenderBox;
    showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [
      const RqMenuLabel('Filter by tag'),
      if (counts.isEmpty) RqMenuItem('No tags yet', () {}, enabled: false),
      for (final (tag, n) in counts)
        RqMenuItem(
          tag,
          () => ref.read(tagFilterProvider.notifier).toggle(tag),
          icon: filter.contains(tag) ? Icons.check_box : Icons.check_box_outline_blank,
          shortcut: '$n',
        ),
      if (filter.isNotEmpty) ...[
        const RqMenuDivider(),
        RqMenuItem('Clear filter', ref.read(tagFilterProvider.notifier).clear),
      ],
    ]);
  }

  // ---- build ----

  /// Builds only the visible rows: a 5,000-request tree must not create every
  /// row widget on each rebuild.
  Widget _lazyList(List<Widget> head, List<_Entry> entries, Widget Function(_Entry) rowFor, List<Widget> tail) {
    final index = {for (var i = 0; i < entries.length; i++) entries[i].key: head.length + i};
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: RqSpace.xs),
      itemCount: head.length + entries.length + tail.length,
      findChildIndexCallback: (key) => key is ValueKey<String> ? index[key.value] : null,
      itemBuilder: (context, i) {
        if (i < head.length) return head[i];
        i -= head.length;
        if (i < entries.length) return rowFor(entries[i]);
        return tail[i - entries.length];
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final project = ref.watch(projectIdProvider);
    final tree = ref.watch(workspaceTreeProvider);
    final tags = ref.watch(requestTagsProvider).value ?? const {};
    final filter = ref.watch(tagFilterProvider);
    final words = searchWords(ref.watch(sidebarQueryProvider));
    final searching = words.isNotEmpty;
    final narrowing = filter.isNotEmpty || searching;
    final active = ref.watch(activeTabProvider);
    final favouritesOpen = ref.watch(favouritesOpenProvider);
    final reveal = ref.watch(revealFolderProvider);
    if (reveal != null && tree.value != null) {
      final folders = tree.value!.folders;
      if (_findFolder(folders, reveal) != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          // Open every folder on the way down, then select the folder itself.
          final byId = <String, String?>{};
          void index(List<FolderNode> nodes, String? parent) {
            for (final n in nodes) {
              byId[n.collection.id] = parent;
              index(n.folders, n.collection.id);
            }
          }

          index(folders, null);
          setState(() {
            for (String? id = byId[reveal]; id != null; id = byId[id]) {
              _collapsed.remove(id);
            }
            _collapsed.remove(reveal);
            _selected = 'f:$reveal';
          });
          ref.read(revealFolderProvider.notifier).done();
          _focus.requestFocus();
        });
      }
    }

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(RqSpace.s, 0, RqSpace.s, RqSpace.xs),
      child: Row(
        children: [
          const Expanded(
            child: Align(alignment: Alignment.centerLeft, child: ProjectSwitcher()),
          ),
          Builder(
            builder: (context) => RqIconButton(
              icon: Icons.filter_list,
              tooltip: filter.isEmpty ? 'Filter by tag' : 'Filter by tag (${filter.length} on)',
              size: 24,
              selected: filter.isNotEmpty,
              onPressed: () => _openTagFilter(context),
            ),
          ),
          RqIconButton(
            icon: Icons.create_new_folder_outlined,
            tooltip: 'New folder',
            size: 24,
            onPressed: () => WorkspaceActions.newFolder(context, ref, project),
          ),
        ],
      ),
    );

    return tree.when(
      loading: () => Column(children: [header]),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(RqSpace.l),
        child: Text('Could not load: $e', style: t.caption),
      ),
      data: (tree) {
        final entries = _entries = _flatten(tree, tags, filter, words);
        // "3 of 5" among the rows that share a parent, for screen readers.
        // Only worked out when something reads the semantics tree.
        final reader = SemanticsBinding.instance.semanticsEnabled || MediaQuery.accessibleNavigationOf(context);
        final siblings = <String?, int>{};
        final position = <String, int>{};
        if (reader) {
          for (final e in entries) {
            position[e.key] = siblings[e.parentId] = (siblings[e.parentId] ?? 0) + 1;
          }
        }
        String where(_Entry e) => '${position[e.key]} of ${siblings[e.parentId]}';
        final total = tree.allRequests.length;
        final shown = entries.whereType<_RequestEntry>().length;

        Widget rowFor(_Entry e) {
          final drag = switch (e) {
            _FolderEntry(:final node) => _Drag.folder(node.collection.id),
            _RequestEntry(:final row) => _Drag.request(row.id),
          };
          final row = switch (e) {
            _FolderEntry(:final node) => RqTreeRow(
              label: node.collection.name,
              semanticLabel: reader ? '${node.collection.name}, folder, ${where(e)}' : null,
              icon: _collapsed.contains(node.collection.id) && !narrowing
                  ? Icons.folder_outlined
                  : Icons.folder_open_outlined,
              depth: e.depth,
              expanded: narrowing || !_collapsed.contains(node.collection.id),
              highlight: words,
              selected: _selected == e.key,
              focused: _focus.hasFocus && _selected == e.key,
              editing: _editing == e.key,
              dropTarget: _dropKey == e.key && _dropZone == _Zone.into,
              dimmed: _dragging == e.key,
              onRenamed: (name) => _rename(e, name),
              onToggle: () {
                _select(e.key);
                final id = node.collection.id;
                setState(() => _collapsed.contains(id) ? _collapsed.remove(id) : _collapsed.add(id));
              },
              onContextMenu: (pos) {
                _select(e.key);
                showRqMenu(context, pos, _menuFor(e));
              },
              trailing: _MoreButton(onOpen: (pos) => showRqMenu(context, pos, _menuFor(e))),
            ),
            _RequestEntry(:final row) => RqTreeRow(
              label: row.name,
              method: row.method,
              semanticLabel: reader
                  ? '${row.name}, ${row.method} request${row.favorite ? ', favourite' : ''}, ${where(e)}'
                  : null,
              depth: e.depth,
              tags: tags[row.id] ?? const [],
              highlight: words,
              // The URL, when it matched and the name did not.
              detail: searching && !mentionsAny(words, row.name) && mentionsAny(words, row.url) ? row.url : null,
              starred: row.favorite,
              selected: _selected == e.key || (_selected == null && active?.savedRequestId == row.id),
              focused: _focus.hasFocus && _selected == e.key,
              editing: _editing == e.key,
              dimmed: _dragging == e.key,
              onRenamed: (name) => _rename(e, name),
              onTap: () {
                _select(e.key);
                WorkspaceActions.open(ref, row);
              },
              onContextMenu: (pos) {
                _select(e.key);
                showRqMenu(context, pos, _menuFor(e));
              },
              trailing: _MoreButton(onOpen: (pos) => showRqMenu(context, pos, _menuFor(e))),
            ),
          };
          return _DropRow(
            key: ValueKey(e.key),
            depth: e.depth,
            line: _dropKey == e.key ? _dropZone : null,
            onMove: (d, dy, h) => _hover(tree, d, e, _zoneFor(d, e, dy, h)),
            onLeave: _clearHover,
            onDrop: (d, dy, h) => _drop(tree, d, e, _zoneFor(d, e, dy, h)),
            child: _editing == e.key
                ? row
                : Draggable<_Drag>(
                    data: drag,
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    onDragStarted: () => setState(() => _dragging = e.key),
                    onDragEnd: (_) => setState(() {
                      _dragging = null;
                      _clearHover();
                    }),
                    feedback: _DragCard(
                      label: switch (e) {
                        _FolderEntry(:final node) => node.collection.name,
                        _RequestEntry(:final row) => row.name,
                      },
                      method: e is _RequestEntry ? e.row.method : null,
                    ),
                    child: row,
                  ),
          );
        }

        final list = entries.isEmpty
            ? (total == 0 && tree.folders.isEmpty
                  ? RqEmptyState(
                      title: 'No saved requests',
                      message: keys('Send a quick request, then press ⌘S to keep it here.'),
                    )
                  : RqEmptyState(
                      title: searching ? 'No request matches “${words.join(' ')}”' : 'No matching requests',
                      message: searching
                          ? 'Request names, methods and URLs, and folder names, are searched in this project.'
                          : (filter.isEmpty ? 'This project is empty.' : 'No request has these tags.'),
                      actions: [
                        if (searching)
                          RqButton(
                            label: 'Clear search',
                            size: RqButtonSize.compact,
                            onPressed: ref.read(sidebarQueryProvider.notifier).clear,
                          ),
                      ],
                    ))
            : Focus(
                focusNode: _focus,
                onKeyEvent: (_, event) => _onKey(tree, entries, event),
                child: _lazyList(
                  [
                    if (!narrowing && tree.allRequests.any((r) => r.favorite)) ...[
                      Semantics(
                        button: true,
                        expanded: favouritesOpen,
                        label: 'Favourites',
                        child: InkWell(
                          onTap: ref.read(favouritesOpenProvider.notifier).toggle,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(RqSpace.m, RqSpace.xs, RqSpace.m, RqSpace.xs),
                            child: Row(
                              children: [
                                Icon(
                                  favouritesOpen ? Icons.expand_more : Icons.chevron_right,
                                  size: 14,
                                  color: c.faint,
                                ),
                                const SizedBox(width: RqSpace.xs),
                                Icon(Icons.star_rounded, size: 12, color: c.warning),
                                const SizedBox(width: RqSpace.xs),
                                Text('FAVOURITES', style: t.label),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (favouritesOpen)
                        for (final r in tree.allRequests.where((r) => r.favorite))
                          RqTreeRow(
                            key: ValueKey('fav:${r.id}'),
                            label: r.name,
                            method: r.method,
                            selected: _selected == 'fav:${r.id}',
                            onTap: () {
                              _select('fav:${r.id}');
                              WorkspaceActions.open(ref, r);
                            },
                            onContextMenu: (pos) =>
                                showRqMenu(context, pos, _menuFor(_RequestEntry(r, 0, r.collectionId))),
                          ),
                      Divider(height: RqSpace.m, indent: RqSpace.m, endIndent: RqSpace.m, color: c.line),
                    ],
                  ],
                  entries,
                  rowFor,
                  [
                    if (filter.isNotEmpty && !searching && shown < total)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.s, RqSpace.l, 0),
                        child: Text(
                          '${total - shown} request${total - shown == 1 ? '' : 's'} hidden by the filter',
                          style: t.caption.copyWith(color: c.faint),
                        ),
                      ),
                  ],
                ),
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (searching && entries.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(RqSpace.l, 0, RqSpace.l, RqSpace.xs),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_summary(entries), style: t.caption.copyWith(fontSize: 11.5, color: c.muted)),
                ),
              ),
            if (filter.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(RqSpace.m, 0, RqSpace.m, RqSpace.s),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: RqSpace.xs,
                        runSpacing: RqSpace.xs,
                        children: [
                          for (final tag in filter)
                            RqTagChip(
                              tag,
                              selected: true,
                              onRemove: () => ref.read(tagFilterProvider.notifier).toggle(tag),
                            ),
                        ],
                      ),
                    ),
                    RqButton(
                      label: 'Clear',
                      variant: RqButtonVariant.ghost,
                      size: RqButtonSize.compact,
                      onPressed: ref.read(tagFilterProvider.notifier).clear,
                    ),
                  ],
                ),
              ),
            Expanded(child: list),
            // Dropping below the last row puts the item at the project root.
            DragTarget<_Drag>(
              onWillAcceptWithDetails: (_) => true,
              onAcceptWithDetails: (d) => _dropAtRoot(tree, d.data),
              builder: (context, candidates, _) => AnimatedContainer(
                duration: RqMotion.fast,
                height: _dragging == null ? 8 : 36,
                margin: const EdgeInsets.symmetric(horizontal: RqSpace.s),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: candidates.isNotEmpty ? c.accentSoft : Colors.transparent,
                  borderRadius: RqRadius.mAll,
                ),
                child: _dragging == null
                    ? null
                    : Text(
                        'Move to top level',
                        style: t.caption.copyWith(color: candidates.isEmpty ? c.faint : c.accent),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The `⋯` button on a hovered row.
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onOpen});

  final ValueChanged<Offset> onOpen;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => RqIconButton(
        icon: Icons.more_horiz,
        tooltip: 'More',
        size: 22,
        onPressed: () {
          final box = context.findRenderObject()! as RenderBox;
          onOpen(box.localToGlobal(Offset(0, box.size.height)));
        },
      ),
    );
  }
}

/// A row that accepts drops and draws the "drop between" line.
class _DropRow extends StatelessWidget {
  const _DropRow({
    super.key,
    required this.child,
    required this.depth,
    required this.line,
    required this.onMove,
    required this.onLeave,
    required this.onDrop,
  });

  final Widget child;
  final int depth;

  /// Before or after: draw the line at the top or bottom.
  final _Zone? line;
  final void Function(_Drag drag, double dy, double height) onMove;
  final VoidCallback onLeave;
  final void Function(_Drag drag, double dy, double height) onDrop;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    (double, double) local(Offset global) {
      final box = context.findRenderObject()! as RenderBox;
      return (box.globalToLocal(global).dy, box.size.height);
    }

    return DragTarget<_Drag>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (d) {
        final (dy, h) = local(d.offset);
        onMove(d.data, dy, h);
      },
      onLeave: (_) => onLeave(),
      onAcceptWithDetails: (d) {
        final (dy, h) = local(d.offset);
        onDrop(d.data, dy, h);
      },
      builder: (context, _, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          if (line == _Zone.before || line == _Zone.after)
            Positioned(
              left: RqSpace.s + RqSpace.s + depth * 14.0 + 16,
              right: RqSpace.m,
              top: line == _Zone.before ? -1 : null,
              bottom: line == _Zone.after ? -1 : null,
              child: IgnorePointer(
                child: Container(
                  height: 2,
                  decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(1)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The card that follows the pointer while dragging.
class _DragCard extends StatelessWidget {
  const _DragCard({required this.label, this.method});

  final String label;
  final String? method;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Transform.translate(
      offset: const Offset(10, -14),
      child: Transform.rotate(
        angle: -0.025,
        child: Material(
          color: Colors.transparent,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            decoration: BoxDecoration(
              color: c.panel,
              borderRadius: RqRadius.mAll,
              border: Border.all(color: c.lineStrong),
              boxShadow: const [BoxShadow(color: Color(0x29000000), blurRadius: 24, offset: Offset(0, 10))],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (method != null)
                  RqMethodBadge(method!, width: 40, fontSize: 10.5)
                else ...[
                  Icon(Icons.folder_outlined, size: 15, color: c.muted),
                  const SizedBox(width: RqSpace.s),
                ],
                Text(label, style: t.body.copyWith(fontSize: 12.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
