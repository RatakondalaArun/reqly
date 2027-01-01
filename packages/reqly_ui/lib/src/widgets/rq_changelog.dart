import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_focus.dart';

/// One heading of a release, such as "Added", and its lines.
@immutable
class RqChangelogSection {
  const RqChangelogSection(this.title, this.items);

  final String title;
  final List<String> items;
}

/// One version in a changelog.
@immutable
class RqChangelogRelease {
  const RqChangelogRelease(this.version, {this.date, this.sections = const []});

  final String version;
  final String? date;
  final List<RqChangelogSection> sections;
}

/// A changelog: a row of versions, newest first, and the chosen one's notes.
/// [installed] is marked. Text in backticks is set in monospace.
class RqChangelogView extends StatefulWidget {
  const RqChangelogView({super.key, required this.releases, this.installed});

  final List<RqChangelogRelease> releases;
  final String? installed;

  @override
  State<RqChangelogView> createState() => _RqChangelogViewState();
}

class _RqChangelogViewState extends State<RqChangelogView> {
  late String? _version = _initial();

  String? _initial() {
    final installed = widget.releases.where((r) => r.version == widget.installed).firstOrNull;
    return (installed ?? widget.releases.firstOrNull)?.version;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    if (widget.releases.isEmpty) return Text('No changes are listed.', style: t.caption);
    final release = widget.releases.firstWhere((r) => r.version == _version, orElse: () => widget.releases.first);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'Version',
          container: true,
          child: Wrap(
            spacing: RqSpace.xs,
            runSpacing: RqSpace.xs,
            children: [
              for (final r in widget.releases)
                _VersionChip(
                  label: r.version,
                  selected: r.version == release.version,
                  onTap: () => setState(() => _version = r.version),
                ),
            ],
          ),
        ),
        const SizedBox(height: RqSpace.m),
        Container(
          padding: const EdgeInsets.fromLTRB(RqSpace.xl, RqSpace.l, RqSpace.xl, RqSpace.l),
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: RqRadius.lAll,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: RqSpace.m,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(release.version, style: t.title.copyWith(fontSize: 16)),
                  if (release.date != null) Text(release.date!, style: t.codeSmall.copyWith(color: c.faint)),
                  if (release.version == widget.installed)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: 1),
                      decoration: BoxDecoration(
                        color: c.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Installed',
                        style: t.caption.copyWith(fontSize: 11, color: c.success, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
              for (final s in release.sections) ...[
                const SizedBox(height: RqSpace.m),
                Text(s.title, style: t.bodyStrong.copyWith(fontSize: 12, color: _sectionColor(c, s.title))),
                const SizedBox(height: RqSpace.xs),
                for (final item in s.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: RqSpace.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.only(left: RqSpace.xs, right: RqSpace.s),
                            child: Text('•', style: t.body.copyWith(color: c.faint)),
                          ),
                        ),
                        Expanded(child: Text.rich(_inlineCode(item, t.body, t.codeSmall.copyWith(color: c.text)))),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static Color _sectionColor(RqColors c, String title) => switch (title.toLowerCase()) {
    'added' => c.success,
    'fixed' => c.warning,
    'security' => c.danger,
    'removed' || 'deprecated' => c.muted,
    _ => c.accent,
  };

  /// Backticked parts in [code], the rest in [base].
  static TextSpan _inlineCode(String text, TextStyle base, TextStyle code) {
    final parts = text.split('`');
    return TextSpan(
      style: base,
      children: [
        for (var i = 0; i < parts.length; i++)
          if (parts[i].isNotEmpty) TextSpan(text: parts[i], style: i.isOdd ? code : null),
      ],
    );
  }
}

class _VersionChip extends StatefulWidget {
  const _VersionChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_VersionChip> createState() => _VersionChipState();
}

class _VersionChipState extends State<_VersionChip> {
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      checked: widget.selected,
      label: 'Version ${widget.label}',
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        shortcuts: const {SingleActivator(LogicalKeyboardKey.space): ActivateIntent()},
        child: GestureDetector(
          onTap: widget.onTap,
          child: RqFocusRing(
            focused: _focus,
            radius: RqRadius.sAll,
            child: Container(
              // Only as wide as the label: no alignment, which would fill the row.
              padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.xs),
              decoration: BoxDecoration(
                color: widget.selected ? c.accentSoft : c.panel,
                borderRadius: RqRadius.sAll,
                border: Border.all(color: widget.selected ? c.accent : c.line),
              ),
              child: ExcludeSemantics(
                child: Text(widget.label, style: t.codeSmall.copyWith(color: widget.selected ? c.accent : c.muted)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
