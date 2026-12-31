import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../request/request_actions.dart';
import 'folder_picker.dart';
import 'prompt.dart';

/// Actions on saved requests, folders and projects, shared by the sidebar
/// tree, its menus and the command palette.
abstract final class WorkspaceActions {
  static WorkspaceRepository _repo(WidgetRef ref) => ref.read(workspaceRepositoryProvider);

  static void _toast(BuildContext context, String message, {RqToastTone tone = RqToastTone.neutral}) {
    if (context.mounted) RqToaster.of(context).show(message, tone: tone, duration: const Duration(seconds: 3));
  }

  // ---- requests ----

  static void open(WidgetRef ref, Request row, {bool newTab = false}) =>
      ref.read(tabsProvider.notifier).openSaved(WorkspaceRepository.specOf(row), newTab: newTab);

  /// Stars or unstars a saved request. Returns the new state.
  static Future<bool> toggleFavorite(WidgetRef ref, String id) async {
    final row = await _repo(ref).requestRow(id);
    if (row == null) return false;
    await _repo(ref).setFavorite(id, !row.favorite);
    final spec = await _repo(ref).loadRequest(id);
    if (spec != null) ref.read(tabsProvider.notifier).syncSaved(spec);
    return !row.favorite;
  }

  /// Switches to [projectId] if needed and shows [folderId] in the tree.
  static Future<void> revealFolder(WidgetRef ref, String projectId, String folderId) async {
    if (ref.read(projectIdProvider) != projectId) await switchProject(ref, projectId);
    ref.read(sidebarViewProvider.notifier).set(SidebarView.collections);
    ref.read(revealFolderProvider.notifier).reveal(folderId);
  }

  static Future<void> renameRequest(WidgetRef ref, String id, String name) async {
    await _repo(ref).renameRequest(id, name);
    final spec = await _repo(ref).loadRequest(id);
    if (spec != null) ref.read(tabsProvider.notifier).syncSaved(spec);
  }

  /// Duplicates and opens the copy. Returns the copy's id.
  static Future<String> duplicateRequest(WidgetRef ref, String id) async {
    final copy = await _repo(ref).duplicateRequest(id);
    ref.read(tabsProvider.notifier).openSaved(copy);
    return copy.id;
  }

  /// Deletes at once and offers Undo for 8 seconds. An open tab of the
  /// request stays open as an unsaved request.
  static Future<void> deleteRequest(BuildContext context, WidgetRef ref, Request row) async {
    final deleted = await _repo(ref).deleteRequest(row.id);
    if (deleted == null) return;
    final tabs = ref.read(tabsProvider.notifier)..detachSaved({row.id});
    if (!context.mounted) return;
    RqToaster.of(context).show(
      'Deleted "${row.name}"',
      duration: const Duration(seconds: 8),
      actions: [
        RqToastAction('Undo', () async {
          await _repo(ref).restoreRequest(deleted);
          final spec = await _repo(ref).loadRequest(row.id);
          if (spec != null) tabs.reattach(spec);
        }),
      ],
    );
  }

  static Future<void> moveRequestTo(BuildContext context, WidgetRef ref, Request row) async {
    final target = await MoveDialog.show(
      context,
      title: 'Move "${row.name}"',
      projectId: row.projectId,
      currentFolderId: row.collectionId,
    );
    if (target == null) return;
    await moveRequest(ref, row.id, projectId: target.projectId, folderId: target.folderId);
    if (context.mounted && target.projectId != row.projectId) {
      final name = ref.read(projectsProvider).value?.where((p) => p.project.id == target.projectId).firstOrNull;
      _toast(context, 'Moved to ${name?.project.name ?? 'another project'}');
    }
  }

  static Future<void> moveRequest(
    WidgetRef ref,
    String id, {
    required String projectId,
    String? folderId,
    int? index,
  }) async {
    await _repo(ref).moveRequest(id, projectId: projectId, collectionId: folderId, index: index);
    final spec = await _repo(ref).loadRequest(id);
    if (spec != null) ref.read(tabsProvider.notifier).syncSaved(spec);
  }

  static Future<void> setTags(WidgetRef ref, String id, List<String> tags) async {
    await _repo(ref).setTags(id, tags);
    final spec = await _repo(ref).loadRequest(id);
    if (spec != null) ref.read(tabsProvider.notifier).syncSaved(spec);
  }

  static Future<void> editTags(BuildContext context, WidgetRef ref, Request row) async {
    var tags = await _repo(ref).tagsOf(row.id);
    if (!context.mounted) return;
    final result = await showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => RqDialog(
          title: 'Tags for "${row.name}"',
          width: 420,
          actions: [
            RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.pop(context)),
            RqButton(label: 'Save', variant: RqButtonVariant.primary, onPressed: () => Navigator.pop(context, tags)),
          ],
          child: Consumer(
            builder: (context, ref, _) => RqTagInput(
              tags: tags,
              suggestions: ref.watch(tagCountsProvider).value ?? const [],
              normalize: TagRules.normalize,
              onChanged: (v) => setState(() => tags = v),
            ),
          ),
        ),
      ),
    );
    if (result != null) await setTags(ref, row.id, result);
  }

  static Future<void> copyCurl(BuildContext context, WidgetRef ref, Request row) async {
    final curl = await RequestActions.curlForSpec(ref, WorkspaceRepository.specOf(row));
    if (!context.mounted) return;
    if (curl == null) {
      _toast(context, 'This request has no valid URL yet', tone: RqToastTone.warning);
      return;
    }
    await Clipboard.setData(ClipboardData(text: curl));
    if (context.mounted) _toast(context, 'Copied as cURL');
  }

  /// A new empty request saved in [folderId], opened in a tab.
  static Future<void> newRequestIn(BuildContext context, WidgetRef ref, String projectId, String? folderId) async {
    final name = await promptText(context, 'New request', 'Name', action: 'Create');
    if (name == null) return;
    final stored = await _repo(ref).saveRequest(projectId, RequestSpec(name: name, collectionId: folderId, url: ''));
    ref.read(tabsProvider.notifier).openSaved(stored);
  }

  // ---- folders ----

  static Future<String?> newFolder(BuildContext context, WidgetRef ref, String projectId, {String? parentId}) async {
    final name = await promptText(
      context,
      parentId == null ? 'New folder' : 'New folder inside',
      'Folder name',
      action: 'Create',
    );
    if (name == null) return null;
    return _repo(ref).createFolder(projectId, name, parentId: parentId);
  }

  static Future<void> renameFolder(WidgetRef ref, String id, String name) => _repo(ref).renameFolder(id, name);

  static Future<void> duplicateFolder(WidgetRef ref, String id) => _repo(ref).duplicateFolder(id);

  static Future<void> moveFolderTo(BuildContext context, WidgetRef ref, Collection folder) async {
    final tree = ref.read(projectTreeProvider(folder.projectId)).value;
    final disabled = <String>{};
    void collect(List<FolderNode> nodes, bool inside) {
      for (final n in nodes) {
        final isIn = inside || n.collection.id == folder.id;
        if (isIn) disabled.add(n.collection.id);
        collect(n.folders, isIn);
      }
    }

    if (tree != null) collect(tree.folders, false);
    final target = await MoveDialog.show(
      context,
      title: 'Move "${folder.name}"',
      projectId: folder.projectId,
      currentFolderId: folder.parentId,
      disabled: disabled,
    );
    if (target == null) return;
    await moveFolder(ref, folder.id, projectId: target.projectId, parentId: target.folderId);
  }

  static Future<bool> moveFolder(
    WidgetRef ref,
    String id, {
    required String projectId,
    String? parentId,
    int? index,
  }) async {
    if (!await _repo(ref).canMoveFolder(id, parentId)) return false;
    await _repo(ref).moveFolder(id, projectId: projectId, parentId: parentId, index: index);
    final tree = await _repo(ref).watchTree(projectId).first;
    for (final r in tree.allRequests) {
      ref.read(tabsProvider.notifier).syncSaved(WorkspaceRepository.specOf(r));
    }
    return true;
  }

  static Future<void> deleteFolder(BuildContext context, WidgetRef ref, FolderNode node) async {
    var count = 0;
    void walk(FolderNode n) {
      count += n.requests.length;
      n.folders.forEach(walk);
    }

    walk(node);
    final ok = await confirmDanger(
      context,
      title: 'Delete "${node.collection.name}"?',
      message:
          'The folder, its subfolders and $count saved request${count == 1 ? '' : 's'} in it are removed. '
          'Open tabs stay open as unsaved requests.',
      action: 'Delete',
    );
    if (!ok) return;
    final ids = await _repo(ref).deleteFolder(node.collection.id);
    ref.read(tabsProvider.notifier).detachSaved(ids);
  }

  // ---- projects ----

  static Future<void> newProject(BuildContext context, WidgetRef ref) async {
    final name = await promptText(context, 'New project', 'Project name', action: 'Create');
    if (name == null) return;
    final id = await ref.read(projectRepositoryProvider).create(name);
    await ref.read(projectIdProvider.notifier).set(id);
  }

  static Future<void> switchProject(WidgetRef ref, String id) => ref.read(projectIdProvider.notifier).set(id);

  /// Deletes a project after the caller confirmed. Switches away first if it
  /// is the active one.
  static Future<void> deleteProject(WidgetRef ref, String id) async {
    if (ref.read(projectIdProvider) == id) {
      final others = (ref.read(projectsProvider).value ?? const []).where((p) => p.project.id != id);
      if (others.isEmpty) return;
      await switchProject(ref, others.first.project.id);
    }
    final ids = await ref.read(projectRepositoryProvider).delete(id);
    ref.read(tabsProvider.notifier).detachSaved(ids);
  }
}
