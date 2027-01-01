import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';
import 'rq_button.dart';
import 'rq_focus.dart';
import 'rq_tags.dart';

/// Row in the sidebar tree: folder or request.
class RqTreeRow extends StatefulWidget {
  const RqTreeRow({
    super.key,
    required this.label,
    this.depth = 0,
    this.method,
    this.icon,
    this.expanded,
    this.selected = false,
    this.onTap,
    this.onToggle,
    this.trailing,
    this.italic = false,
    this.tags = const [],
    this.onContextMenu,
    this.editing = false,
    this.onRenamed,
    this.dropTarget = false,
    this.dimmed = false,
    this.focusNode,
    this.focused = false,
    this.semanticLabel,
    this.starred = false,
    this.highlight = const [],
    this.detail,
  });

  final String label;

  /// Search words to mark in [label] and [detail], case ignored.
  final List<String> highlight;

  /// Faint monospace text after the label, such as the URL that matched a
  /// search.
  final String? detail;
  final int depth;

  /// Shows a small star after the label (favourites).
  final bool starred;
  final String? method;
  final IconData? icon;

  /// Null for leaves; true or false for folders.
  final bool? expanded;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onToggle;

  /// Shown on hover, such as a `⋯` menu button.
  final Widget? trailing;
  final bool italic;

  /// Up to two are shown; the rest as `+N`.
  final List<String> tags;

  /// Right-click, with the pointer position in global coordinates.
  final ValueChanged<Offset>? onContextMenu;

  /// Shows an inline text field in place of the label.
  final bool editing;

  /// Called when inline editing ends: the new name, or null when cancelled.
  final ValueChanged<String?>? onRenamed;

  /// Outlined: something dragged would drop inside this row.
  final bool dropTarget;

  /// Faded: this row is being dragged.
  final bool dimmed;
  final FocusNode? focusNode;

  /// What a screen reader says, such as "Login, POST request, 3 of 5". By
  /// default the method and label.
  final String? semanticLabel;

  /// Draws the focus ring: the tree has keyboard focus and this is its current row.
  final bool focused;

  @override
  State<RqTreeRow> createState() => _RqTreeRowState();
}

class _RqTreeRowState extends State<RqTreeRow> {
  bool _hover = false;
  TextEditingController? _edit;
  FocusNode? _editFocus;

  @override
  void initState() {
    super.initState();
    if (widget.editing) _startEdit();
  }

  @override
  void didUpdateWidget(RqTreeRow old) {
    super.didUpdateWidget(old);
    if (widget.editing && !old.editing) _startEdit();
    if (!widget.editing && old.editing) _stopEdit();
  }

  void _startEdit() {
    _edit = TextEditingController(text: widget.label)
      ..selection = TextSelection(baseOffset: 0, extentOffset: widget.label.length);
    _editFocus = FocusNode()
      ..addListener(() {
        // Clicking elsewhere saves, as in Finder.
        if (!(_editFocus?.hasFocus ?? true) && widget.editing) _finish(_edit!.text);
      });
    WidgetsBinding.instance.addPostFrameCallback((_) => _editFocus?.requestFocus());
  }

  void _stopEdit() {
    final e = _edit;
    final f = _editFocus;
    _edit = null;
    _editFocus = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      e?.dispose();
      f?.dispose();
    });
  }

  bool _finished = false;

  void _finish(String? value) {
    if (_finished) return;
    _finished = true;
    final name = value?.trim();
    widget.onRenamed?.call(name == null || name.isEmpty || name == widget.label ? null : name);
    WidgetsBinding.instance.addPostFrameCallback((_) => _finished = false);
  }

  @override
  void dispose() {
    _edit?.dispose();
    _editFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final labelStyle = t.body.copyWith(
      fontSize: 12.5,
      color: widget.selected ? c.text : c.muted,
      fontStyle: widget.italic ? FontStyle.italic : FontStyle.normal,
    );
    final shownTags = widget.tags.take(2).toList();
    final extra = widget.tags.length - shownTags.length;
    return Semantics(
      button: true,
      selected: widget.selected,
      expanded: widget.expanded,
      label: widget.semanticLabel ?? (widget.method == null ? widget.label : '${widget.method} ${widget.label}'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.editing ? null : (widget.onTap ?? widget.onToggle),
          onSecondaryTapDown: widget.onContextMenu == null ? null : (d) => widget.onContextMenu!(d.globalPosition),
          child: _dimmed(
            widget.dimmed,
            RqFocusRing(
              focused: widget.focused,
              child: Container(
                height: 28,
                margin: const EdgeInsets.symmetric(horizontal: RqSpace.s),
                padding: EdgeInsets.only(left: RqSpace.s + widget.depth * 14.0, right: RqSpace.xs),
                decoration: BoxDecoration(
                  color: widget.selected || widget.dropTarget
                      ? c.accentSoft
                      : (_hover ? c.text.withValues(alpha: 0.05) : Colors.transparent),
                  borderRadius: RqRadius.mAll,
                  border: widget.dropTarget ? Border.all(color: c.accent, width: 1.5) : null,
                ),
                child: Row(
                  children: [
                    if (widget.expanded != null)
                      // The row itself expands and collapses for screen readers.
                      ExcludeSemantics(
                        child: GestureDetector(
                          onTap: widget.onToggle,
                          child: Icon(
                            widget.expanded! ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right,
                            size: 16,
                            color: c.faint,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 4),
                    const SizedBox(width: RqSpace.xs),
                    if (widget.method != null)
                      ExcludeSemantics(child: RqMethodBadge(widget.method!, width: 40, fontSize: 10.5))
                    else if (widget.icon != null) ...[
                      Icon(widget.icon, size: 15, color: c.muted),
                      const SizedBox(width: RqSpace.s),
                    ],
                    if (widget.editing && _edit != null)
                      Expanded(
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onKeyEvent: (node, event) {
                            if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                              _finish(null);
                              return KeyEventResult.handled;
                            }
                            return KeyEventResult.ignored;
                          },
                          child: SizedBox(
                            height: 22,
                            child: TextField(
                              controller: _edit,
                              focusNode: _editFocus,
                              style: labelStyle.copyWith(color: c.text),
                              cursorWidth: 1.5,
                              onSubmitted: _finish,
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: c.panel,
                                contentPadding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: 5),
                                border: OutlineInputBorder(
                                  borderRadius: RqRadius.sAll,
                                  borderSide: BorderSide(color: c.accent),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: RqRadius.sAll,
                                  borderSide: BorderSide(color: c.accent),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: RqRadius.sAll,
                                  borderSide: BorderSide(color: c.accent),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else ...[
                      // The label takes all the room the tags leave; only a
                      // name longer than that is cut, and shows in full on hover.
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: ExcludeSemantics(
                                child: _TreeLabel(widget.label, style: labelStyle, highlight: widget.highlight),
                              ),
                            ),
                            if (widget.detail != null) ...[
                              const SizedBox(width: RqSpace.s),
                              Expanded(
                                child: ExcludeSemantics(
                                  child: RqHighlightText(
                                    widget.detail!,
                                    words: widget.highlight,
                                    style: t.codeSmall.copyWith(fontSize: 11, color: c.faint),
                                  ),
                                ),
                              ),
                            ],
                            for (final tag in shownTags) ...[const SizedBox(width: RqSpace.xs), RqTagChip(tag)],
                            if (extra > 0) ...[const SizedBox(width: RqSpace.xs), RqTagChip('+$extra', neutral: true)],
                          ],
                        ),
                      ),
                      if (widget.starred && !(widget.trailing != null && (_hover || widget.selected)))
                        Padding(
                          padding: const EdgeInsets.only(right: RqSpace.xs),
                          child: Icon(Icons.star_rounded, size: 13, color: c.warning, semanticLabel: 'favourite'),
                        ),
                      if (widget.trailing != null && (_hover || widget.selected)) widget.trailing!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line, cut with an ellipsis; a tooltip with the whole text only when it
/// is cut.
class _TreeLabel extends StatelessWidget {
  const _TreeLabel(this.text, {required this.style, this.highlight = const []});

  final String text;
  final TextStyle style;
  final List<String> highlight;

  @override
  Widget build(BuildContext context) {
    final label = RqHighlightText(text, words: highlight, style: style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();
        if (!cut) return label;
        return Tooltip(
          message: text,
          waitDuration: const Duration(milliseconds: 500),
          excludeFromSemantics: true,
          child: label,
        );
      },
    );
  }
}

/// One line of text with every occurrence of [words] marked (case ignored),
/// for search results. Cut with an ellipsis.
class RqHighlightText extends StatelessWidget {
  const RqHighlightText(this.text, {super.key, required this.style, this.words = const []});

  final String text;
  final TextStyle style;
  final List<String> words;

  /// `[start, end)` ranges of [words] in [text], merged and in order.
  static List<(int, int)> ranges(String text, List<String> words) {
    final lower = text.toLowerCase();
    final found = <(int, int)>[];
    for (final w in words) {
      final q = w.toLowerCase();
      if (q.isEmpty) continue;
      for (var i = lower.indexOf(q); i >= 0; i = lower.indexOf(q, i + q.length)) {
        found.add((i, i + q.length));
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final r in found) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
        final last = merged.removeLast();
        merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
      } else {
        merged.add(r);
      }
    }
    return merged;
  }

  @override
  Widget build(BuildContext context) {
    final hits = words.isEmpty ? const <(int, int)>[] : ranges(text, words);
    if (hits.isEmpty) return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    final c = RqColors.of(context);
    final hit = style.copyWith(color: c.text, fontWeight: FontWeight.w600, backgroundColor: c.accentSoft);
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in hits) {
      if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
      spans.add(TextSpan(text: text.substring(start, end), style: hit));
      at = end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Opacity only when it has an effect: a 5,000-row tree builds many rows.
Widget _dimmed(bool on, Widget child) => on ? Opacity(opacity: 0.35, child: child) : child;

class RqEmptyState extends StatelessWidget {
  const RqEmptyState({super.key, required this.title, this.message, this.icon, this.actions = const []});

  final String title;
  final String? message;
  final IconData? icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(RqSpace.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 28, color: c.faint), const SizedBox(height: RqSpace.l)],
              Text(title, style: t.bodyStrong.copyWith(fontSize: 14), textAlign: TextAlign.center),
              if (message != null) ...[
                const SizedBox(height: RqSpace.s),
                Text(message!, style: t.caption, textAlign: TextAlign.center),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: RqSpace.xl),
                Wrap(spacing: RqSpace.m, runSpacing: RqSpace.m, alignment: WrapAlignment.center, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Dialog frame: title, body, actions.
class RqDialog extends StatelessWidget {
  const RqDialog({super.key, required this.title, required this.child, this.actions = const [], this.width = 460});

  final String title;
  final Widget child;
  final List<Widget> actions;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Dialog(
      backgroundColor: c.panel,
      insetPadding: const EdgeInsets.all(RqSpace.xxl),
      // Material 3 caps dialogs at 560 wide; honour the requested width.
      constraints: BoxConstraints(minWidth: 280, maxWidth: width),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(RqSpace.xxl, RqSpace.l, RqSpace.m, RqSpace.l),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: t.bodyStrong.copyWith(fontSize: 15))),
                  RqIconButton(icon: Icons.close, tooltip: 'Close', onPressed: () => Navigator.of(context).pop()),
                ],
              ),
            ),
            Divider(height: 1, color: c.line),
            Flexible(
              child: SingleChildScrollView(padding: const EdgeInsets.all(RqSpace.xxl), child: child),
            ),
            if (actions.isNotEmpty) ...[
              Divider(height: 1, color: c.line),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.xxl, vertical: RqSpace.l),
                // Wraps onto a second line rather than overflowing a narrow dialog.
                child: Wrap(alignment: WrapAlignment.end, spacing: RqSpace.m, runSpacing: RqSpace.s, children: actions),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Inline notice bar (warning about TLS off, unresolved variables…).
class RqBanner extends StatelessWidget {
  const RqBanner({super.key, required this.message, this.color, this.icon = Icons.info_outline, this.action});

  final String message;
  final Color? color;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final fg = color ?? c.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.l, vertical: RqSpace.s),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.25))),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: RqSpace.s),
          Expanded(
            child: Text(message, style: t.caption.copyWith(color: fg)),
          ),
          ?action,
        ],
      ),
    );
  }
}
