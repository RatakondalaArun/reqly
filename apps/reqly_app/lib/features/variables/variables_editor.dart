import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';
import '../workspace/prompt.dart';
import 'variable_actions.dart';

List<RqKvRow> variableRows(List<Variable> vars) => [
  for (final v in vars)
    RqKvRow(
      id: v.id,
      key: v.key,
      value: v.value ?? '',
      enabled: v.enabled,
      secret: v.secret,
      unavailable: v.secret && v.value == null,
    ),
];

/// Rows back to variables. A secret left empty while its value is
/// unavailable stays null, so the stored value is kept.
List<Variable> rowsToVariables(List<RqKvRow> rows) => [
  for (final r in rows)
    Variable(
      id: r.id,
      key: r.key,
      value: r.secret && r.unavailable && r.value.isEmpty ? null : r.value,
      enabled: r.enabled,
      secret: r.secret,
    ),
];

/// Short scope names for autocomplete.
String scopeShort(ScopeKind kind) => switch (kind) {
  ScopeKind.local => 'request',
  ScopeKind.environment => 'env',
  ScopeKind.collection => 'folder',
  ScopeKind.global => 'global',
};

/// Names for `{{` autocomplete: [chain]'s winners, then [local] variables,
/// then dynamic values.
List<RqVariableOption> variableOptions(VariableScopeChain chain, [List<Variable> local = const []]) {
  final out = <String, RqVariableOption>{};
  for (final v in local) {
    if (!v.enabled || v.key.trim().isEmpty) continue;
    out[v.key.trim()] = RqVariableOption(
      v.key.trim(),
      scope: 'request',
      value: v.secret ? maskSecret(v.value ?? '') : (v.value ?? ''),
    );
  }
  for (final e in chain.entries) {
    out.putIfAbsent(e.name, () => RqVariableOption(e.name, scope: scopeShort(e.scope.kind), value: e.shown));
  }
  for (final d in VariableScopeChain.dynamicNames) {
    out.putIfAbsent(d, () => RqVariableOption(d, scope: 'dynamic', value: 'generated'));
  }
  return out.values.toList();
}

String scopeLabel(VariableScope s) => switch (s.kind) {
  ScopeKind.local => 'Request',
  ScopeKind.environment => s.label ?? 'Environment',
  ScopeKind.collection => 'Folder ${s.label ?? ''}'.trim(),
  ScopeKind.global => 'Global',
};

/// The card for `{{name}}` in [tabId]'s request: [chain] plus the request's
/// own variables. A defined value can be changed where it is stored; an
/// undefined name can be added to a scope. Dynamic names (`$uuid`) are
/// read-only.
Widget variableCard(
  WidgetRef ref,
  String name,
  VariableScopeChain chain,
  RqVariableCardContext card, {
  required String tabId,
  List<Variable> local = const [],
}) {
  if (name.startsWith(r'$')) {
    final known = VariableScopeChain.dynamicNames.contains(name);
    return RqVariableCard(
      name: name,
      winner: known ? const RqVariableCardRow('dynamic', 'A new value on every send') : null,
      onClose: card.close,
    );
  }
  final full = VariableScopeChain([VariableScope.fromVariables(ScopeKind.local, local), ...chain.scopes]);
  final hits = full.explain(name);
  if (hits.isEmpty) {
    if (full.isUnavailableSecret(name)) {
      return RqVariableCard(
        name: name,
        note: 'A secret whose value could not be read from the keychain. Unlock the keychain, then try again.',
        onClose: card.close,
      );
    }
    final targets = VariableActions.targets(ref, tabId);
    return RqVariableCard(
      key: ValueKey('add:$name'),
      name: name,
      addTargets: [for (final t in targets) t.label],
      onAdd: (i, value) => VariableActions.add(ref, tabId: tabId, target: targets[i], name: name, value: value),
      onClose: card.close,
      autofocus: card.focus,
    );
  }
  final winner = hits.first;
  RqVariableCardRow row(VariableEntry e) => RqVariableCardRow(scopeLabel(e.scope), e.shown);
  final label = scopeLabel(winner.scope);
  return RqVariableCard(
    key: ValueKey('edit:$name:${winner.scope.kind}:${winner.scope.id}'),
    name: name,
    winner: row(winner),
    overrides: [for (final e in hits.skip(1)) row(e)],
    secret: winner.secret,
    note: winner.secret
        ? 'Kept in the system keychain; the value is never shown.'
        : (winner.scope.kind == ScopeKind.local
              ? 'Changes this request only.'
              : 'Changes $label for every request that uses it.'),
    onSave: (value) =>
        VariableActions.setValue(ref, tabId: tabId, scope: winner.scope, name: name, value: value, scopeLabel: label),
    onClose: card.close,
    autofocus: card.focus,
  );
}

/// A variable table with a Table / Bulk edit switch. Used for environments,
/// globals, folders and requests.
class VariablesEditor extends ConsumerStatefulWidget {
  const VariablesEditor({super.key, required this.variables, required this.onChanged, this.options});

  final List<Variable> variables;
  final ValueChanged<List<Variable>> onChanged;

  /// Names offered after `{{` in values.
  final List<RqVariableOption> Function()? options;

  @override
  ConsumerState<VariablesEditor> createState() => _VariablesEditorState();
}

enum _Mode { table, bulk }

class _VariablesEditorState extends ConsumerState<VariablesEditor> {
  _Mode _mode = _Mode.table;
  final _bulk = TextEditingController();

  @override
  void dispose() {
    _bulk.dispose();
    super.dispose();
  }

  Future<bool> _confirmPlain(RqKvRow row) => confirmDanger(
    context,
    title: 'Make ${row.key.isEmpty ? 'this variable' : row.key} plain text?',
    message:
        'Its value will be shown on screen and stored in the Reqly database instead of the system keychain. '
        'It may also be included in exports.',
    action: 'Make plain text',
  );

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final available = ref.watch(secretStatusProvider).available;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                available
                    ? 'Secret values are kept in the system keychain, not in the Reqly database.'
                    : 'The system keychain is not available: secret values cannot be read or saved.',
                style: t.caption,
              ),
            ),
            RqSegmented<_Mode>(
              semanticLabel: 'Edit mode',
              segments: const [RqSegment(_Mode.table, 'Table'), RqSegment(_Mode.bulk, 'Bulk edit')],
              value: _mode,
              onChanged: (m) => setState(() {
                if (m == _Mode.bulk) _bulk.text = BulkVariables.format(widget.variables);
                _mode = m;
              }),
            ),
          ],
        ),
        const SizedBox(height: RqSpace.m),
        if (_mode == _Mode.table)
          RqKeyValueEditor(
            rows: variableRows(widget.variables),
            newId: newId,
            keyHint: 'Variable',
            typeColumn: true,
            confirmPlain: _confirmPlain,
            variableOptions: widget.options,
            onChanged: (rows) => widget.onChanged(rowsToVariables(rows)),
          )
        else ...[
          SizedBox(
            height: 220,
            child: RqTextField(
              controller: _bulk,
              mono: true,
              maxLines: null,
              semanticLabel: 'Variables as text',
              hint: 'name: value',
              onChanged: (text) => widget.onChanged(BulkVariables.parse(text, widget.variables)),
            ),
          ),
          const SizedBox(height: RqSpace.s),
          Text(
            'One name: value per line. # turns a line off. Leave •••• to keep a secret, or type over it to replace it.',
            style: t.caption,
          ),
        ],
      ],
    );
  }
}
