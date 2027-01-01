import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart';
import '../../data/repositories/environment_repository.dart';
import '../../data/repositories/repositories.dart';
import '../../state/layout_controller.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../codegen/codegen_dialog.dart';
import '../environments/environment_actions.dart';
import '../import_export/export_dialog.dart';
import '../import_export/import_dialog.dart';
import '../request/request_actions.dart';
import '../request/request_editor.dart';
import '../runner/runner_page.dart';
import '../settings/about.dart';
import '../shell/shortcut_map.dart';
import '../sidebar/project_switcher.dart';
import '../sidebar/sidebar_search.dart';
import '../workspace/workspace_actions.dart';

/// Opens the command palette: global search over favourites, requests and
/// folders in every project, history and commands.
Future<void> openPalette(BuildContext context, WidgetRef ref) async {
  final tabs = ref.read(tabsProvider.notifier);
  final active = ref.read(activeTabProvider);
  final theme = ref.read(themeModeProvider.notifier);
  final project = ref.read(projectIdProvider);
  final index = await ref.read(workspaceRepositoryProvider).searchIndex();
  final history = ref.read(historyProvider).value ?? const <HistoryEntry>[];
  if (!context.mounted) return;

  Future<void> openRequest(SearchRequest r) async {
    if (r.row.projectId != ref.read(projectIdProvider)) {
      await WorkspaceActions.switchProject(ref, r.row.projectId);
    }
    tabs.openSaved(WorkspaceRepository.specOf(r.row));
  }

  String where(SearchRequest r) =>
      [if (r.folderPath.isNotEmpty) r.folderPath, if (r.row.projectId != project) r.projectName].join(' · ');

  RqPaletteItem requestItem(SearchRequest r, String section, {bool searchOnly = true}) => RqPaletteItem(
    id: '$section-${r.row.id}',
    label: r.row.name,
    method: r.row.method,
    detail: r.row.url,
    context: where(r),
    section: section,
    starred: r.row.favorite,
    tags: r.tags,
    command: false,
    searchOnly: searchOnly,
    onSelect: () => openRequest(r),
  );

  final openIds = {for (final t in ref.read(tabsProvider).tabs) ?t.savedRequestId};
  final searchItems = <RqPaletteItem>[
    for (final r in index.requests.where((r) => r.row.favorite)) requestItem(r, 'Favourites', searchOnly: false),
    for (final r in index.requests.where((r) => openIds.contains(r.row.id) && !r.row.favorite))
      requestItem(r, 'Open tabs', searchOnly: false),
    for (final r in index.requests.where((r) => !r.row.favorite && !openIds.contains(r.row.id)))
      requestItem(r, 'Requests'),
    for (final f in index.folders)
      RqPaletteItem(
        id: 'folder-${f.row.id}',
        label: f.row.name,
        icon: Icons.folder_outlined,
        context: [if (f.parentPath.isNotEmpty) f.parentPath, if (f.row.projectId != project) f.projectName].join(' · '),
        section: 'Folders',
        command: false,
        searchOnly: true,
        onSelect: () => WorkspaceActions.revealFolder(ref, f.row.projectId, f.row.id),
      ),
    for (final f in index.folders.where((f) => f.row.projectId == project))
      RqPaletteItem(
        id: 'run-folder-${f.row.id}',
        label: 'Run ${f.row.name}…',
        icon: Icons.play_circle_outline,
        context: f.parentPath,
        section: 'Run',
        keywords: 'runner run folder',
        searchOnly: true,
        onSelect: () => openRunner(context, folderId: f.row.id),
      ),
    for (final h in history)
      RqPaletteItem(
        id: 'history-${h.id}',
        label: h.url.replaceFirst(RegExp(r'^[a-zA-Z]+://'), ''),
        method: h.method,
        context: _ago(DateTime.fromMillisecondsSinceEpoch(h.createdAt)),
        section: 'History',
        command: false,
        searchOnly: true,
        onSelect: () {
          final spec = HistoryRepository.specOf(h);
          tabs.newTab(spec.copyWith(id: newId(), origin: RequestOrigin.history));
        },
      ),
  ];

  final items = <RqPaletteItem>[
    ...searchItems,
    RqPaletteItem(
      id: 'new',
      label: 'New request',
      icon: Icons.add,
      shortcut: keys('⌘N'),
      keywords: 'quick tab',
      onSelect: () {
        tabs.newTab();
        urlFocusNode.requestFocus();
      },
    ),
    RqPaletteItem(
      id: 'curl-clipboard',
      label: 'New request from cURL in clipboard',
      icon: Icons.content_paste,
      keywords: 'import paste curl',
      onSelect: () async {
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
        if (!context.mounted) return;
        if (!CurlImporter.looksLikeCurl(text)) {
          RqToaster.of(context).show('The clipboard has no cURL command', tone: RqToastTone.warning);
          return;
        }
        RequestActions.createFromCurl(context, ref, text);
      },
    ),
    if (active != null) ...[
      RqPaletteItem(
        id: 'send',
        label: 'Send request',
        icon: Icons.send_outlined,
        shortcut: keys('⌘↵'),
        onSelect: () => tabs.send(active.id),
      ),
      RqPaletteItem(
        id: 'save',
        label: active.isQuick ? 'Save request…' : 'Save changes',
        icon: Icons.bookmark_border,
        shortcut: keys('⌘S'),
        onSelect: () => RequestActions.save(context, ref, active.id),
      ),
      if (!active.isQuick)
        RqPaletteItem(
          id: 'save-as',
          label: 'Save as…',
          icon: Icons.bookmark_add_outlined,
          onSelect: () => RequestActions.save(context, ref, active.id, saveAs: true),
        ),
      RqPaletteItem(
        id: 'copy-curl',
        label: 'Copy as cURL',
        icon: Icons.terminal,
        keywords: 'export',
        onSelect: () async {
          final curl = await RequestActions.curlFor(ref, active);
          if (!context.mounted) return;
          if (curl == null) {
            RqToaster.of(context).show('Enter a valid URL first', tone: RqToastTone.warning);
            return;
          }
          await Clipboard.setData(ClipboardData(text: curl));
          if (context.mounted) RqToaster.of(context).show('Copied as cURL', duration: const Duration(seconds: 2));
        },
      ),
      RqPaletteItem(
        id: 'codegen',
        label: 'Generate code…',
        icon: Icons.code,
        shortcut: keys('⌥⌘C'),
        keywords: 'snippet javascript fetch python requests go curl export',
        onSelect: () => showCodegenDialog(context, active.spec),
      ),
      RqPaletteItem(
        id: 'close',
        label: 'Close tab',
        icon: Icons.close,
        shortcut: keys('⌘W'),
        onSelect: () => tabs.close(active.id),
      ),
    ],
    RqPaletteItem(
      id: 'theme-light',
      label: 'Theme: Light',
      icon: Icons.light_mode_outlined,
      section: 'Appearance',
      onSelect: () => theme.set(ThemeMode.light),
    ),
    RqPaletteItem(
      id: 'theme-dark',
      label: 'Theme: Dark',
      icon: Icons.dark_mode_outlined,
      section: 'Appearance',
      onSelect: () => theme.set(ThemeMode.dark),
    ),
    RqPaletteItem(
      id: 'theme-auto',
      label: 'Theme: Auto (follow system)',
      icon: Icons.brightness_auto_outlined,
      section: 'Appearance',
      onSelect: () => theme.set(ThemeMode.system),
    ),
    RqPaletteItem(
      id: 'layout-sidebar',
      label: ref.read(windowLayoutProvider).sidebarHidden ? 'Show sidebar' : 'Hide sidebar',
      icon: Icons.view_sidebar_outlined,
      section: 'Appearance',
      keywords: 'layout collapse panel',
      shortcut: keys('⌘B'),
      onSelect: () => ref.read(windowLayoutProvider.notifier).toggleSidebar(),
    ),
    RqPaletteItem(
      id: 'whats-new',
      label: "What's new in Reqly",
      icon: Icons.new_releases_outlined,
      section: 'Appearance',
      keywords: 'changelog version release notes about update',
      onSelect: () => showWhatsNew(context),
    ),
    RqPaletteItem(
      id: 'sidebar-search',
      label: 'Search the sidebar',
      icon: Icons.manage_search,
      section: 'Appearance',
      keywords: 'find filter requests history',
      shortcut: keys('⌘F'),
      onSelect: () => focusSidebarSearch(ref),
    ),
    RqPaletteItem(
      id: 'layout-response',
      label: ref.read(windowLayoutProvider).response == ResponsePosition.right
          ? 'Layout: response at the bottom'
          : 'Layout: response on the right',
      icon: Icons.vertical_split_outlined,
      section: 'Appearance',
      keywords: 'layout split pane stacked side by side',
      shortcut: keys('⇧⌘L'),
      onSelect: () => ref.read(windowLayoutProvider.notifier).toggleResponse(),
    ),
    for (final e in ref.read(environmentsProvider).value ?? const <EnvironmentSummary>[])
      if (e.environment.id != ref.read(activeEnvironmentProvider)?.environment.id)
        RqPaletteItem(
          id: 'env-${e.environment.id}',
          label: 'Switch environment: ${e.environment.name}',
          icon: Icons.circle,
          section: 'Environments',
          keywords: 'env variables',
          onSelect: () => EnvironmentActions.setActive(context, ref, e.environment.id),
        ),
    if (ref.read(activeEnvironmentProvider) != null)
      RqPaletteItem(
        id: 'env-none',
        label: 'Switch environment: No environment',
        icon: Icons.circle_outlined,
        section: 'Environments',
        keywords: 'env variables off',
        onSelect: () => EnvironmentActions.setActive(context, ref, null),
      ),
    RqPaletteItem(
      id: 'env-new',
      label: 'New environment',
      icon: Icons.add,
      section: 'Environments',
      keywords: 'env variables create',
      onSelect: () => EnvironmentActions.create(context, ref, activate: true),
    ),
    RqPaletteItem(
      id: 'import',
      label: 'Import…',
      icon: Icons.download_outlined,
      shortcut: keys('⌘O'),
      section: 'Actions',
      keywords: 'postman openapi swagger curl file collection environment reqly',
      onSelect: () => showImportDialog(context),
    ),
    RqPaletteItem(
      id: 'run-project',
      label: 'Run project…',
      icon: Icons.play_circle_outline,
      section: 'Actions',
      keywords: 'runner collection run all requests',
      onSelect: () => openRunner(context, projectId: ref.read(projectIdProvider)),
    ),
    RqPaletteItem(
      id: 'export-project',
      label: 'Export project…',
      icon: Icons.upload_outlined,
      section: 'Actions',
      keywords: 'postman reqly backup share',
      onSelect: () {
        final id = ref.read(projectIdProvider);
        final name =
            (ref.read(projectsProvider).value ?? const <ProjectSummary>[])
                .where((p) => p.project.id == id)
                .firstOrNull
                ?.project
                .name ??
            'Project';
        showExportDialog(context, ProjectExport(id, name));
      },
    ),
    RqPaletteItem(
      id: 'env-manage',
      label: 'Manage environments and globals',
      icon: Icons.tune,
      shortcut: keys('⇧⌘E'),
      section: 'Environments',
      keywords: 'env variables global secrets',
      onSelect: () => EnvironmentActions.manage(context),
    ),
    for (final p in ref.read(projectsProvider).value ?? const <ProjectSummary>[])
      if (p.project.id != ref.read(projectIdProvider))
        RqPaletteItem(
          id: 'project-${p.project.id}',
          label: 'Switch project: ${p.project.name}',
          icon: Icons.folder_special_outlined,
          section: 'Projects',
          keywords: 'workspace',
          onSelect: () => WorkspaceActions.switchProject(ref, p.project.id),
        ),
    RqPaletteItem(
      id: 'project-new',
      label: 'New project',
      icon: Icons.create_new_folder_outlined,
      section: 'Projects',
      keywords: 'workspace create',
      onSelect: () => WorkspaceActions.newProject(context, ref),
    ),
    RqPaletteItem(
      id: 'project-manage',
      label: 'Manage projects',
      icon: Icons.tune,
      section: 'Projects',
      keywords: 'rename delete workspace',
      onSelect: () => ManageProjectsDialog.show(context),
    ),
    RqPaletteItem(
      id: 'history',
      label: 'Show history',
      icon: Icons.history,
      section: 'Go to',
      onSelect: () => ref.read(sidebarViewProvider.notifier).set(SidebarView.history),
    ),
    RqPaletteItem(
      id: 'settings',
      label: 'Settings',
      icon: Icons.settings_outlined,
      shortcut: keys('⌘,'),
      section: 'Go to',
      onSelect: () => context.go('/settings'),
    ),
    RqPaletteItem(
      id: 'shortcuts',
      label: 'Keyboard shortcuts',
      icon: Icons.keyboard_outlined,
      shortcut: keys('⌘/'),
      section: 'Go to',
      keywords: 'keys hotkeys help',
      onSelect: () => showShortcutSheet(context),
    ),
    if (active?.savedRequestId case final id?)
      RqPaletteItem(
        id: 'favourite',
        label: active!.spec.favorite ? 'Remove from favourites' : 'Add to favourites',
        icon: Icons.star_outline_rounded,
        shortcut: keys('⇧⌘F'),
        keywords: 'star pin',
        onSelect: () => WorkspaceActions.toggleFavorite(ref, id),
      ),
  ];

  if (!context.mounted) return;
  return RqCommandPalette.show(
    context,
    items: items,
    leadingFor: (q) => CurlImporter.looksLikeCurl(q)
        ? RqPaletteItem(
            id: 'curl-query',
            label: 'Create request from this cURL command',
            icon: Icons.terminal,
            section: 'cURL',
            onSelect: () => RequestActions.createFromCurl(context, ref, q),
          )
        : null,
    onPaste: (text) {
      if (!CurlImporter.looksLikeCurl(text)) return false;
      return RequestActions.createFromCurl(context, ref, text);
    },
  );
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}
