import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import 'save_dialog.dart';

/// Actions shared by the URL bar, the command palette and shortcuts.
abstract final class RequestActions {
  /// Fills tab [tabId] from [command]. Shows a toast with Undo and Save.
  /// Returns false (and shows an error toast) when the text cannot be parsed.
  static bool applyCurl(BuildContext context, WidgetRef ref, String tabId, String command) {
    final CurlImportResult result;
    try {
      result = CurlImporter.parse(command);
    } on FormatException catch (e) {
      RqToaster.of(context).show('Could not read the cURL command', detail: e.message, tone: RqToastTone.danger);
      return false;
    }
    final tabs = ref.read(tabsProvider.notifier);
    final previous = tabs.replaceSpec(tabId, result.spec);
    _toast(
      context,
      ref,
      tabId,
      'Filled from cURL',
      result,
      undo: previous == null ? null : () => tabs.replaceSpec(tabId, previous),
    );
    return true;
  }

  /// Opens a new tab built from [command]. Returns false when it cannot be parsed.
  static bool createFromCurl(BuildContext context, WidgetRef ref, String command) {
    final CurlImportResult result;
    try {
      result = CurlImporter.parse(command);
    } on FormatException catch (e) {
      RqToaster.of(context).show('Could not read the cURL command', detail: e.message, tone: RqToastTone.danger);
      return false;
    }
    final tabs = ref.read(tabsProvider.notifier);
    final id = tabs.newTab(result.spec);
    _toast(context, ref, id, 'New request from cURL', result, undo: () => tabs.close(id));
    return true;
  }

  static void _toast(
    BuildContext context,
    WidgetRef ref,
    String tabId,
    String title,
    CurlImportResult result, {
    VoidCallback? undo,
  }) {
    final skipped = result.issues.where((i) => i.severity != IssueSeverity.info).length;
    final ignored = result.issues.length - skipped;
    final notes = [
      if (skipped > 0) '$skipped not imported',
      if (ignored > 0) '$ignored option${ignored == 1 ? '' : 's'} ignored',
    ];
    RqToaster.of(context).show(
      title,
      detail: [result.summary, ...notes].join(' · '),
      tone: skipped > 0 ? RqToastTone.warning : RqToastTone.success,
      duration: const Duration(seconds: 8),
      actions: [if (undo != null) RqToastAction('Undo', undo), RqToastAction('Save', () => save(context, ref, tabId))],
    );
  }

  /// Saves tab [tabId]: updates it if already saved, otherwise asks where.
  static Future<void> save(BuildContext context, WidgetRef ref, String tabId, {bool saveAs = false}) async {
    final tab = ref.read(tabsProvider.notifier).tab(tabId);
    if (tab == null) return;
    final repo = ref.read(workspaceRepositoryProvider);
    final projectId = ref.read(projectIdProvider);
    if (!tab.isQuick && !saveAs) {
      final stored = await repo.saveRequest(projectId, tab.spec);
      ref.read(tabsProvider.notifier).markSaved(tabId, stored);
      if (context.mounted)
        RqToaster.of(context).show('Saved', tone: RqToastTone.success, duration: const Duration(seconds: 2));
      return;
    }
    final choice = await SaveDialog.show(
      context,
      initialName: tab.spec.displayName == 'New request' ? '' : tab.spec.displayName,
      initialFolderId: tab.spec.collectionId,
      initialTags: tab.spec.tags,
    );
    if (choice == null) return;
    var folderId = choice.folderId;
    if (choice.newFolderName != null) {
      folderId = await repo.createFolder(projectId, choice.newFolderName!, parentId: choice.folderId);
    }
    final spec = saveAs || tab.isQuick ? tab.spec.copyWith(id: newId(), createdAt: DateTime.now().toUtc()) : tab.spec;
    final stored = await repo.saveRequest(
      projectId,
      spec.copyWith(name: choice.name, collectionId: folderId, clearCollection: folderId == null, tags: choice.tags),
    );
    ref.read(tabsProvider.notifier).markSaved(tabId, stored);
    if (context.mounted) {
      RqToaster.of(
        context,
      ).show('Saved "${stored.name}"', tone: RqToastTone.success, duration: const Duration(seconds: 3));
    }
  }

  /// Copies the active tab as a cURL command (variables resolved).
  static Future<String?> curlFor(WidgetRef ref, RequestTab tab) => curlForSpec(ref, tab.spec);

  /// [spec] as a cURL command (variables resolved), or null if it cannot be built.
  static Future<String?> curlForSpec(WidgetRef ref, RequestSpec spec) async {
    final inherited = await ref.read(workspaceRepositoryProvider).inheritedAuth(spec.collectionId);
    try {
      final resolved = RequestBuilder(
        defaults: ref.read(defaultSettingsProvider),
      ).resolve(spec, ref.read(variableChainProvider(spec.collectionId)), inheritedAuth: inherited);
      return CurlExporter.export(resolved);
    } on RequestBuildException {
      return null;
    }
  }
}
