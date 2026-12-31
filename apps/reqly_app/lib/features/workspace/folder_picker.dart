import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';

/// A list of a project's folders to pick one from. Null is the project root.
class FolderPicker extends ConsumerWidget {
  const FolderPicker({
    super.key,
    required this.projectId,
    required this.selected,
    required this.onChanged,
    this.disabled = const {},
    this.current,
    this.height = 220,
  });

  final String projectId;
  final String? selected;
  final ValueChanged<String?> onChanged;

  /// Folders that cannot be picked (a folder being moved and its subfolders).
  final Set<String> disabled;

  /// Marked "current": where the item is now.
  final String? current;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final tree = ref.watch(projectTreeProvider(projectId)).value;
    final folders = tree?.flatFolders ?? const [];
    final projectName =
        ref.watch(projectsProvider).value?.where((p) => p.project.id == projectId).firstOrNull?.project.name ??
        'Project';

    Widget row(String? id, String label, int depth, IconData icon) {
      final isSelected = selected == id;
      final off = id != null && disabled.contains(id);
      return Semantics(
        selected: isSelected,
        button: true,
        enabled: !off,
        label: label,
        child: GestureDetector(
          onTap: off ? null : () => onChanged(id),
          child: MouseRegion(
            cursor: off ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
            child: Container(
              height: 30,
              padding: EdgeInsets.only(left: RqSpace.m + depth * 14.0, right: RqSpace.m),
              decoration: BoxDecoration(
                color: isSelected ? c.accentSoft : Colors.transparent,
                borderRadius: RqRadius.mAll,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: off ? c.faint : (isSelected ? c.accent : c.muted)),
                  const SizedBox(width: RqSpace.s),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(color: off ? c.faint : (isSelected ? c.text : c.muted)),
                    ),
                  ),
                  if (current == id) Text('current', style: t.caption.copyWith(color: c.faint)),
                  if (isSelected) ...[const SizedBox(width: RqSpace.s), Icon(Icons.check, size: 14, color: c.accent)],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: height,
      decoration: BoxDecoration(
        border: Border.all(color: c.line),
        borderRadius: RqRadius.lAll,
      ),
      child: ListView(
        padding: const EdgeInsets.all(RqSpace.xs),
        children: [
          row(null, '$projectName (top level)', 0, Icons.workspaces_outline),
          for (final (f, depth) in folders) row(f.id, f.name, depth + 1, Icons.folder_outlined),
        ],
      ),
    );
  }
}

/// A project chooser shown as a button with a menu.
class ProjectDropdown extends ConsumerWidget {
  const ProjectDropdown({super.key, required this.projectId, required this.onChanged});

  final String projectId;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final name = projects.where((p) => p.project.id == projectId).firstOrNull?.project.name ?? '';
    return Builder(
      builder: (context) => Semantics(
        button: true,
        label: 'Project: $name',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () {
            final box = context.findRenderObject()! as RenderBox;
            showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [
              for (final p in projects)
                RqMenuItem(
                  p.project.name,
                  () => onChanged(p.project.id),
                  icon: p.project.id == projectId ? Icons.check : Icons.folder_special_outlined,
                ),
            ]);
          },
          child: Container(
            height: RqSize.control,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            decoration: BoxDecoration(
              color: c.raised,
              border: Border.all(color: c.line),
              borderRadius: RqRadius.mAll,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(name, style: t.body, overflow: TextOverflow.ellipsis),
                ),
                Icon(Icons.expand_more, size: 16, color: c.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where to move something: a project and a folder in it.
class MoveTarget {
  const MoveTarget(this.projectId, this.folderId);

  final String projectId;
  final String? folderId;
}

/// "Move to…": project and folder picker.
class MoveDialog extends ConsumerStatefulWidget {
  const MoveDialog({
    super.key,
    required this.title,
    required this.projectId,
    required this.currentFolderId,
    this.disabled = const {},
  });

  final String title;
  final String projectId;
  final String? currentFolderId;

  /// Folders that cannot be the target (only in [projectId]).
  final Set<String> disabled;

  static Future<MoveTarget?> show(
    BuildContext context, {
    required String title,
    required String projectId,
    required String? currentFolderId,
    Set<String> disabled = const {},
  }) => showDialog<MoveTarget>(
    context: context,
    builder: (_) =>
        MoveDialog(title: title, projectId: projectId, currentFolderId: currentFolderId, disabled: disabled),
  );

  @override
  ConsumerState<MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends ConsumerState<MoveDialog> {
  late String _project = widget.projectId;
  late String? _folder = widget.currentFolderId;

  bool get _changed => _project != widget.projectId || _folder != widget.currentFolderId;

  void _submit() {
    if (_changed) Navigator.of(context).pop(MoveTarget(_project, _folder));
  }

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final same = _project == widget.projectId;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter): _submit},
      child: Focus(
        autofocus: true,
        child: RqDialog(
          title: widget.title,
          actions: [
            RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
            RqButton(label: 'Move', variant: RqButtonVariant.primary, onPressed: _changed ? _submit : null),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Pick a project and folder.', style: t.caption),
              const SizedBox(height: RqSpace.m),
              ProjectDropdown(
                projectId: _project,
                onChanged: (p) => setState(() {
                  _project = p;
                  _folder = null;
                }),
              ),
              const SizedBox(height: RqSpace.m),
              FolderPicker(
                projectId: _project,
                selected: _folder,
                current: same ? widget.currentFolderId : '\u0000',
                disabled: same ? widget.disabled : const {},
                onChanged: (f) => setState(() => _folder = f),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
