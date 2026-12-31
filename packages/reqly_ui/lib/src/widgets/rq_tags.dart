import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// The colour of a tag: stable for the same text.
Color rqTagColor(RqColors c, String tag) {
  final palette = [c.accent, c.success, c.warning, c.methodPatch, c.methodOptions, c.info];
  var h = 0;
  for (final u in tag.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

/// A small pill with a tag's name, optionally removable.
class RqTagChip extends StatelessWidget {
  const RqTagChip(this.tag, {super.key, this.onRemove, this.onTap, this.neutral = false, this.selected = false});

  final String tag;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;

  /// Grey, for counts such as `+3`.
  final bool neutral;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final color = neutral ? c.muted : rqTagColor(c, tag);
    final chip = Container(
      height: 18,
      padding: EdgeInsets.only(left: 6, right: onRemove == null ? 6 : 2),
      decoration: BoxDecoration(
        color: neutral ? c.raised : color.withValues(alpha: selected ? 0.22 : 0.10),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: neutral ? c.line : color.withValues(alpha: selected ? 0.6 : 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              tag,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.caption.copyWith(fontSize: 10.5, height: 1.2, color: color),
            ),
          ),
          if (onRemove != null)
            Semantics(
              button: true,
              label: 'Remove tag $tag',
              child: GestureDetector(
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Icon(Icons.close, size: 11, color: color.withValues(alpha: 0.8)),
                ),
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: chip),
    );
  }
}

/// A row of tag chips with an inline input that suggests existing tags.
/// Enter adds, Backspace in an empty input removes the last tag, Esc closes.
class RqTagInput extends StatefulWidget {
  const RqTagInput({
    super.key,
    required this.tags,
    required this.onChanged,
    this.suggestions = const [],
    this.normalize,
    this.addLabel = '+ tag',
  });

  final List<String> tags;
  final ValueChanged<List<String>> onChanged;

  /// Existing tags with their use counts, most used first.
  final List<(String, int)> suggestions;

  /// Returns the stored form of typed text, or null when it is not valid.
  final String? Function(String raw)? normalize;
  final String addLabel;

  @override
  State<RqTagInput> createState() => _RqTagInputState();
}

class _RqTagInputState extends State<RqTagInput> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _adding) setState(() => _adding = false);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  String? _norm(String raw) =>
      widget.normalize != null ? widget.normalize!(raw) : (raw.trim().isEmpty ? null : raw.trim());

  void _add(String raw) {
    final tag = _norm(raw);
    _text.clear();
    if (tag == null || widget.tags.contains(tag)) return;
    widget.onChanged([...widget.tags, tag]);
  }

  void _start() {
    setState(() => _adding = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Wrap(
      spacing: RqSpace.xs + 2,
      runSpacing: RqSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final tag in widget.tags) RqTagChip(tag, onRemove: () => widget.onChanged([...widget.tags]..remove(tag))),
        if (_adding)
          SizedBox(
            width: 140,
            height: 22,
            child: RawAutocomplete<String>(
              textEditingController: _text,
              focusNode: _focus,
              optionsBuilder: (value) {
                final q = value.text.trim().toLowerCase();
                final existing = [
                  for (final (tag, _) in widget.suggestions)
                    if (!widget.tags.contains(tag) && tag.contains(q)) tag,
                ].take(6).toList();
                final typed = _norm(value.text);
                return [
                  ...existing,
                  if (typed != null && !existing.contains(typed) && !widget.tags.contains(typed)) '\u0000$typed',
                ];
              },
              displayStringForOption: (o) => o.startsWith('\u0000') ? o.substring(1) : o,
              onSelected: (o) {
                _add(o.startsWith('\u0000') ? o.substring(1) : o);
                _focus.requestFocus();
              },
              fieldViewBuilder: (context, controller, focus, onSubmit) => Focus(
                canRequestFocus: false,
                skipTraversal: true,
                // Sees keys before the app's text editing shortcuts do.
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.escape) {
                    focus.unfocus();
                    return KeyEventResult.handled;
                  }
                  if (event.logicalKey == LogicalKeyboardKey.backspace &&
                      controller.text.isEmpty &&
                      widget.tags.isNotEmpty) {
                    widget.onChanged([...widget.tags]..removeLast());
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  controller: controller,
                  focusNode: focus,
                  style: t.caption.copyWith(color: c.text),
                  cursorWidth: 1.5,
                  onSubmitted: (v) {
                    _add(v);
                    focus.requestFocus();
                  },
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Add tag',
                    hintStyle: t.caption.copyWith(color: c.faint),
                    contentPadding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: 5),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: c.accent),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: c.accent),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: c.accent),
                    ),
                  ),
                ),
              ),
              optionsViewBuilder: (context, onSelected, options) {
                final counts = {for (final (tag, n) in widget.suggestions) tag: n};
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    color: c.panel,
                    elevation: 8,
                    shape: RoundedRectangleBorder(
                      borderRadius: RqRadius.lAll,
                      side: BorderSide(color: c.line),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 220, maxWidth: 220, maxHeight: 240),
                      child: ListView(
                        padding: const EdgeInsets.all(RqSpace.xs),
                        shrinkWrap: true,
                        children: [
                          for (final o in options)
                            InkWell(
                              borderRadius: RqRadius.sAll,
                              onTap: () => onSelected(o),
                              child: Container(
                                height: 28,
                                padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
                                color: AutocompleteHighlightedOption.of(context) == options.toList().indexOf(o)
                                    ? c.accentSoft
                                    : null,
                                child: Row(
                                  children: [
                                    if (o.startsWith('\u0000'))
                                      Expanded(
                                        child: Text(
                                          'Create "${o.substring(1)}"',
                                          overflow: TextOverflow.ellipsis,
                                          style: t.body.copyWith(fontSize: 12.5),
                                        ),
                                      )
                                    else ...[
                                      Expanded(
                                        child: Align(alignment: Alignment.centerLeft, child: RqTagChip(o)),
                                      ),
                                      Text('${counts[o] ?? ''}', style: t.caption.copyWith(color: c.faint)),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          )
        else
          Semantics(
            button: true,
            label: 'Add tag',
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: _start,
                child: DottedChip(label: widget.addLabel),
              ),
            ),
          ),
      ],
    );
  }
}

/// The resting "+ tag" pill.
class DottedChip extends StatelessWidget {
  const DottedChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Container(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.lineStrong),
      ),
      child: Text(label, style: t.caption.copyWith(fontSize: 10.5, height: 1.4, color: c.muted)),
    );
  }
}
