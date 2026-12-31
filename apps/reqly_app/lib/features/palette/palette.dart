import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/environment_repository.dart';
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../environments/environment_actions.dart';
import '../import_export/export_dialog.dart';
import '../import_export/import_dialog.dart';
import '../request/request_actions.dart';
import '../request/request_editor.dart';
import '../sidebar/project_switcher.dart';
import '../workspace/workspace_actions.dart';

/// Opens the command palette with every command and saved request.
Future<void> openPalette(BuildContext context, WidgetRef ref) {
  final tabs = ref.read(tabsProvider.notifier);
  final active = ref.read(activeTabProvider);
  final tree = ref.read(workspaceTreeProvider).value;
  final theme = ref.read(themeModeProvider.notifier);

  final items = <RqPaletteItem>[
    RqPaletteItem(
      id: 'new',
      label: 'New request',
      icon: Icons.add,
      shortcut: '⌘N',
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
        shortcut: '⌘↵',
        onSelect: () => tabs.send(active.id),
      ),
      RqPaletteItem(
        id: 'save',
        label: active.isQuick ? 'Save request…' : 'Save changes',
        icon: Icons.bookmark_border,
        shortcut: '⌘S',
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
        id: 'close',
        label: 'Close tab',
        icon: Icons.close,
        shortcut: '⌘W',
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
      shortcut: '⌘O',
      section: 'Actions',
      keywords: 'postman openapi swagger curl file collection environment reqly',
      onSelect: () => showImportDialog(context),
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
      shortcut: '⇧⌘E',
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
      shortcut: '⌘,',
      section: 'Go to',
      onSelect: () => context.go('/settings'),
    ),
    if (tree != null)
      for (final r in tree.allRequests)
        RqPaletteItem(
          id: 'req-${r.id}',
          label: r.name,
          method: r.method,
          detail: r.url,
          section: 'Requests',
          onSelect: () => tabs.openSaved(WorkspaceRepository.specOf(r)),
        ),
  ];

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
