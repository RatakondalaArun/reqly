import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/transfer_repository.dart';
import '../../data/secrets/secret_store.dart';
import '../../platform/files.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../workspace/workspace_actions.dart';
import 'report.dart';

enum ImportTab { curl, file }

/// The Import dialog: paste cURL, or choose a Postman, OpenAPI or Reqly file.
/// Nothing is written until Import is pressed; nothing is ever sent or run.
Future<void> showImportDialog(BuildContext context, {ImportTab tab = ImportTab.file}) => showDialog<void>(
  context: context,
  builder: (_) => _ImportDialog(tab: tab),
);

typedef ImportParser = Future<Bundle> Function(String text, OpenApiGrouping grouping);

/// Parses off the UI isolate so a large file never blocks the window.
/// Tests replace it with a direct call.
final importParserProvider = Provider<ImportParser>(
  (ref) =>
      (text, grouping) => Isolate.run(() => importText(text, grouping: grouping)),
);

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog({required this.tab});

  final ImportTab tab;

  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

/// `null` target project id means "new project".
class _ImportDialogState extends ConsumerState<_ImportDialog> {
  late ImportTab _tab = widget.tab;

  // cURL
  final _curl = TextEditingController();
  CurlImportResult? _curlResult;
  String? _curlError;
  bool _moveSecret = true;

  // File
  String? _fileName;
  int? _fileSize;
  String? _text;
  bool _pasting = false;
  final _paste = TextEditingController();
  Bundle? _bundle;
  String? _error;
  bool _busy = false;
  OpenApiGrouping _grouping = OpenApiGrouping.tags;
  String? _targetProject;
  bool _newProject = true;

  @override
  void dispose() {
    _curl.dispose();
    _paste.dispose();
    super.dispose();
  }

  void _parseCurl(String text) {
    setState(() {
      _curlResult = null;
      _curlError = null;
      if (text.trim().isEmpty) return;
      if (!CurlImporter.looksLikeCurl(text)) {
        _curlError = 'Paste a command that starts with curl.';
        return;
      }
      try {
        _curlResult = CurlImporter.parse(text);
      } on FormatException catch (e) {
        _curlError = e.message;
      }
    });
  }

  void _openCurl() {
    final result = _curlResult;
    if (result == null) return;
    var spec = result.spec;
    final field = SecretFields.find(spec);
    if (field != null && _moveSecret) spec = SecretFields.moveToVariable(spec, field, field.suggestedName);
    ref.read(tabsProvider.notifier).newTab(spec);
    Navigator.of(context).pop();
  }

  Future<void> _choose() async {
    final file = await ref.read(fileAccessProvider).pickImportFile();
    if (file == null || !mounted) return;
    setState(() {
      _fileName = file.name;
      _fileSize = file.size;
      _bundle = null;
      _error = null;
      _pasting = false;
    });
    if (file.size > ImportLimits.maxBytes) {
      setState(() => _error = 'This file is too large to import. The limit is 20 MB.');
      return;
    }
    try {
      _text = await file.read();
    } on Object {
      if (mounted) setState(() => _error = 'The file could not be read as text.');
      return;
    }
    await _parse();
  }

  Future<void> _parsePasted() async {
    setState(() {
      _fileName = 'Pasted text';
      _fileSize = _paste.text.length;
      _text = _paste.text;
      _pasting = false;
    });
    await _parse();
  }

  Future<void> _parse() async {
    final text = _text;
    if (text == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bundle = await ref.read(importParserProvider)(text, _grouping);
      if (!mounted) return;
      setState(() {
        _bundle = bundle;
        _busy = false;
        // Environments go into a project that exists; collections default to a new one.
        _newProject = bundle.format.hasRequests && bundle.format != BundleFormat.reqly;
        _targetProject ??= ref.read(projectIdProvider);
      });
    } on ImportException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
          _bundle = null;
        });
      }
    }
  }

  Future<void> _import() async {
    final bundle = _bundle;
    if (bundle == null) return;
    setState(() => _busy = true);
    final target = _newProject
        ? ImportTarget.newProject(bundle.name)
        : ImportTarget.project(_targetProject ?? ref.read(projectIdProvider));
    try {
      final result = await ref.read(transferRepositoryProvider).apply(bundle, target);
      if (!mounted) return;
      final toaster = RqToaster.of(context);
      final reportContext = Navigator.of(context, rootNavigator: true).context;
      Navigator.of(context).pop();
      if (result.projectId != ref.read(projectIdProvider)) await WorkspaceActions.switchProject(ref, result.projectId);
      final projects = ref.read(projectsProvider).value ?? const [];
      final projectName =
          projects.where((p) => p.project.id == result.projectId).firstOrNull?.project.name ?? bundle.name;
      final unsupported = bundle.issues.where((i) => i.severity == IssueSeverity.unsupported).length;
      final what = bundle.format.hasRequests
          ? 'Imported ${result.requests} requests into $projectName'
          : 'Imported ${result.environmentIds.length} environment into $projectName';
      toaster.show(
        unsupported == 0 ? what : '$what · $unsupported ${unsupported == 1 ? 'item' : 'items'} unsupported',
        tone: unsupported == 0 ? RqToastTone.success : RqToastTone.warning,
        duration: const Duration(seconds: 8),
        actions: [
          RqToastAction(
            'Show report',
            () => showReportDialog(reportContext, 'Import report · ${bundle.name}', bundle.issues),
          ),
        ],
      );
    } on SecretStoreUnavailable {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Secret values could not be saved: the system keychain is not available. Nothing was imported.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle;
    final String cta;
    VoidCallback? onCta;
    if (_tab == ImportTab.curl) {
      cta = 'Open in new tab';
      onCta = _curlResult == null ? null : _openCurl;
    } else {
      cta = switch (bundle) {
        null => 'Import',
        Bundle(format: BundleFormat.postmanEnvironment) => 'Import environment',
        Bundle(format: BundleFormat.openApi) => 'Import ${bundle.requestCount} operations',
        _ => 'Import ${bundle.requestCount} requests',
      };
      onCta = bundle == null || _busy ? null : _import;
    }
    return RqDialog(
      title: 'Import',
      width: 640,
      actions: [
        if (_tab == ImportTab.file && (_error != null || bundle != null))
          RqButton(label: 'Choose another file', variant: RqButtonVariant.ghost, onPressed: _choose),
        RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
        RqButton(label: cta, variant: RqButtonVariant.primary, onPressed: onCta, loading: _busy),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RqUnderlineTabs<ImportTab>(
            tabs: const [RqSegment(ImportTab.curl, 'cURL'), RqSegment(ImportTab.file, 'File')],
            value: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: RqSpace.l),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 460),
            child: SingleChildScrollView(child: _tab == ImportTab.curl ? _curlTab(context) : _fileTab(context)),
          ),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Text(text, style: RqText.of(context).caption);

  Widget _curlTab(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final result = _curlResult;
    final field = result == null ? null : SecretFields.find(result.spec);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 120,
          child: RqTextField(
            controller: _curl,
            mono: true,
            maxLines: null,
            autofocus: true,
            hint: "curl -X POST 'https://api.example.com/login' -H 'Content-Type: application/json' …",
            semanticLabel: 'cURL command',
            onChanged: _parseCurl,
          ),
        ),
        const SizedBox(height: RqSpace.s),
        _note(context, 'Tip: paste cURL straight into the URL bar too. Nothing is sent until you press Send.'),
        if (_curlError != null) ...[
          const SizedBox(height: RqSpace.m),
          Text(_curlError!, style: t.caption.copyWith(color: c.danger)),
        ],
        if (result != null) ...[
          const SizedBox(height: RqSpace.l),
          const RqSectionLabel('Parsed request'),
          const SizedBox(height: RqSpace.s),
          Row(
            children: [
              RqMethodBadge(result.spec.method.label),
              const SizedBox(width: RqSpace.s),
              Expanded(
                child: Text(result.spec.url, style: t.code, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: RqSpace.s),
          Text(result.summary, style: t.caption),
          if (field != null) ...[
            const SizedBox(height: RqSpace.m),
            Container(
              padding: const EdgeInsets.all(RqSpace.m),
              decoration: BoxDecoration(color: c.warning.withValues(alpha: 0.10), borderRadius: RqRadius.mAll),
              child: Row(
                children: [
                  Checkbox(
                    value: _moveSecret,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => setState(() => _moveSecret = v ?? false),
                    semanticLabel: 'Move to a secret variable',
                  ),
                  Expanded(
                    child: Text(
                      'The body has a ${field.key}. Move it to a secret variable {{${field.suggestedName}}}? '
                      'Its value is then kept in the keychain.',
                      style: t.caption.copyWith(color: c.text),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (result.issues.isNotEmpty) ...[
            const SizedBox(height: RqSpace.m),
            RqCompatReport(rows: reportRows(result.issues)),
          ],
        ],
      ],
    );
  }

  Widget _fileTab(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final bundle = _bundle;
    if (_fileName == null && !_pasting) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RqFileDropZone(
            onChoose: _choose,
            onPaste: () => setState(() => _pasting = true),
            detail: 'Postman collection or environment · OpenAPI 3.0/3.1 (JSON, YAML) · Reqly export · up to 20 MB',
          ),
          const SizedBox(height: RqSpace.m),
          _note(
            context,
            'Nothing runs on import. Scripts are kept, never executed. Nothing is saved until you press Import.',
          ),
        ],
      );
    }
    if (_pasting) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 220,
            child: RqTextField(
              controller: _paste,
              mono: true,
              maxLines: null,
              autofocus: true,
              hint: 'Paste a Postman collection, OpenAPI spec or Reqly export',
              semanticLabel: 'File contents',
            ),
          ),
          const SizedBox(height: RqSpace.m),
          Align(
            alignment: Alignment.centerRight,
            child: RqButton(label: 'Read', onPressed: _parsePasted),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.description_outlined, size: 18, color: c.muted),
            const SizedBox(width: RqSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_fileName!, style: t.bodyStrong, overflow: TextOverflow.ellipsis),
                  Text(bundle == null ? _size(_fileSize ?? 0) : _summary(bundle), style: t.caption),
                ],
              ),
            ),
            if (bundle != null)
              Text(
                'Valid',
                style: t.caption.copyWith(color: c.success, fontWeight: FontWeight.w600),
              ),
          ],
        ),
        if (_busy && bundle == null) ...[
          const SizedBox(height: RqSpace.l),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_error != null) ...[
          const SizedBox(height: RqSpace.m),
          Container(
            padding: const EdgeInsets.all(RqSpace.m),
            decoration: BoxDecoration(color: c.danger.withValues(alpha: 0.08), borderRadius: RqRadius.mAll),
            child: Text(_error!, style: t.body.copyWith(color: c.danger)),
          ),
        ],
        if (bundle != null) ...[
          if (bundle.format == BundleFormat.openApi) ...[
            const SizedBox(height: RqSpace.l),
            Row(
              children: [
                Text('Group requests by', style: t.body),
                const SizedBox(width: RqSpace.m),
                RqSegmented<OpenApiGrouping>(
                  semanticLabel: 'Group requests by',
                  segments: const [RqSegment(OpenApiGrouping.tags, 'Tags'), RqSegment(OpenApiGrouping.paths, 'Paths')],
                  value: _grouping,
                  onChanged: (g) {
                    setState(() => _grouping = g);
                    _parse();
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: RqSpace.l),
          const RqSectionLabel('Compatibility report'),
          const SizedBox(height: RqSpace.s),
          RqCompatReport(rows: reportRows(bundle.issues)),
          const SizedBox(height: RqSpace.l),
          const RqSectionLabel('Into project'),
          const SizedBox(height: RqSpace.s),
          _targetPicker(context, bundle),
        ],
      ],
    );
  }

  Widget _targetPicker(BuildContext context, Bundle bundle) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final current = _targetProject ?? ref.read(projectIdProvider);
    final label = _newProject
        ? 'New project: ${bundle.name}'
        : projects.where((p) => p.project.id == current).firstOrNull?.project.name ?? '';
    return Builder(
      builder: (context) => Semantics(
        button: true,
        label: 'Into project: $label',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () {
            final box = context.findRenderObject()! as RenderBox;
            showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [
              if (bundle.format.hasRequests)
                RqMenuItem(
                  'New project: ${bundle.name}',
                  () => setState(() => _newProject = true),
                  icon: Icons.add,
                  checked: _newProject,
                ),
              for (final p in projects)
                RqMenuItem(
                  p.project.name,
                  () => setState(() {
                    _newProject = false;
                    _targetProject = p.project.id;
                  }),
                  icon: Icons.folder_special_outlined,
                  checked: !_newProject && p.project.id == current,
                ),
            ]);
          },
          child: Container(
            height: RqSize.control,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: RqRadius.mAll,
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: t.body, overflow: TextOverflow.ellipsis),
                ),
                Icon(Icons.expand_more, size: 16, color: c.faint),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _summary(Bundle b) => switch (b.format) {
    BundleFormat.postmanEnvironment => '${b.formatLabel} · ${b.environments.single.variables.length} variables',
    BundleFormat.openApi => '${b.formatLabel} · ${b.requestCount} operations · ${b.environments.length} environments',
    _ =>
      '${b.formatLabel} · ${b.requestCount} requests'
          '${b.environments.isEmpty ? '' : ' · ${b.environments.length} environments'}',
  };

  static String _size(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
