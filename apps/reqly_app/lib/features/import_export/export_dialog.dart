import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/transfer_repository.dart';
import '../../platform/files.dart';
import '../../state/providers.dart';
import '../workspace/prompt.dart';

/// What is being exported.
sealed class ExportSource {
  const ExportSource(this.name);

  final String name;
}

class FolderExport extends ExportSource {
  const FolderExport(this.projectId, this.folderId, super.name);

  final String projectId;
  final String folderId;
}

class ProjectExport extends ExportSource {
  const ProjectExport(this.projectId, super.name);

  final String projectId;
}

class EnvironmentExport extends ExportSource {
  const EnvironmentExport(this.environmentId, super.name);

  final String environmentId;
}

enum ExportFormat { reqly, postmanCollection, postmanEnvironment }

Future<void> showExportDialog(BuildContext context, ExportSource source) => showDialog<void>(
  context: context,
  builder: (_) => _ExportDialog(source: source),
);

class _ExportDialog extends ConsumerStatefulWidget {
  const _ExportDialog({required this.source});

  final ExportSource source;

  @override
  ConsumerState<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends ConsumerState<_ExportDialog> {
  late ExportFormat _format = widget.source is EnvironmentExport ? ExportFormat.postmanEnvironment : ExportFormat.reqly;
  bool _secrets = false;
  bool _busy = false;
  Bundle? _bundle;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final transfer = ref.read(transferRepositoryProvider);
    final bundle = switch (widget.source) {
      FolderExport(:final projectId, :final folderId) => await transfer.exportFolder(projectId, folderId),
      ProjectExport(:final projectId) => await transfer.exportProject(projectId),
      EnvironmentExport(:final environmentId, :final name) => Bundle(
        format: BundleFormat.reqly,
        formatLabel: 'Reqly',
        name: name,
        environments: [await transfer.exportEnvironment(environmentId)],
      ),
    };
    if (mounted) setState(() => _bundle = bundle);
  }

  Future<void> _toggleSecrets(bool on) async {
    if (!on) return setState(() => _secrets = false);
    final count = _bundle?.secretCount ?? 0;
    final ok = await confirmDanger(
      context,
      title: 'Include secret values?',
      message:
          'The exported file will contain $count secret ${count == 1 ? 'value' : 'values'} in plain text. Anyone '
          'with the file can read them. Only share it with people who should have these credentials.',
      action: 'Include secrets',
    );
    if (ok && mounted) setState(() => _secrets = true);
  }

  String _fileName() {
    final base = widget.source.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-').trim();
    return switch (_format) {
      ExportFormat.reqly => '$base.reqly.json',
      ExportFormat.postmanCollection => '$base.postman_collection.json',
      ExportFormat.postmanEnvironment => '$base.postman_environment.json',
    };
  }

  Future<void> _export() async {
    final bundle = _bundle;
    if (bundle == null) return;
    final files = ref.read(fileAccessProvider);
    final path = await files.saveLocation(_fileName());
    if (path == null || !mounted) return;
    setState(() => _busy = true);
    final text = switch (_format) {
      ExportFormat.reqly => ReqlyExporter.export(bundle, includeSecrets: _secrets),
      ExportFormat.postmanCollection => PostmanCollectionExporter.export(bundle, includeSecrets: _secrets),
      ExportFormat.postmanEnvironment => PostmanEnvironmentExporter.export(
        bundle.environments.single,
        includeSecrets: _secrets,
      ),
    };
    try {
      await files.writeText(path, text);
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'The file could not be written to $path.';
        });
      }
      return;
    }
    if (!mounted) return;
    final toaster = RqToaster.of(context);
    Navigator.of(context).pop();
    toaster.show('Exported ${widget.source.name}', detail: path, tone: RqToastTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final bundle = _bundle;
    final isEnv = widget.source is EnvironmentExport;
    final secrets = bundle?.secretCount ?? 0;

    Widget option(ExportFormat f, String title, String detail) {
      final on = f == _format;
      return Semantics(
        selected: on,
        button: true,
        label: title,
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () => setState(() => _format = f),
          child: Container(
            margin: const EdgeInsets.only(bottom: RqSpace.s),
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.s + 2),
            decoration: BoxDecoration(
              borderRadius: RqRadius.mAll,
              border: Border.all(color: on ? c.accent : c.line),
              color: on ? c.accentSoft : null,
            ),
            child: Row(
              children: [
                Icon(
                  on ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 16,
                  color: on ? c.accent : c.faint,
                ),
                const SizedBox(width: RqSpace.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.bodyStrong),
                      Text(detail, style: t.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RqDialog(
      title: 'Export · ${widget.source.name}',
      width: 520,
      actions: [
        RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
        RqButton(
          label: 'Export…',
          variant: RqButtonVariant.primary,
          loading: _busy,
          onPressed: bundle == null || _busy ? null : _export,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const RqSectionLabel('Format'),
          const SizedBox(height: RqSpace.s),
          if (isEnv) ...[
            option(ExportFormat.postmanEnvironment, 'Postman environment', 'Opens in Postman and Reqly'),
            option(ExportFormat.reqly, 'Reqly', 'Keeps the colour'),
          ] else ...[
            option(ExportFormat.reqly, 'Reqly', 'Everything: folders, auth, variables, tags, scripts'),
            option(ExportFormat.postmanCollection, 'Postman Collection v2.1', PostmanCollectionExporter.losses),
          ],
          const SizedBox(height: RqSpace.m),
          Row(
            children: [
              RqSwitch(
                label: 'Include secret values',
                value: _secrets,
                onChanged: secrets == 0 ? null : _toggleSecrets,
              ),
              const SizedBox(width: RqSpace.s),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Include secret values', style: t.bodyStrong),
                    Text(
                      secrets == 0
                          ? 'There are no secret variables here.'
                          : _secrets
                          ? '$secrets secret values will be written in plain text'
                          : 'Off: $secrets secret variables are exported empty and marked secret',
                      style: t.caption.copyWith(color: _secrets ? c.danger : null),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: RqSpace.m),
          if (bundle == null)
            const LinearProgressIndicator(minHeight: 2)
          else
            Text(
              isEnv
                  ? '${bundle.environments.single.variables.length} variables'
                  : '${bundle.requestCount} requests · ${bundle.folderCount} folders · ${bundle.variableCount} variables'
                        '${bundle.environments.isEmpty ? '' : ' · ${bundle.environments.length} environments'}',
              style: t.caption,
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
