import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'extraction.dart';

/// The request's Extract tab: rules that copy values from the response into
/// variables after a send.
class ExtractEditor extends ConsumerWidget {
  const ExtractEditor({super.key, required this.rules, required this.onChanged});

  final List<Extractor> rules;
  final ValueChanged<List<Extractor>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final last = ref.watch(extractionEventProvider)?.outcome;
    final results = {for (final r in last?.results ?? const <ExtractResult>[]) r.rule.id: r};

    void replace(Extractor rule) => onChanged([for (final r in rules) r.id == rule.id ? rule : r]);

    Widget head(String text, {int flex = 1}) => Expanded(
      flex: flex,
      child: Text(text.toUpperCase(), style: t.label),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: RqSpace.xs),
          child: Row(
            children: [
              const SizedBox(width: 32),
              head('From', flex: 3),
              head('Expression', flex: 4),
              head('Into variable', flex: 4),
              head('Where', flex: 3),
              head('Secret', flex: 2),
              head('Last value', flex: 3),
              const SizedBox(width: 32),
            ],
          ),
        ),
        for (final rule in rules)
          _RuleRow(
            key: ValueKey(rule.id),
            rule: rule,
            result: results[rule.id],
            onChanged: replace,
            onDelete: () => onChanged([
              for (final r in rules)
                if (r.id != rule.id) r,
            ]),
          ),
        const SizedBox(height: RqSpace.s),
        Row(
          children: [
            RqButton(
              label: 'Add rule',
              icon: Icons.add,
              size: RqButtonSize.compact,
              variant: RqButtonVariant.ghost,
              onPressed: () => onChanged([...rules, Extractor()]),
            ),
          ],
        ),
        const SizedBox(height: RqSpace.m),
        Text(
          'Runs after a 2xx or 3xx response, from Send and from the runner. It only reads the response; nothing is '
          r"run. Paths: $  .key  ['key']  [0]. Where falls back to Globals when no environment is active.",
          style: t.caption.copyWith(color: c.muted),
        ),
      ],
    );
  }
}

class _RuleRow extends StatefulWidget {
  const _RuleRow({super.key, required this.rule, required this.onChanged, required this.onDelete, this.result});

  final Extractor rule;
  final ExtractResult? result;
  final ValueChanged<Extractor> onChanged;
  final VoidCallback onDelete;

  @override
  State<_RuleRow> createState() => _RuleRowState();
}

class _RuleRowState extends State<_RuleRow> {
  late final _expr = TextEditingController(text: widget.rule.expression);
  late final _name = TextEditingController(text: widget.rule.variable);

  @override
  void didUpdateWidget(_RuleRow old) {
    super.didUpdateWidget(old);
    if (_expr.text != widget.rule.expression) _expr.text = widget.rule.expression;
    if (_name.text != widget.rule.variable) _name.text = widget.rule.variable;
  }

  @override
  void dispose() {
    _expr.dispose();
    _name.dispose();
    super.dispose();
  }

  Widget _menuButton<T>(String label, List<(T, String)> options, ValueChanged<T> onPick, String semantic) => Builder(
    builder: (context) {
      final c = RqColors.of(context);
      final t = RqText.of(context);
      return Semantics(
        button: true,
        label: '$semantic: $label',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () {
            final box = context.findRenderObject()! as RenderBox;
            showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 2)), [
              for (final (v, l) in options) RqMenuItem(l, () => onPick(v), checked: l == label),
            ]);
          },
          child: Container(
            height: RqSize.control,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            child: Row(
              children: [
                Expanded(
                  child: Text(label, style: t.body, overflow: TextOverflow.ellipsis),
                ),
                Icon(Icons.expand_more, size: 14, color: c.faint),
              ],
            ),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final rule = widget.rule;
    final r = widget.result;
    final isStatus = rule.source == ExtractSource.status;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Checkbox(
              value: rule.enabled,
              visualDensity: VisualDensity.compact,
              semanticLabel: 'Rule on',
              onChanged: (v) => widget.onChanged(rule.copyWith(enabled: v ?? true)),
            ),
          ),
          Expanded(
            flex: 3,
            child: _menuButton(
              rule.source.label,
              [for (final s in ExtractSource.values) (s, s.label)],
              (s) => widget.onChanged(rule.copyWith(source: s)),
              'From',
            ),
          ),
          Expanded(
            flex: 4,
            child: isStatus
                ? Text('—', style: t.caption.copyWith(color: c.faint))
                : RqTextField(
                    controller: _expr,
                    borderless: true,
                    mono: true,
                    hint: switch (rule.source) {
                      ExtractSource.jsonBody => r'$.data.token',
                      ExtractSource.header => 'X-Request-Id',
                      ExtractSource.regex => r'"id":\s*"(\w+)"',
                      ExtractSource.status => '',
                    },
                    semanticLabel: 'Expression',
                    onChanged: (v) => widget.onChanged(rule.copyWith(expression: v)),
                  ),
          ),
          Expanded(
            flex: 4,
            child: RqTextField(
              controller: _name,
              borderless: true,
              mono: true,
              hint: 'access_token',
              semanticLabel: 'Into variable',
              onChanged: (v) => widget.onChanged(rule.copyWith(variable: v.trim())),
            ),
          ),
          Expanded(
            flex: 3,
            child: _menuButton(
              rule.target.label,
              [for (final s in ExtractTarget.values) (s, s.label)],
              (s) => widget.onChanged(rule.copyWith(target: s)),
              'Where',
            ),
          ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: RqSwitch(
                label: 'Store ${rule.variable.isEmpty ? 'value' : rule.variable} as a secret',
                value: rule.secret,
                onChanged: (v) => widget.onChanged(rule.copyWith(secret: v)),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              r == null
                  ? ''
                  : r.found
                  ? (rule.secret ? maskSecret(r.value!) : r.value!)
                  : 'not found',
              style: t.codeSmall.copyWith(color: r != null && !r.found ? c.warning : c.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: 32,
            child: RqIconButton(icon: Icons.close, tooltip: 'Remove rule', size: 24, onPressed: widget.onDelete),
          ),
        ],
      ),
    );
  }
}
