import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../workspace/folder_picker.dart';

class SaveChoice {
  const SaveChoice(this.name, this.folderId, this.newFolderName, {this.tags = const []});

  final String name;
  final List<String> tags;

  /// Target folder, or the parent of the new folder. Null is the root.
  final String? folderId;
  final String? newFolderName;
}

/// Name and folder picker for saving a request.
class SaveDialog extends ConsumerStatefulWidget {
  const SaveDialog({super.key, this.initialName = '', this.initialFolderId, this.initialTags = const []});

  final String initialName;
  final String? initialFolderId;
  final List<String> initialTags;

  static Future<SaveChoice?> show(
    BuildContext context, {
    String initialName = '',
    String? initialFolderId,
    List<String> initialTags = const [],
  }) => showDialog<SaveChoice>(
    context: context,
    builder: (_) => SaveDialog(initialName: initialName, initialFolderId: initialFolderId, initialTags: initialTags),
  );

  @override
  ConsumerState<SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends ConsumerState<SaveDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  final _newFolder = TextEditingController();
  late String? _folder = widget.initialFolderId;
  late List<String> _tags = widget.initialTags;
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
    Navigator.of(
      context,
    ).pop(SaveChoice(_name.text.trim(), _folder, _creating ? _newFolder.text.trim() : null, tags: _tags));
  }

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final projectId = ref.watch(projectIdProvider);
    final folders = ref.watch(projectTreeProvider(projectId)).value?.flatFolders ?? const [];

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
            FolderPicker(projectId: projectId, selected: _folder, onChanged: (f) => setState(() => _folder = f)),
            const SizedBox(height: RqSpace.xl),
            const RqSectionLabel('Tags'),
            const SizedBox(height: RqSpace.s),
            RqTagInput(
              tags: _tags,
              suggestions: ref.watch(tagCountsProvider).value ?? const [],
              normalize: TagRules.normalize,
              onChanged: (v) => setState(() => _tags = v),
            ),
          ],
        ),
      ),
    );
  }
}
