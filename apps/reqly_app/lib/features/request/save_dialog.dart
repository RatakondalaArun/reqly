import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';

class SaveChoice {
  const SaveChoice(this.name, this.folderId, this.newFolderName);

  final String name;

  /// Target folder, or the parent of the new folder. Null is the root.
  final String? folderId;
  final String? newFolderName;
}

/// Name and folder picker for saving a request.
class SaveDialog extends ConsumerStatefulWidget {
  const SaveDialog({super.key, this.initialName = '', this.initialFolderId});

  final String initialName;
  final String? initialFolderId;

  static Future<SaveChoice?> show(BuildContext context, {String initialName = '', String? initialFolderId}) =>
      showDialog<SaveChoice>(
        context: context,
        builder: (_) => SaveDialog(initialName: initialName, initialFolderId: initialFolderId),
      );

  @override
  ConsumerState<SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends ConsumerState<SaveDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  final _newFolder = TextEditingController();
  late String? _folder = widget.initialFolderId;
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    _newFolder.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty && (!_creating || _newFolder.text.trim().isNotEmpty);

  void _submit() {
    if (!_valid) return;
    Navigator.of(context).pop(SaveChoice(_name.text.trim(), _folder, _creating ? _newFolder.text.trim() : null));
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final tree = ref.watch(workspaceTreeProvider).value;
    final folders = tree?.flatFolders ?? const [];

    Widget folderRow(String? id, String label, int depth, IconData icon) {
      final selected = _folder == id;
      return Semantics(
        selected: selected,
        button: true,
        label: label,
        child: GestureDetector(
          onTap: () => setState(() => _folder = id),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              height: 30,
              padding: EdgeInsets.only(left: RqSpace.m + depth * 14.0, right: RqSpace.m),
              decoration: BoxDecoration(
                color: selected ? c.accentSoft : Colors.transparent,
                borderRadius: RqRadius.mAll,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: selected ? c.accent : c.muted),
                  const SizedBox(width: RqSpace.s),
                  Expanded(
                    child: Text(label, style: t.body.copyWith(color: selected ? c.text : c.muted)),
                  ),
                  if (selected) Icon(Icons.check, size: 14, color: c.accent),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.enter): _submit},
      child: RqDialog(
        title: 'Save request',
        actions: [
          RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
          RqButton(label: 'Save', variant: RqButtonVariant.primary, shortcut: '↵', onPressed: _valid ? _submit : null),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const RqSectionLabel('Name'),
            const SizedBox(height: RqSpace.s),
            RqTextField(
              controller: _name,
              autofocus: true,
              hint: 'List users',
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: RqSpace.xl),
            RqSectionLabel(
              'Folder',
              trailing: RqButton(
                label: _creating ? 'Pick existing' : 'New folder',
                icon: _creating ? null : Icons.create_new_folder_outlined,
                variant: RqButtonVariant.ghost,
                size: RqButtonSize.compact,
                onPressed: () => setState(() => _creating = !_creating),
              ),
            ),
            const SizedBox(height: RqSpace.s),
            if (_creating) ...[
              RqTextField(
                controller: _newFolder,
                autofocus: true,
                hint: 'Folder name',
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: RqSpace.s),
              Text(
                _folder == null
                    ? 'Created at the top level.'
                    : 'Created inside "${folders.where((f) => f.$1.id == _folder).map((f) => f.$1.name).firstOrNull ?? ''}".',
                style: t.caption,
              ),
              const SizedBox(height: RqSpace.s),
            ],
            Container(
              height: 220,
              decoration: BoxDecoration(
                border: Border.all(color: c.line),
                borderRadius: RqRadius.lAll,
              ),
              child: ListView(
                padding: const EdgeInsets.all(RqSpace.xs),
                children: [
                  folderRow(null, tree == null ? 'Workspace' : 'Workspace (top level)', 0, Icons.workspaces_outline),
                  for (final (f, depth) in folders) folderRow(f.id, f.name, depth + 1, Icons.folder_outlined),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
