import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

List<RqReportRow> reportRows(List<CompatIssue> issues) => [
  for (final i in issues)
    RqReportRow(
      switch (i.severity) {
        IssueSeverity.info => RqReportTone.ok,
        IssueSeverity.warning => RqReportTone.warn,
        IssueSeverity.unsupported => RqReportTone.bad,
      },
      i.path == null ? i.message : '${i.message} (${i.path})',
      note: i.note,
    ),
];

/// The report after an import, from the toast's "Show report".
Future<void> showReportDialog(BuildContext context, String title, List<CompatIssue> issues) => showDialog<void>(
  context: context,
  builder: (context) => RqDialog(
    title: title,
    width: 560,
    actions: [RqButton(label: 'Close', variant: RqButtonVariant.primary, onPressed: () => Navigator.of(context).pop())],
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 420),
      child: SingleChildScrollView(child: RqCompatReport(rows: reportRows(issues))),
    ),
  ),
);
