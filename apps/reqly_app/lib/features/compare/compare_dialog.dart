import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/tabs_controller.dart';
import '../chaining/extraction.dart';
import '../response/response_view.dart';

/// Bodies above this are not compared.
const compareMaxBytes = 2 * 1024 * 1024;

/// Diffs off the UI isolate above this size.
const _isolateAbove = 200 * 1024;

Future<void> showCompareDialog(BuildContext context, String tabId) => showDialog<void>(
  context: context,
  builder: (_) => _CompareDialog(tabId: tabId),
);

enum _Part { body, headers }

class _CompareDialog extends ConsumerStatefulWidget {
  const _CompareDialog({required this.tabId});

  final String tabId;

  @override
  ConsumerState<_CompareDialog> createState() => _CompareDialogState();
}

class _CompareDialogState extends ConsumerState<_CompareDialog> {
  int? _newSeq;
  int? _oldSeq;
  bool _sortKeys = true;
  bool _changesOnly = true;
  _Part _part = _Part.body;
  List<DiffLine>? _lines;
  String? _problem;
  final Set<int> _expanded = {};

  List<ResponseSnapshot> get _all =>
      ref.read(tabsProvider).tabs.where((t) => t.id == widget.tabId).firstOrNull?.responses ?? const [];

  ResponseSnapshot? _bySeq(int? seq) => _all.where((s) => s.seq == seq).firstOrNull;

  @override
  void initState() {
    super.initState();
    final all = _all;
    if (all.length >= 2) {
      _newSeq = all.last.seq;
      _oldSeq = all[all.length - 2].seq;
    }
    _diff();
  }

  Future<String?> _text(ResponseData r) async {
    if (r.bodyBytes > compareMaxBytes) return null;
    final text = await responseText(r, maxBytes: compareMaxBytes) ?? '';
    return canonicalJson(text, sortKeys: _sortKeys) ?? text;
  }

  Future<void> _diff() async {
    final a = _bySeq(_oldSeq);
    final b = _bySeq(_newSeq);
    if (a == null || b == null) return;
    setState(() {
      _lines = null;
      _problem = null;
      _expanded.clear();
    });
    final before = await _text(a.response);
    final after = await _text(b.response);
    if (!mounted) return;
    if (before == null || after == null) {
      setState(() => _problem = 'A body is larger than 2 MB, so it is not compared line by line.');
      return;
    }
    try {
      final big = before.length + after.length > _isolateAbove;
      final lines = big ? await Isolate.run(() => LineDiff.diff(before, after)) : LineDiff.diff(before, after);
      if (mounted) setState(() => _lines = lines);
    } on DiffTooLarge catch (e) {
      if (mounted) setState(() => _problem = e.reason);
    }
  }

  List<RqDiffRow> _rows(List<DiffLine> lines) {
    RqDiffRow row(DiffLine l) => RqDiffRow(
      switch (l.kind) {
        DiffKind.same => RqDiffKind.same,
        DiffKind.added => RqDiffKind.added,
        DiffKind.removed => RqDiffKind.removed,
      },
      l.text,
      oldNo: l.oldNo,
      newNo: l.newNo,
    );
    if (!_changesOnly) return [for (final l in lines) row(l)];
    final out = <RqDiffRow>[];
    var foldIndex = 0;
    for (final item in LineDiff.hunks(lines)) {
      if (item is DiffFold) {
        final i = foldIndex++;
        if (_expanded.contains(i)) {
          out.addAll(item.lines.map(row));
        } else {
          out.add(RqDiffRow(RqDiffKind.fold, '$i', foldCount: item.count));
        }
      } else {
        out.add(row(item as DiffLine));
      }
    }
    return out;
  }

  Widget _picker(String label, int? seq, ValueChanged<int> onPick) => Builder(
    builder: (context) {
      final c = RqColors.of(context);
      final t = RqText.of(context);
      final s = _bySeq(seq);
      String name(ResponseSnapshot s) =>
          '#${s.seq} · ${TimeOfDay.fromDateTime(s.at).format(context)} · ${s.response.statusCode}';
      return Semantics(
        button: true,
        label: '$label: ${s == null ? '' : name(s)}',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () {
            final box = context.findRenderObject()! as RenderBox;
            showRqMenu(context, box.localToGlobal(Offset(0, box.size.height + 2)), [
              for (final r in _all.reversed) RqMenuItem(name(r), () => onPick(r.seq), checked: r.seq == seq),
            ]);
          },
          child: Container(
            height: RqSize.control,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            decoration: BoxDecoration(
              borderRadius: RqRadius.mAll,
              border: Border.all(color: c.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s == null ? '—' : name(s), style: t.body),
                const SizedBox(width: RqSpace.xs),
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
    ref.watch(tabsProvider);
    final a = _bySeq(_oldSeq);
    final b = _bySeq(_newSeq);
    final lines = _lines;
    final (added, removed) = lines == null ? (0, 0) : LineDiff.stats(lines);
    final headerChanges = a == null || b == null
        ? const <HeaderChange>[]
        : diffHeaders(a.response.headers, b.response.headers);

    Widget stat(String label, String before, String after, {Color? afterColor}) => Padding(
      padding: const EdgeInsets.only(right: RqSpace.xl),
      child: Text.rich(
        TextSpan(
          style: t.body,
          children: [
            TextSpan(text: '$label '),
            TextSpan(text: before, style: t.bodyStrong),
            TextSpan(text: before == after ? '' : '  →  '),
            if (before != after)
              TextSpan(
                text: after,
                style: t.bodyStrong.copyWith(color: afterColor),
              ),
          ],
        ),
      ),
    );

    return RqDialog(
      title: 'Compare responses',
      width: 900,
      actions: [
        RqButton(label: 'Close', variant: RqButtonVariant.primary, onPressed: () => Navigator.of(context).pop()),
      ],
      child: SizedBox(
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: RqSpace.s,
              runSpacing: RqSpace.s,
              children: [
                _picker('Newer', _newSeq, (s) {
                  setState(() => _newSeq = s);
                  _diff();
                }),
                Text('with', style: t.caption),
                _picker('Older', _oldSeq, (s) {
                  setState(() => _oldSeq = s);
                  _diff();
                }),
                const SizedBox(width: RqSpace.l),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Sort keys', style: t.caption),
                    RqSwitch(
                      label: 'Sort keys',
                      value: _sortKeys,
                      onChanged: (v) {
                        setState(() => _sortKeys = v);
                        _diff();
                      },
                    ),
                    const SizedBox(width: RqSpace.s),
                    Text('Changes only', style: t.caption),
                    RqSwitch(
                      label: 'Changes only',
                      value: _changesOnly,
                      onChanged: (v) => setState(() => _changesOnly = v),
                    ),
                  ],
                ),
              ],
            ),
            if (_all.length < RequestTab.keptResponses && (_all.firstOrNull?.seq ?? 1) > 1)
              Padding(
                padding: const EdgeInsets.only(top: RqSpace.s),
                child: Text(
                  'Older responses were dropped to keep under '
                  '${RequestTab.keptBytes ~/ (1024 * 1024)} MB of bodies in memory.',
                  style: t.caption,
                ),
              ),
            const SizedBox(height: RqSpace.m),
            if (a != null && b != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.s),
                decoration: BoxDecoration(
                  borderRadius: RqRadius.mAll,
                  border: Border.all(color: c.line),
                ),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: RqSpace.xs,
                  children: [
                    stat(
                      'Status',
                      '${a.response.statusCode}',
                      '${b.response.statusCode}',
                      afterColor: b.response.statusCode >= 400 ? c.danger : c.success,
                    ),
                    stat('Time', formatDuration(a.elapsed), formatDuration(b.elapsed)),
                    stat('Size', formatBytes(a.response.bodyBytes), formatBytes(b.response.bodyBytes)),
                    Text(
                      lines == null ? '' : '+$added −$removed lines · ${headerChanges.length} headers changed',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: RqSpace.m),
            RqUnderlineTabs<_Part>(
              tabs: [
                const RqSegment(_Part.body, 'Body'),
                RqSegment(_Part.headers, 'Headers', badge: headerChanges.isEmpty ? null : '${headerChanges.length}'),
              ],
              value: _part,
              onChanged: (p) => setState(() => _part = p),
            ),
            const SizedBox(height: RqSpace.s),
            Expanded(
              child: switch (_part) {
                _Part.body when _problem != null => Center(child: Text(_problem!, style: t.caption)),
                _Part.body when lines == null => const Center(child: LinearProgressIndicator(minHeight: 2)),
                _Part.body when added == 0 && removed == 0 => Center(
                  child: Text('The bodies are the same.', style: t.caption),
                ),
                _Part.body => RqDiffView(
                  rows: _rows(lines!),
                  onExpand: (i) {
                    final rows = _rows(lines);
                    setState(() => _expanded.add(int.parse(rows[i].text)));
                  },
                ),
                _Part.headers when headerChanges.isEmpty => Center(
                  child: Text('The headers are the same.', style: t.caption),
                ),
                _Part.headers => ListView(
                  children: [
                    for (final h in headerChanges)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: RqSpace.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 70,
                              child: Text(
                                h.added
                                    ? 'added'
                                    : h.removed
                                    ? 'removed'
                                    : 'changed',
                                style: t.caption.copyWith(
                                  color: h.added
                                      ? c.success
                                      : h.removed
                                      ? c.danger
                                      : c.warning,
                                ),
                              ),
                            ),
                            SizedBox(width: 200, child: Text(h.name, style: t.code)),
                            Expanded(
                              child: Text(
                                h.added
                                    ? h.after!
                                    : h.removed
                                    ? h.before!
                                    : '${h.before}  →  ${h.after}',
                                style: t.code.copyWith(color: c.muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
