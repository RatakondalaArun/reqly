import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart' show Collection;
import '../../data/repositories/environment_repository.dart';
import '../../data/secrets/secret_store.dart';
import '../../state/providers.dart';
import '../request/auth_editor.dart';
import 'variables_editor.dart';

enum FolderSettingsTab { auth, variables }

/// Auth and variables of one folder. Changes apply on Save.
Future<void> showFolderSettings(
  BuildContext context,
  WidgetRef ref,
  Collection folder, {
  FolderSettingsTab tab = FolderSettingsTab.auth,
}) async {
  final repo = ref.read(environmentRepositoryProvider);
  final auth = await repo.folderAuth(folder.id);
  final vars = await repo.variables(VarScope.collection, folder.id);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _FolderSettingsDialog(folder: folder, auth: auth, variables: vars, tab: tab),
  );
}

class _FolderSettingsDialog extends ConsumerStatefulWidget {
  const _FolderSettingsDialog({required this.folder, required this.auth, required this.variables, required this.tab});

  final Collection folder;
  final AuthConfig auth;
  final List<Variable> variables;
  final FolderSettingsTab tab;

  @override
  ConsumerState<_FolderSettingsDialog> createState() => _FolderSettingsDialogState();
}

class _FolderSettingsDialogState extends ConsumerState<_FolderSettingsDialog> {
  late FolderSettingsTab _tab = widget.tab;
  late AuthConfig _auth = widget.auth;
  late List<Variable> _vars = widget.variables;
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    final repo = ref.read(environmentRepositoryProvider);
    try {
      await repo.saveVariables(VarScope.collection, widget.folder.id, [
        for (final v in _vars)
          if (v.key.trim().isNotEmpty) v,
      ]);
      await repo.setFolderAuth(widget.folder.id, _auth);
      if (mounted) Navigator.of(context).pop();
    } on SecretStoreUnavailable {
      setState(() {
        _saving = false;
        _error = 'Secret values could not be saved: the system keychain is not available.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final c = RqColors.of(context);
    final count = _vars.where((v) => v.key.trim().isNotEmpty).length;
    final chain = ref.watch(variableChainProvider(widget.folder.id));
    return RqDialog(
      title: 'Folder settings · ${widget.folder.name}',
      width: 640,
      actions: [
        RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
        RqButton(label: 'Save', variant: RqButtonVariant.primary, onPressed: _saving ? null : _save),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RqUnderlineTabs<FolderSettingsTab>(
            tabs: [
              RqSegment(
                FolderSettingsTab.auth,
                'Auth',
                badge: _auth is InheritAuth || _auth is NoAuth ? null : _auth.type,
              ),
              RqSegment(FolderSettingsTab.variables, 'Variables', badge: count > 0 ? '$count' : null),
            ],
            value: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: RqSpace.l),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 220, maxHeight: 420),
            child: SingleChildScrollView(
              child: switch (_tab) {
                FolderSettingsTab.auth => AuthEditor(
                  auth: _auth,
                  onChanged: (a) => setState(() => _auth = a),
                  inheritNote: Text(
                    'Uses the auth of the nearest parent folder that sets one. Requests in this folder set to '
                    'Inherit use what is chosen here; subfolders can override it.',
                    style: t.caption,
                  ),
                ),
                FolderSettingsTab.variables => VariablesEditor(
                  variables: _vars,
                  options: () => variableOptions(chain),
                  onChanged: (v) => setState(() => _vars = v),
                ),
              },
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: RqSpace.m),
            Text(_error!, style: t.caption.copyWith(color: c.danger)),
          ],
        ],
      ),
    );
  }
}
