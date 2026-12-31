import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/repositories/environment_repository.dart';
import '../../data/secrets/secret_store.dart';
import '../../state/providers.dart';
import '../import_export/export_dialog.dart';
import '../shell/app_title_bar.dart';
import '../variables/variables_editor.dart';
import '../workspace/prompt.dart';
import 'environment_actions.dart';

/// Globals and environments of the active project. Edits save as you type.
class EnvironmentsPage extends ConsumerStatefulWidget {
  const EnvironmentsPage({super.key, this.select});

  /// An environment id to open first; null opens the active one.
  final String? select;

  @override
  ConsumerState<EnvironmentsPage> createState() => _EnvironmentsPageState();
}

/// What the right side shows: `global` or an environment id.
const _globals = 'global';

class _EnvironmentsPageState extends ConsumerState<EnvironmentsPage> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final envs = ref.watch(environmentsProvider).value ?? const <EnvironmentSummary>[];
    final active = ref.watch(activeEnvironmentProvider)?.environment.id;
    final globals = ref.watch(globalVariablesProvider).value ?? const [];
    final selected = switch (_selected ?? widget.select ?? active) {
      final id? when id == _globals || envs.any((e) => e.environment.id == id) => id,
      _ => envs.isEmpty ? _globals : envs.first.environment.id,
    };

    Widget navItem({
      required String id,
      required String label,
      required int count,
      Widget? leading,
      bool isActive = false,
    }) {
      final on = id == selected;
      return Semantics(
        selected: on,
        button: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => setState(() => _selected = id),
            child: Container(
              height: 32,
              margin: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: 1),
              padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
              decoration: BoxDecoration(color: on ? c.accentSoft : null, borderRadius: RqRadius.mAll),
              child: Row(
                children: [
                  ?leading,
                  if (leading != null) const SizedBox(width: RqSpace.s),
                  Expanded(
                    child: Text(
                      label,
                      style: t.body.copyWith(fontWeight: on ? FontWeight.w600 : null),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isActive) ...[
                    Text('active', style: t.caption.copyWith(color: c.accent, fontSize: 11)),
                    const SizedBox(width: RqSpace.s),
                  ],
                  Text('$count', style: t.caption.copyWith(color: c.faint)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => context.go('/')},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              AppTitleBar(
                children: [
                  RqIconButton(icon: Icons.arrow_back, tooltip: 'Back (Esc)', onPressed: () => context.go('/')),
                  const SizedBox(width: RqSpace.s),
                  Text('Environments', style: t.bodyStrong),
                ],
              ),
              const KeychainBanner(),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 240,
                      decoration: BoxDecoration(
                        color: c.bg,
                        border: Border(right: BorderSide(color: c.line)),
                      ),
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: RqSpace.m),
                        children: [
                          const Padding(
                            padding: EdgeInsets.fromLTRB(RqSpace.l, RqSpace.s, RqSpace.l, RqSpace.xs),
                            child: RqSectionLabel('Project'),
                          ),
                          navItem(
                            id: _globals,
                            label: 'Globals',
                            count: globals.length,
                            leading: Icon(Icons.public, size: 14, color: c.muted),
                          ),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(RqSpace.l, RqSpace.l, RqSpace.l, RqSpace.xs),
                            child: RqSectionLabel('Environments'),
                          ),
                          for (final e in envs)
                            navItem(
                              id: e.environment.id,
                              label: e.environment.name,
                              count: e.variables,
                              leading: RqColorDot(color: rqSwatchColor(context, e.environment.color)),
                              isActive: e.environment.id == active,
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: RqSpace.xs),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: RqButton(
                                label: 'New environment',
                                icon: Icons.add,
                                size: RqButtonSize.compact,
                                variant: RqButtonVariant.ghost,
                                onPressed: () async {
                                  final id = await EnvironmentActions.create(context, ref);
                                  if (id != null) setState(() => _selected = id);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _ScopeEditor(
                        key: ValueKey(selected),
                        environment: envs.where((e) => e.environment.id == selected).firstOrNull,
                        isActive: selected == active,
                        onDeleted: () => setState(() => _selected = _globals),
                        onDuplicated: (id) => setState(() => _selected = id),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header, variables and preview for globals ([environment] null) or one
/// environment.
class _ScopeEditor extends ConsumerStatefulWidget {
  const _ScopeEditor({
    super.key,
    required this.environment,
    required this.isActive,
    required this.onDeleted,
    required this.onDuplicated,
  });

  final EnvironmentSummary? environment;
  final bool isActive;
  final VoidCallback onDeleted;
  final ValueChanged<String> onDuplicated;

  @override
  ConsumerState<_ScopeEditor> createState() => _ScopeEditorState();
}

class _ScopeEditorState extends ConsumerState<_ScopeEditor> {
  List<Variable>? _draft;
  Timer? _debounce;
  late final EnvironmentRepository _repo = ref.read(environmentRepositoryProvider);
  late final String _project = ref.read(projectIdProvider);

  VarScope get _scope => widget.environment == null ? VarScope.global : VarScope.environment;
  String get _scopeId => widget.environment?.environment.id ?? _project;

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      unawaited(_save());
    }
    super.dispose();
  }

  void _changed(List<Variable> vars) {
    setState(() => _draft = vars);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _save);
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null) return;
    try {
      await _repo.saveVariables(_scope, _scopeId, [
        for (final v in draft)
          if (v.key.trim().isNotEmpty) v,
      ]);
    } on SecretStoreUnavailable {
      if (mounted) {
        RqToaster.of(
          context,
        ).show('Secret values could not be saved: the system keychain is not available.', tone: RqToastTone.danger);
      }
    }
  }

  Future<void> _rename(EnvironmentSummary env) async {
    final name = await promptText(
      context,
      'Rename environment',
      'Name',
      initial: env.environment.name,
      action: 'Rename',
    );
    if (name != null) await _repo.renameEnvironment(env.environment.id, name);
  }

  Future<void> _delete(EnvironmentSummary env) async {
    final ok = await confirmDanger(
      context,
      title: 'Delete ${env.environment.name}?',
      message: 'Its ${env.variables} variables and their secret values are removed. This cannot be undone.',
      action: 'Delete',
    );
    if (!ok) return;
    _debounce?.cancel();
    _draft = null;
    if (widget.isActive) await ref.read(activeEnvironmentIdProvider.notifier).set(null);
    await _repo.deleteEnvironment(env.environment.id);
    widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final env = widget.environment;
    ref.watch(secretStatusProvider); // secret values may arrive later
    final stored = env == null
        ? ref.watch(globalVariablesProvider)
        : ref.watch(environmentVariablesProvider(env.environment.id));
    final vars = _draft ?? stored.value;
    final chain = ref.watch(variableChainProvider(null));

    return ListView(
      padding: const EdgeInsets.fromLTRB(RqSpace.xxxl, RqSpace.xxl, RqSpace.xxxl, RqSpace.xxl),
      children: [
        Row(
          children: [
            if (env != null) ...[
              Tooltip(
                message: 'Colour',
                child: GestureDetector(
                  onTapDown: (d) => showRqMenu(context, d.globalPosition, [
                    for (final name in rqSwatchNames)
                      RqMenuItem(
                        name,
                        () => _repo.setColor(env.environment.id, name),
                        leading: RqColorDot(color: rqSwatchColor(context, name)),
                        checked: env.environment.color == name,
                      ),
                  ]),
                  child: Padding(
                    padding: const EdgeInsets.all(RqSpace.xs),
                    child: RqColorDot(color: rqSwatchColor(context, env.environment.color), size: 12),
                  ),
                ),
              ),
              const SizedBox(width: RqSpace.s),
            ],
            Flexible(
              child: Text(
                env?.environment.name ?? 'Globals',
                style: t.bodyStrong.copyWith(fontSize: 17),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (env != null) ...[
              const SizedBox(width: RqSpace.m),
              if (widget.isActive)
                RqTag('Active', color: c.accent)
              else
                RqButton(
                  label: 'Set active',
                  size: RqButtonSize.compact,
                  onPressed: () => ref.read(activeEnvironmentIdProvider.notifier).set(env.environment.id),
                ),
            ],
            const Spacer(),
            if (env != null) ...[
              RqIconButton(icon: Icons.edit_outlined, tooltip: 'Rename', onPressed: () => _rename(env)),
              RqIconButton(
                icon: Icons.copy_outlined,
                tooltip: 'Duplicate',
                onPressed: () async {
                  await _save();
                  widget.onDuplicated(await _repo.duplicateEnvironment(env.environment.id));
                },
              ),
              RqIconButton(
                icon: Icons.upload_outlined,
                tooltip: 'Export…',
                onPressed: () async {
                  await _save();
                  if (context.mounted) {
                    await showExportDialog(context, EnvironmentExport(env.environment.id, env.environment.name));
                  }
                },
              ),
              RqIconButton(icon: Icons.delete_outline, tooltip: 'Delete', onPressed: () => _delete(env)),
            ],
          ],
        ),
        const SizedBox(height: RqSpace.xs),
        Text(
          env == null
              ? 'Used by every request in this project. Environment, folder and request variables override them.'
              : 'Used while this environment is active. Overrides folder and global variables.',
          style: t.caption,
        ),
        const SizedBox(height: RqSpace.xl),
        if (vars == null)
          const SizedBox(height: 120)
        else
          VariablesEditor(variables: vars, options: () => variableOptions(chain), onChanged: _changed),
        const SizedBox(height: RqSpace.xxl),
        _Precedence(chain: chain, names: [for (final v in vars ?? const <Variable>[]) v.key.trim()]),
      ],
    );
  }
}

/// The precedence order and, for this scope's names, which value a request
/// at the top level would use now.
class _Precedence extends StatelessWidget {
  const _Precedence({required this.chain, required this.names});

  final VariableScopeChain chain;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final shown = {...names.where((n) => n.isNotEmpty)}.take(12).toList();
    return Container(
      padding: const EdgeInsets.all(RqSpace.l),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: RqRadius.lAll,
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RqSectionLabel('Precedence'),
          const SizedBox(height: RqSpace.s),
          Text('Request  ›  Environment  ›  Folder (nearest first)  ›  Global', style: t.body),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: RqSpace.l),
            const RqSectionLabel('Resolves now (top-level request)'),
            const SizedBox(height: RqSpace.s),
            for (final name in shown)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 180,
                      child: Text('{{$name}}', style: t.code, overflow: TextOverflow.ellipsis),
                    ),
                    Expanded(
                      child: switch (chain.explain(name)) {
                        [] => Text('not active', style: t.caption.copyWith(color: c.faint)),
                        [final win, ...] => Text(
                          '${win.shown}   ·   ${scopeLabel(win.scope)}',
                          style: t.code.copyWith(color: c.muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      },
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
