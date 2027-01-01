import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/tabs_controller.dart';
import '../compare/compare_dialog.dart';
import '../shell/shortcut_map.dart';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String formatDuration(Duration d) {
  final ms = d.inMicroseconds / 1000;
  if (ms < 1000) return '${ms.toStringAsFixed(ms < 10 ? 1 : 0)} ms';
  return '${(ms / 1000).toStringAsFixed(2)} s';
}

enum _ResSection { body, headers, cookies, timeline }

/// Response panel for one tab.
class ResponseView extends ConsumerWidget {
  const ResponseView({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final tab = ref.watch(tabsProvider.select((s) => s.tabs.where((t) => t.id == tabId).firstOrNull));
    if (tab == null) return const SizedBox.shrink();
    return ColoredBox(
      color: c.panel,
      child: switch (tab.run) {
        RunIdle() => RqEmptyState(
          icon: Icons.send_outlined,
          title: 'Send a request to see the response',
          message: keys('Press ⌘↵ to send. Paste a cURL command into the URL bar to fill every field.'),
        ),
        RunInFlight(:final startedAt) => _Sending(
          startedAt: startedAt,
          onCancel: () => ref.read(tabsProvider.notifier).cancel(tabId),
        ),
        RunDone(:final outcome) => switch (outcome) {
          ExecutionFailure(:final error) => _ErrorView(
            error: error,
            onRetry: () => ref.read(tabsProvider.notifier).send(tabId),
          ),
          ExecutionSuccess(:final response) => _ResponseBody(
            key: ValueKey(response),
            response: response,
            warnings: tab.warnings,
            kept: tab.responses.length,
            onCompare: () => showCompareDialog(context, tabId),
          ),
        },
      },
    );
  }
}

class _Sending extends StatefulWidget {
  const _Sending({required this.startedAt, required this.onCancel});

  final DateTime startedAt;
  final VoidCallback onCancel;

  @override
  State<_Sending> createState() => _SendingState();
}

class _SendingState extends State<_Sending> {
  late final Timer _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => setState(() {}));

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
          const SizedBox(height: RqSpace.l),
          Text('Sending… ${formatDuration(DateTime.now().difference(widget.startedAt))}', style: t.body),
          const SizedBox(height: RqSpace.l),
          RqButton(label: 'Cancel', shortcut: 'Esc', onPressed: widget.onCancel),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onRetry});

  final ExecutionError error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final hint = switch (error.kind) {
      ExecutionErrorKind.dnsFailure => 'Check the host name and your network connection.',
      ExecutionErrorKind.connectionRefused => 'Is the server running, and on this port?',
      ExecutionErrorKind.timeout =>
        'Raise the timeout in the request Settings tab or for every request in Settings, or check the server.',
      ExecutionErrorKind.proxy => 'Check the proxy host, port, user name and password in Settings, Proxy.',
      ExecutionErrorKind.tooLarge => 'Raise the response size limit in Settings, or ask the server for less.',
      ExecutionErrorKind.tooManyRedirects =>
        'The server may redirect in a loop. Raise Maximum redirects in Settings, or turn off Follow redirects.',
      ExecutionErrorKind.fileNotFound => 'Pick the file again in the Body tab: it was moved or deleted.',
      ExecutionErrorKind.connectionFailed => 'Check your network connection, VPN and firewall.',
      ExecutionErrorKind.tlsError =>
        'For a local server with a self-signed certificate, turn off TLS checks in the Settings tab.',
      ExecutionErrorKind.invalidUrl =>
        'URLs start with http:// or https://. Use {{variables}} for values from an environment.',
      ExecutionErrorKind.undefinedVariable => keys(
        'Put the caret in it in the URL and press ⌥↵ to add it, or pick an environment that defines it.',
      ),
      _ => null,
    };
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(RqSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                error.kind == ExecutionErrorKind.cancelled ? Icons.block : Icons.error_outline,
                size: 28,
                color: error.kind == ExecutionErrorKind.cancelled ? c.muted : c.danger,
              ),
              const SizedBox(height: RqSpace.l),
              Text(error.title, style: t.bodyStrong.copyWith(fontSize: 14)),
              const SizedBox(height: RqSpace.s),
              SelectableText(
                error.message,
                style: t.body.copyWith(color: c.muted),
                textAlign: TextAlign.center,
              ),
              if (hint != null) ...[
                const SizedBox(height: RqSpace.s),
                Text(hint, style: t.caption, textAlign: TextAlign.center),
              ],
              const SizedBox(height: RqSpace.xl),
              RqButton(label: 'Try again', icon: Icons.refresh, onPressed: onRetry),
              if (error.detail != null) ...[
                const SizedBox(height: RqSpace.l),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    title: Text('Details', style: t.caption),
                    dense: true,
                    children: [SelectableText(error.detail!, style: t.codeSmall)],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ResponseBody extends StatefulWidget {
  const _ResponseBody({super.key, required this.response, required this.warnings, this.kept = 0, this.onCompare});

  final ResponseData response;
  final List<String> warnings;

  /// Responses this tab keeps for Compare.
  final int kept;
  final VoidCallback? onCompare;

  @override
  State<_ResponseBody> createState() => _ResponseBodyState();
}

class _ResponseBodyState extends State<_ResponseBody> {
  _ResSection _section = _ResSection.body;
  bool _pretty = true;
  bool _wrap = false;
  bool _loaded = false;
  String? _text;
  String? _prettyText;
  RqCodeDocument? _rawDoc;
  RqCodeDocument? _prettyDoc;
  bool _truncated = false;
  bool _binary = false;
  final _folds = RqCodeFoldController();

  @override
  void dispose() {
    _folds.dispose();
    super.dispose();
  }

  /// Bodies above this are shown as a prefix; the rest stays on disk.
  static const _displayLimit = 25 * 1024 * 1024;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = widget.response;
    final bytes = await r.body.readPrefix(_displayLimit);
    final body = await prepareBody(
      bytes,
      contentType: r.contentType,
      encoding: r.encoding,
      truncated: r.bodyBytes > bytes.length,
    );
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _text = body.text;
      _prettyText = body.pretty;
      _rawDoc = body.rawDoc;
      _prettyDoc = body.prettyDoc;
      _truncated = body.truncated;
      _binary = body.binary;
    });
  }

  RqCodeLanguage get _language {
    final type = (widget.response.contentType ?? '').toLowerCase();
    if (_prettyText != null || type.contains('json')) return RqCodeLanguage.json;
    if (type.contains('xml') || type.contains('html')) return RqCodeLanguage.xml;
    return RqCodeLanguage.plain;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final r = widget.response;
    final shown = _pretty && _prettyText != null ? _prettyText! : (_text ?? '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
          child: Row(
            children: [
              RqStatusBadge(code: r.statusCode, reason: r.reason),
              const SizedBox(width: RqSpace.l),
              Tooltip(
                message:
                    'First byte ${formatDuration(r.timing.timeToFirstByte)} · total ${formatDuration(r.timing.total)}',
                child: Text(formatDuration(r.timing.total), style: t.code.copyWith(color: c.muted, fontSize: 12)),
              ),
              const SizedBox(width: RqSpace.l),
              Tooltip(
                message: r.wireBytes != r.bodyBytes
                    ? '${formatBytes(r.wireBytes)} on the wire, ${formatBytes(r.bodyBytes)} decoded'
                    : '${r.bodyBytes} bytes',
                child: Text(formatBytes(r.bodyBytes), style: t.code.copyWith(color: c.muted, fontSize: 12)),
              ),
              if (r.redirects.isNotEmpty) ...[
                const SizedBox(width: RqSpace.l),
                RqTag('${r.redirects.length} redirect${r.redirects.length == 1 ? '' : 's'}', color: c.info),
              ],
              if (r.proxy case final via?) ...[
                const SizedBox(width: RqSpace.l),
                Tooltip(
                  message: 'Sent through the proxy at $via',
                  child: RqTag('via proxy $via', color: c.muted),
                ),
              ],
              const Spacer(),
              RqButton(
                label: 'Compare',
                icon: Icons.compare_arrows,
                size: RqButtonSize.compact,
                variant: RqButtonVariant.ghost,
                tooltip: widget.kept < 2
                    ? 'Send again to compare with this response'
                    : 'Compare the last ${widget.kept} responses',
                onPressed: widget.kept < 2 ? null : widget.onCompare,
              ),
              RqIconButton(
                icon: Icons.copy,
                tooltip: 'Copy body',
                onPressed: _text == null
                    ? null
                    : () {
                        Clipboard.setData(ClipboardData(text: shown));
                        RqToaster.of(context).show('Body copied', duration: const Duration(seconds: 2));
                      },
              ),
            ],
          ),
        ),
        for (final w in widget.warnings) RqBanner(message: w),
        RqUnderlineTabs<_ResSection>(
          tabs: [
            const RqSegment(_ResSection.body, 'Body'),
            RqSegment(_ResSection.headers, 'Headers', badge: '${r.headers.length}'),
            RqSegment(_ResSection.cookies, 'Cookies', badge: r.cookies.isEmpty ? null : '${r.cookies.length}'),
            const RqSegment(_ResSection.timeline, 'Timeline'),
          ],
          value: _section,
          onChanged: (s) => setState(() => _section = s),
          trailing: _section == _ResSection.body && _text != null
              ? Row(
                  children: [
                    if (_prettyText != null)
                      RqSegmented<bool>(
                        semanticLabel: 'Body view',
                        segments: const [RqSegment(true, 'Pretty'), RqSegment(false, 'Raw')],
                        value: _pretty,
                        onChanged: (v) => setState(() => _pretty = v),
                      ),
                    const SizedBox(width: RqSpace.s),
                    RqIconButton(
                      icon: Icons.wrap_text,
                      tooltip: _wrap ? 'Do not wrap lines' : 'Wrap lines',
                      selected: _wrap,
                      onPressed: () => setState(() => _wrap = !_wrap),
                    ),
                    if (_language == RqCodeLanguage.json) ...[
                      RqIconButton(icon: Icons.unfold_less, tooltip: 'Fold all', onPressed: _folds.collapseAll),
                      RqIconButton(icon: Icons.unfold_more, tooltip: 'Unfold all', onPressed: _folds.expandAll),
                    ],
                  ],
                )
              : null,
        ),
        if (_truncated && _section == _ResSection.body)
          RqBanner(
            icon: Icons.content_cut,
            color: c.info,
            message: 'Showing the first ${formatBytes(_displayLimit)} of ${formatBytes(r.bodyBytes)}.',
          ),
        Expanded(
          child: switch (_section) {
            _ResSection.body =>
              !_loaded
                  ? const Center(
                      child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : _binary
                  ? RqEmptyState(
                      icon: Icons.insert_drive_file_outlined,
                      title: 'Binary response',
                      message: '${r.contentType ?? 'Unknown type'} · ${formatBytes(r.bodyBytes)}',
                    )
                  : r.bodyBytes == 0
                  ? const RqEmptyState(title: 'Empty body')
                  : RqCodeView(
                      text: shown,
                      document: _pretty && _prettyText != null ? _prettyDoc : _rawDoc,
                      language: _language,
                      wrap: _wrap,
                      foldController: _folds,
                    ),
            _ResSection.headers => _Pairs(pairs: r.headers),
            _ResSection.cookies =>
              r.cookies.isEmpty
                  ? const RqEmptyState(title: 'No cookies', message: 'The response set no cookies.')
                  : _Pairs(
                      pairs: [
                        for (final ck in r.cookies)
                          (ck.name, ck.attributes.isEmpty ? ck.value : '${ck.value}\n${ck.attributes}'),
                      ],
                    ),
            _ResSection.timeline => _Timeline(response: r),
          },
        ),
      ],
    );
  }
}

class _Pairs extends StatelessWidget {
  const _Pairs({required this.pairs});

  final List<(String, String)> pairs;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return SelectionArea(
      child: ListView.separated(
        padding: const EdgeInsets.all(RqSpace.l),
        itemCount: pairs.length,
        separatorBuilder: (_, _) => Divider(color: c.line),
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.symmetric(vertical: RqSpace.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 200,
                child: Text(pairs[i].$1, style: t.code.copyWith(color: c.syntaxKey)),
              ),
              const SizedBox(width: RqSpace.l),
              Expanded(child: Text(pairs[i].$2, style: t.code)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.response});

  final ResponseData response;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final r = response;
    final total = r.timing.total.inMicroseconds.clamp(1, 1 << 62);
    final ttfb = r.timing.timeToFirstByte.inMicroseconds / total;
    Widget bar(String label, double from, double to, Color color, String value) => Padding(
      padding: const EdgeInsets.only(bottom: RqSpace.m),
      child: Row(
        children: [
          SizedBox(width: 120, child: Text(label, style: t.caption)),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(color: c.raised, borderRadius: RqRadius.sAll),
                  ),
                  Positioned(
                    left: box.maxWidth * from,
                    width: (box.maxWidth * (to - from)).clamp(2, box.maxWidth),
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(color: color, borderRadius: RqRadius.sAll),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(value, style: t.code.copyWith(fontSize: 12), textAlign: TextAlign.right),
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(RqSpace.l),
      children: [
        bar('Waiting (TTFB)', 0, ttfb, c.accent, formatDuration(r.timing.timeToFirstByte)),
        bar('Download', ttfb, 1, c.success, formatDuration(r.timing.total - r.timing.timeToFirstByte)),
        bar('Total', 0, 1, c.muted, formatDuration(r.timing.total)),
        const SizedBox(height: RqSpace.s),
        Text(
          'Time to first byte includes DNS, connect and TLS; dart:io does not report them separately.',
          style: t.caption.copyWith(color: c.faint),
        ),
        const SizedBox(height: RqSpace.xl),
        const RqSectionLabel('Requests'),
        const SizedBox(height: RqSpace.s),
        for (final hop in r.redirects)
          _hop(context, hop.method.label, hop.location.toString(), '${hop.statusCode} → follows'),
        _hop(context, r.method.label, r.finalUri.toString(), '${r.statusCode} ${r.reason}'),
      ],
    );
  }

  Widget _hop(BuildContext context, String method, String url, String result) {
    final t = RqText.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: RqSpace.s),
      child: Row(
        children: [
          RqMethodBadge(method),
          Expanded(child: SelectableText(url, style: t.code.copyWith(fontSize: 12))),
          const SizedBox(width: RqSpace.m),
          Text(result, style: t.caption),
        ],
      ),
    );
  }
}

/// A response body ready to show.
class PreparedBody {
  const PreparedBody({
    required this.truncated,
    required this.binary,
    this.text,
    this.pretty,
    this.rawDoc,
    this.prettyDoc,
  });

  final bool truncated;
  final bool binary;
  final String? text;

  /// Indented JSON, when the body is complete, valid JSON.
  final String? pretty;
  final RqCodeDocument? rawDoc;
  final RqCodeDocument? prettyDoc;
}

/// Bodies above this are decoded, pretty-printed and split off the UI isolate.
const prepareInIsolateAbove = 256 * 1024;

/// Decodes [bytes] and, for JSON, pretty-prints it. Large bodies are prepared
/// in a background isolate so the UI keeps drawing frames.
Future<PreparedBody> prepareBody(
  Uint8List bytes, {
  required String? contentType,
  required Encoding encoding,
  required bool truncated,
}) {
  PreparedBody run() =>
      _prepare(bytes, contentType, encoding, truncated, documents: bytes.length > prepareInIsolateAbove);
  if (bytes.length <= prepareInIsolateAbove) return Future.value(run());
  return Isolate.run(run, debugName: 'prepare body');
}

PreparedBody _prepare(
  Uint8List bytes,
  String? contentType,
  Encoding encoding,
  bool truncated, {
  required bool documents,
}) {
  final type = (contentType ?? '').toLowerCase();
  final textual =
      type.isEmpty ||
      type.startsWith('text/') ||
      type.contains('json') ||
      type.contains('xml') ||
      type.contains('javascript') ||
      type.contains('x-www-form-urlencoded') ||
      type.contains('graphql');
  final binary = !textual && bytes.take(1024).any((b) => b == 0);
  if (binary) return PreparedBody(truncated: truncated, binary: true);
  final text = encoding == utf8 ? utf8.decode(bytes, allowMalformed: true) : encoding.decode(bytes);
  String? pretty;
  if (!truncated && (type.contains('json') || (type.isEmpty && text.trimLeft().startsWith(RegExp(r'[{\[]'))))) {
    try {
      pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
    } on FormatException {
      pretty = null;
    }
  }
  final json = pretty != null || type.contains('json');
  return PreparedBody(
    truncated: truncated,
    binary: false,
    text: text,
    pretty: pretty,
    // Small bodies are split by the view itself.
    rawDoc: documents ? RqCodeDocument.build(text, foldable: json) : null,
    prettyDoc: documents && pretty != null ? RqCodeDocument.build(pretty, foldable: true) : null,
  );
}
