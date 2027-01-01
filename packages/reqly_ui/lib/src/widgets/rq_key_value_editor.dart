import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_button.dart';
import 'rq_text_field.dart';
import 'rq_variables.dart';

/// One row in an [RqKeyValueEditor]. The editor does not know the app's
/// model; the app maps to and from this.
@immutable
class RqKvRow {
  const RqKvRow({
    required this.id,
    this.key = '',
    this.value = '',
    this.enabled = true,
    this.secret = false,
    this.unavailable = false,
  });

  final String id;
  final String key;
  final String value;
  final bool enabled;

  /// Masks the value until revealed.
  final bool secret;

  /// A secret whose stored value could not be read. Shown as a hint; typing
  /// a value replaces it.
  final bool unavailable;

  RqKvRow copyWith({String? key, String? value, bool? enabled, bool? secret}) => RqKvRow(
    id: id,
    key: key ?? this.key,
    value: value ?? this.value,
    enabled: enabled ?? this.enabled,
    secret: secret ?? this.secret,
    unavailable: value == null && unavailable,
  );
}

/// Table of key/value rows with enable toggles. A blank row at the end adds
/// a new row as soon as the user types into it.
class RqKeyValueEditor extends StatefulWidget {
  const RqKeyValueEditor({
    super.key,
    required this.rows,
    required this.onChanged,
    required this.newId,
    this.keyHint = 'Key',
    this.valueHint = 'Value',
    this.isKnownVariable,
    this.allowSecret = false,
    this.readOnly = false,
    this.fixedKeys = false,
    this.typeColumn = false,
    this.confirmPlain,
    this.variableOptions,
  });

  final List<RqKvRow> rows;
  final ValueChanged<List<RqKvRow>> onChanged;

  /// Makes an id for a new row.
  final String Function() newId;
  final String keyHint;
  final String valueHint;
  final bool Function(String name)? isKnownVariable;

  /// Shows a lock toggle that marks a row secret.
  final bool allowSecret;
  final bool readOnly;

  /// Keys come from elsewhere (such as path variables in a URL): only values
  /// are editable, and rows cannot be added, removed or turned off.
  final bool fixedKeys;

  /// Shows a Type column (text or secret) and a reveal toggle for secrets,
  /// in place of the lock toggle. For variable tables.
  final bool typeColumn;

  /// Asked before a secret row becomes text, which would show its value.
  final Future<bool> Function(RqKvRow row)? confirmPlain;

  /// Names offered after `{{` in value cells.
  final List<RqVariableOption> Function()? variableOptions;

  @override
  State<RqKeyValueEditor> createState() => _RqKeyValueEditorState();
}

class _RqKeyValueEditorState extends State<RqKeyValueEditor> {
  late String _draftId = widget.newId();

  void _update(int index, RqKvRow row) {
    final rows = [...widget.rows];
    if (index == rows.length) {
      rows.add(row);
      _draftId = widget.newId();
    } else {
      rows[index] = row;
    }
    widget.onChanged(rows);
  }

  void _remove(int index) {
    final rows = [...widget.rows]..removeAt(index);
    widget.onChanged(rows);
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final all = [...widget.rows, if (!widget.readOnly && !widget.fixedKeys) RqKvRow(id: _draftId)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 30, bottom: RqSpace.xs),
          child: Row(
            children: [
              Expanded(flex: 2, child: Text(widget.keyHint.toUpperCase(), style: t.label)),
              const SizedBox(width: RqSpace.s),
              Expanded(flex: 3, child: Text(widget.valueHint.toUpperCase(), style: t.label)),
              if (widget.typeColumn) SizedBox(width: 80, child: Text('TYPE', style: t.label)),
              SizedBox(width: widget.typeColumn ? 60 : (widget.allowSecret ? 60 : 32)),
            ],
          ),
        ),
        for (var i = 0; i < all.length; i++)
          _KvRowView(
            key: ValueKey(all[i].id),
            row: all[i],
            draft: i == widget.rows.length,
            keyHint: widget.keyHint,
            valueHint: widget.valueHint,
            isKnown: widget.isKnownVariable,
            allowSecret: widget.allowSecret,
            readOnly: widget.readOnly,
            fixedKey: widget.fixedKeys,
            typeColumn: widget.typeColumn,
            confirmPlain: widget.confirmPlain,
            variableOptions: widget.variableOptions,
            onChanged: (r) => _update(i, r),
            onRemove: () => _remove(i),
            divider: c.line,
          ),
      ],
    );
  }
}

class _KvRowView extends StatefulWidget {
  const _KvRowView({
    super.key,
    required this.row,
    required this.draft,
    required this.keyHint,
    required this.valueHint,
    required this.isKnown,
    required this.allowSecret,
    required this.readOnly,
    required this.fixedKey,
    required this.typeColumn,
    required this.confirmPlain,
    required this.variableOptions,
    required this.onChanged,
    required this.onRemove,
    required this.divider,
  });

  final RqKvRow row;
  final bool draft;
  final String keyHint;
  final String valueHint;
  final bool Function(String)? isKnown;
  final bool allowSecret;
  final bool readOnly;
  final bool fixedKey;
  final bool typeColumn;
  final Future<bool> Function(RqKvRow row)? confirmPlain;
  final List<RqVariableOption> Function()? variableOptions;
  final ValueChanged<RqKvRow> onChanged;
  final VoidCallback onRemove;
  final Color divider;

  @override
  State<_KvRowView> createState() => _KvRowViewState();
}

class _KvRowViewState extends State<_KvRowView> {
  late final RqVariableController _key = RqVariableController(text: widget.row.key, isKnown: widget.isKnown);
  late final RqVariableController _value = RqVariableController(text: widget.row.value, isKnown: widget.isKnown);
  final _valueFocus = FocusNode();
  bool _reveal = false;

  Future<void> _setSecret(bool secret) async {
    final row = widget.row;
    if (secret == row.secret) return;
    if (!secret && row.value.isNotEmpty && widget.confirmPlain != null && !await widget.confirmPlain!(row)) return;
    if (!mounted) return;
    setState(() => _reveal = false);
    widget.onChanged(widget.row.copyWith(secret: secret));
  }

  @override
  void didUpdateWidget(_KvRowView old) {
    super.didUpdateWidget(old);
    _key.isKnown = widget.isKnown;
    _value.isKnown = widget.isKnown;
    if (widget.row.key != _key.text) _key.text = widget.row.key;
    if (widget.row.value != _value.text) _value.text = widget.row.value;
  }

  @override
  void dispose() {
    _key.dispose();
    _value.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final row = widget.row;
    final dim = !row.enabled && !widget.draft;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: widget.divider)),
      ),
      child: Opacity(
        opacity: dim ? 0.5 : 1,
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: widget.draft || widget.fixedKey
                  ? null
                  : Checkbox(
                      value: row.enabled,
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: c.lineStrong),
                      onChanged: widget.readOnly ? null : (v) => widget.onChanged(row.copyWith(enabled: v)),
                      semanticLabel: 'Enable ${row.key}',
                    ),
            ),
            Expanded(
              flex: 2,
              child: RqTextField(
                controller: _key,
                hint: widget.draft ? 'Add ${widget.keyHint.toLowerCase()}' : widget.keyHint,
                mono: true,
                borderless: true,
                readOnly: widget.readOnly || widget.fixedKey,
                height: RqSize.control,
                onChanged: (v) => widget.onChanged(row.copyWith(key: v)),
              ),
            ),
            const SizedBox(width: RqSpace.s),
            Expanded(
              flex: 3,
              child: _withOptions(
                RqTextField(
                  controller: _value,
                  focusNode: _valueFocus,
                  hint: row.unavailable ? 'Value unavailable (keychain)' : widget.valueHint,
                  mono: true,
                  borderless: true,
                  readOnly: widget.readOnly,
                  obscure: row.secret && !_reveal,
                  height: RqSize.control,
                  semanticLabel: row.key.isEmpty ? widget.valueHint : 'Value of ${row.key}',
                  onChanged: (v) => widget.onChanged(widget.row.copyWith(value: v)),
                ),
              ),
            ),
            if (widget.typeColumn) ...[
              SizedBox(
                width: 80,
                child: widget.draft
                    ? null
                    : _TypeSelect(secret: row.secret, enabled: !widget.readOnly, onChanged: _setSecret),
              ),
              SizedBox(
                width: 28,
                child: !row.secret || widget.draft
                    ? null
                    : RqIconButton(
                        icon: _reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        tooltip: _reveal ? 'Hide value' : 'Show value',
                        size: 24,
                        onPressed: () => setState(() => _reveal = !_reveal),
                      ),
              ),
            ] else if (widget.allowSecret)
              SizedBox(
                width: 28,
                child: widget.draft
                    ? null
                    : RqIconButton(
                        icon: row.secret
                            ? (_reveal ? Icons.visibility_outlined : Icons.lock_outline)
                            : Icons.lock_open_outlined,
                        tooltip: row.secret ? (_reveal ? 'Hide value' : 'Show value') : 'Mark as secret',
                        size: 24,
                        selected: row.secret,
                        onPressed: widget.readOnly
                            ? null
                            : () {
                                if (row.secret) {
                                  setState(() => _reveal = !_reveal);
                                } else {
                                  widget.onChanged(row.copyWith(secret: true));
                                }
                              },
                      ),
              ),
            SizedBox(
              width: 32,
              child: widget.draft || widget.readOnly || widget.fixedKey
                  ? null
                  : RqIconButton(icon: Icons.close, tooltip: 'Remove row', size: 24, onPressed: widget.onRemove),
            ),
          ],
        ),
      ),
    );
  }
}

extension on _KvRowViewState {
  /// `{{` autocomplete when [RqKeyValueEditor.variableOptions] is set, and
  /// the variable card from the nearest [RqVariableCards]. Neither for a
  /// hidden secret.
  Widget _withOptions(Widget field) {
    if (widget.row.secret && !_reveal) return field;
    final options = widget.variableOptions;
    return RqVariableHover(
      controller: _value,
      child: options == null
          ? field
          : RqVariableAutocomplete(
              controller: _value,
              focusNode: _valueFocus,
              options: options,
              onInserted: (v) => widget.onChanged(widget.row.copyWith(value: v)),
              child: field,
            ),
    );
  }
}

/// `text` or `secret`, as a small menu.
class _TypeSelect extends StatelessWidget {
  const _TypeSelect({required this.secret, required this.enabled, required this.onChanged});

  final bool secret;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final color = secret ? c.warning : c.muted;
    return PopupMenuButton<bool>(
      tooltip: 'Variable type',
      enabled: enabled,
      initialValue: secret,
      onSelected: onChanged,
      itemBuilder: (_) => const [
        PopupMenuItem(value: false, height: 32, child: Text('text')),
        PopupMenuItem(value: true, height: 32, child: Text('secret')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.xs, vertical: RqSpace.s),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                secret ? 'secret' : 'text',
                style: t.caption.copyWith(color: color),
                maxLines: 1,
                overflow: TextOverflow.clip,
              ),
            ),
            Icon(Icons.expand_more, size: 13, color: c.faint),
          ],
        ),
      ),
    );
  }
}
