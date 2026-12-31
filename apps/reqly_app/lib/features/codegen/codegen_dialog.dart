import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';
import '../workspace/prompt.dart';

/// The last language picked, so the dialog opens on it next time.
class CodeLanguageController extends Notifier<CodeLanguage> {
  @override
  CodeLanguage build() => CodeLanguage.curl;

  // ignore: use_setters_to_change_properties
  void set(CodeLanguage l) => state = l;
}

final codeLanguageProvider = NotifierProvider<CodeLanguageController, CodeLanguage>(CodeLanguageController.new);

/// Generated code for [spec], or null when it cannot be built (no URL).
Future<({String code, List<String> envNames})?> generateCode(
  WidgetRef ref,
  RequestSpec spec,
  CodeLanguage language, {
  bool includeSecrets = false,
}) async {
  final inherited = await ref.read(workspaceRepositoryProvider).inheritedAuth(spec.collectionId);
  try {
    final r = CodeGenerator.resolve(
      RequestBuilder(defaults: ref.read(defaultSettingsProvider)),
      spec,
      ref.read(variableChainProvider(spec.collectionId)),
      inheritedAuth: inherited,
      includeSecrets: includeSecrets,
    );
    return (
      code: CodeGenerator.generate(r.request, language, secrets: r.secrets),
      envNames: r.secrets?.usedIn(r.request) ?? const <String>[],
    );
  } on RequestBuildException {
    return null;
  }
}

Future<void> showCodegenDialog(BuildContext context, RequestSpec spec) => showDialog<void>(
  context: context,
  builder: (_) => _CodegenDialog(spec: spec),
);

class _CodegenDialog extends ConsumerStatefulWidget {
  const _CodegenDialog({required this.spec});

  final RequestSpec spec;

  @override
  ConsumerState<_CodegenDialog> createState() => _CodegenDialogState();
}

class _CodegenDialogState extends ConsumerState<_CodegenDialog> {
  bool _secrets = false;
  ({String code, List<String> envNames})? _out;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _build();
  }

  Future<void> _build() async {
    final out = await generateCode(ref, widget.spec, ref.read(codeLanguageProvider), includeSecrets: _secrets);
    if (!mounted) return;
    setState(() {
      _out = out;
      _failed = out == null;
    });
  }

  Future<void> _toggleSecrets(bool on) async {
    if (on) {
      final ok = await confirmDanger(
        context,
        title: 'Include secret values?',
        message:
            'The code will contain secret values in plain text. Anyone who sees it, or a file or chat you paste it '
            'into, can read them.',
        action: 'Include secrets',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _secrets = on);
    await _build();
  }

  Future<void> _copy() async {
    final code = _out?.code;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    final toaster = RqToaster.of(context);
    Navigator.of(context).pop();
    toaster.show('Copied ${ref.read(codeLanguageProvider).label} code', duration: const Duration(seconds: 2));
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final language = ref.watch(codeLanguageProvider);
    final env = ref.watch(activeEnvironmentProvider);
    final out = _out;
    final names = out?.envNames ?? const [];
    return RqDialog(
      title: 'Generate code · ${widget.spec.displayName}',
      width: 680,
      actions: [
        RqButton(label: 'Close', variant: RqButtonVariant.ghost, onPressed: () => Navigator.of(context).pop()),
        RqButton(label: 'Copy', variant: RqButtonVariant.primary, onPressed: out == null ? null : _copy),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: RqSpace.m,
            runSpacing: RqSpace.s,
            children: [
              RqSegmented<CodeLanguage>(
                semanticLabel: 'Language',
                segments: [for (final l in CodeLanguage.values) RqSegment(l, l.label)],
                value: language,
                onChanged: (l) {
                  ref.read(codeLanguageProvider.notifier).set(l);
                  _build();
                },
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Include secret values', style: t.caption),
                  const SizedBox(width: RqSpace.s),
                  RqSwitch(label: 'Include secret values', value: _secrets, onChanged: _toggleSecrets),
                ],
              ),
            ],
          ),
          const SizedBox(height: RqSpace.m),
          Container(
            constraints: const BoxConstraints(maxHeight: 380, minHeight: 120),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: RqRadius.mAll,
              border: Border.all(color: c.line),
            ),
            child: _failed
                ? Center(child: Text('Enter a valid URL first.', style: t.caption))
                : out == null
                ? const Center(child: LinearProgressIndicator(minHeight: 2))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(RqSpace.m),
                    scrollDirection: Axis.vertical,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(out.code, style: t.code.copyWith(height: 1.55)),
                    ),
                  ),
          ),
          const SizedBox(height: RqSpace.s),
          Text(
            'Built from the request as it would be sent'
            '${env == null ? '' : ' in ${env.environment.name}'}. '
            '${_secrets
                ? 'Secret values are written in the code.'
                : names.isEmpty
                ? 'No secrets are used.'
                : '${names.length} secret${names.length == 1 ? ' is' : 's are'} read from ${names.join(', ')}.'}',
            style: t.caption.copyWith(color: _secrets ? c.danger : null),
          ),
        ],
      ),
    );
  }
}
