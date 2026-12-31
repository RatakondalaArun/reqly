import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../import_export/export_dialog.dart';
import '../import_export/import_dialog.dart';
import '../runner/runner_page.dart';
import '../shell/shortcut_map.dart';
import '../workspace/workspace_actions.dart';

/// A square with the project's initial, in a colour picked from its id.
class ProjectBadge extends StatelessWidget {
  const ProjectBadge(this.id, this.name, {super.key, this.size = 16});

  final String id;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final color = rqTagColor(c, id);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size / 4)),
      child: Text(
        name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase(),
        style: TextStyle(color: c.panel, fontSize: size * 0.62, fontWeight: FontWeight.w700, height: 1),
      ),
    );
  }
}

/// The project name at the top of the sidebar; opens the project menu.
class ProjectSwitcher extends ConsumerWidget {
  const ProjectSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final active = ref.watch(projectIdProvider);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final current = projects.where((p) => p.project.id == active).firstOrNull;
    final name = current?.project.name ?? '';

    void open(BuildContext context) {
      final box = context.findRenderObject()! as RenderBox;
      showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [
        const RqMenuLabel('Projects'),
        for (final p in projects)
          RqMenuItem(
            p.project.name,
            () => WorkspaceActions.switchProject(ref, p.project.id),
            icon: p.project.id == active ? Icons.check : Icons.folder_special_outlined,
            shortcut: '${p.requests}',
          ),
        const RqMenuDivider(),
        RqMenuItem('New project…', () => WorkspaceActions.newProject(context, ref), icon: Icons.add),
        RqMenuItem('Manage projects…', () => ManageProjectsDialog.show(context), icon: Icons.tune),
        const RqMenuDivider(),
        RqMenuItem('Import…', () => showImportDialog(context), icon: Icons.download_outlined, shortcut: keys('⌘O')),
        if (current != null)
          RqMenuItem(
            'Run project…',
            () => openRunner(context, projectId: current.project.id),
            icon: Icons.play_circle_outline,
          ),
        if (current != null)
          RqMenuItem(
            'Export project…',
            () => showExportDialog(context, ProjectExport(current.project.id, current.project.name)),
            icon: Icons.upload_outlined,
          ),
      ]);
    }

    return Builder(
      builder: (context) => Semantics(
        button: true,
        label: 'Project: $name',
        hint: 'Switch project',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () => open(context),
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            child: Row(
              children: [
                if (current != null) ProjectBadge(current.project.id, name),
                const SizedBox(width: RqSpace.s),
                Flexible(
                  child: Text(name, overflow: TextOverflow.ellipsis, style: t.bodyStrong.copyWith(fontSize: 12.5)),
                ),
                const SizedBox(width: RqSpace.xs),
                Icon(Icons.expand_more, size: 15, color: c.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rename and delete projects; create new ones.
class ManageProjectsDialog extends ConsumerStatefulWidget {
  const ManageProjectsDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog<void>(context: context, builder: (_) => const ManageProjectsDialog());

  @override
  ConsumerState<ManageProjectsDialog> createState() => _ManageProjectsDialogState();
}

class _ManageProjectsDialogState extends ConsumerState<ManageProjectsDialog> {
  String? _renaming;
  String? _confirmDelete;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _saveRename() async {
    final id = _renaming;
    final name = _name.text.trim();
    if (id != null && name.isNotEmpty) await ref.read(projectRepositoryProvider).rename(id, name);
    if (mounted) setState(() => _renaming = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final active = ref.watch(projectIdProvider);
    final deleting = projects.where((p) => p.project.id == _confirmDelete).firstOrNull;

    Widget row(ProjectSummary p) {
      final renaming = _renaming == p.project.id;
      return Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            ProjectBadge(p.project.id, p.project.name, size: 18),
            const SizedBox(width: RqSpace.m),
            if (renaming)
              Expanded(
                child: CallbackShortcuts(
                  bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => setState(() => _renaming = null)},
                  child: RqTextField(
                    controller: _name,
                    autofocus: true,
                    height: 28,
                    semanticLabel: 'Project name',
                    onSubmitted: (_) => _saveRename(),
                  ),
                ),
              )
            else ...[
              Expanded(
                child: Text(
                  p.project.name + (p.project.id == active ? '  ·  active' : ''),
                  overflow: TextOverflow.ellipsis,
                  style: t.body,
                ),
              ),
              Text(
                '${p.folders} folder${p.folders == 1 ? '' : 's'} · ${p.requests} request${p.requests == 1 ? '' : 's'}',
                style: t.caption.copyWith(color: c.faint),
              ),
              const SizedBox(width: RqSpace.m),
              RqIconButton(
                icon: Icons.edit_outlined,
                tooltip: 'Rename ${p.project.name}',
                size: 24,
                onPressed: () => setState(() {
                  _renaming = p.project.id;
                  _name.text = p.project.name;
                }),
              ),
              if (projects.length > 1)
                RqIconButton(
                  icon: Icons.delete_outline,
                  tooltip: 'Delete ${p.project.name}',
                  size: 24,
                  onPressed: () => setState(() => _confirmDelete = p.project.id),
                ),
            ],
          ],
        ),
      );
    }

    return RqDialog(
      title: 'Manage projects',
      width: 520,
      actions: [
        RqButton(
          label: 'New project',
          icon: Icons.add,
          variant: RqButtonVariant.ghost,
          onPressed: () => WorkspaceActions.newProject(context, ref),
        ),
        RqButton(label: 'Done', variant: RqButtonVariant.primary, onPressed: () => Navigator.pop(context)),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Each project has its own folders, requests and tags.', style: t.caption),
          const SizedBox(height: RqSpace.m),
          Container(
            constraints: const BoxConstraints(maxHeight: 300),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line)),
            ),
            child: ListView(shrinkWrap: true, children: [for (final p in projects) row(p)]),
          ),
          if (deleting != null) ...[
            const SizedBox(height: RqSpace.m),
            Container(
              padding: const EdgeInsets.all(RqSpace.m),
              decoration: BoxDecoration(
                color: c.danger.withValues(alpha: 0.06),
                border: Border.all(color: c.danger.withValues(alpha: 0.3)),
                borderRadius: RqRadius.mAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Delete "${deleting.project.name}"? Its ${deleting.folders} folder${deleting.folders == 1 ? '' : 's'} '
                    'and ${deleting.requests} request${deleting.requests == 1 ? '' : 's'} are removed. '
                    'Open tabs stay open as unsaved requests.',
                    style: t.body,
                  ),
                  const SizedBox(height: RqSpace.m),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      RqButton(
                        label: 'Cancel',
                        variant: RqButtonVariant.ghost,
                        size: RqButtonSize.compact,
                        onPressed: () => setState(() => _confirmDelete = null),
                      ),
                      const SizedBox(width: RqSpace.s),
                      RqButton(
                        label: 'Delete project',
                        variant: RqButtonVariant.danger,
                        size: RqButtonSize.compact,
                        onPressed: () async {
                          setState(() => _confirmDelete = null);
                          await WorkspaceActions.deleteProject(ref, deleting.project.id);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
