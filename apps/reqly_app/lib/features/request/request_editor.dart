import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_core/reqly_core.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/db/database.dart' show Collection;
import '../../data/repositories/repositories.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../chaining/extract_editor.dart';
import '../codegen/codegen_dialog.dart';
import '../shell/shortcut_map.dart';
import '../variables/folder_settings_dialog.dart';
import '../variables/variables_editor.dart';
import '../workspace/workspace_actions.dart';
import 'auth_editor.dart';
import 'request_actions.dart';

List<RqKvRow> toRows(List<KeyValue> list) => [
  for (final kv in list) RqKvRow(id: kv.id, key: kv.key, value: kv.value, enabled: kv.enabled),
];

List<KeyValue> fromRows(List<RqKvRow> rows) => [
  for (final r in rows) KeyValue(id: r.id, key: r.key, value: r.value, enabled: r.enabled),
];

enum RequestSection { params, headers, body, auth, vars, extract, settings }

/// Lets shortcuts focus the URL field of the active tab.
final urlFocusNode = FocusNode(debugLabel: 'url');

/// URL bar plus the Params / Headers / Body / Auth / Vars / Settings tabs.
class RequestEditor extends ConsumerStatefulWidget {
  const RequestEditor({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<RequestEditor> createState() => _RequestEditorState();
}

class _RequestEditorState extends ConsumerState<RequestEditor> {
  RequestSection _section = RequestSection.params;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final tab = ref.watch(tabsProvider.select((s) => s.tabs.where((t) => t.id == widget.tabId).firstOrNull));
    if (tab == null) return const SizedBox.shrink();
    final spec = tab.spec;
    final tabs = ref.read(tabsProvider.notifier);
    void update(RequestSpec Function(RequestSpec) f) => tabs.updateSpec(tab.id, f);
    final chain = ref.watch(variableChainProvider(spec.collectionId));
    bool isKnown(String name) => chain.lookup(name) != null || spec.variables.any((v) => v.enabled && v.key == name);
    List<RqVariableOption> options() => variableOptions(chain, spec.variables);
    final varCount = spec.variables.where((v) => v.key.trim().isNotEmpty).length;
    Widget? describe(String name, RqVariableCardContext card) =>
        variableCard(ref, name, chain, card, tabId: tab.id, local: spec.variables);

    // Derived from the URL, so requests saved before path variables existed
    // still show their rows.
    final pathParams = PathParams.sync(spec.url, spec.pathParams);
    final paramCount = spec.params.where((p) => p.enabled && !p.isBlank).length + pathParams.length;
    final headerCount = spec.headers.where((h) => h.enabled && h.key.isNotEmpty).length;

    return RqVariableCards(
      describe: describe,
      child: Container(
        color: c.panel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _UrlBar(tab: tab, isKnown: isKnown, options: options, describe: describe),
            if (!tab.isQuick)
              Padding(
                padding: const EdgeInsets.fromLTRB(RqSpace.l, 0, RqSpace.l, RqSpace.m),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: RqTagInput(
                    tags: spec.tags,
                    suggestions: ref.watch(tagCountsProvider).value ?? const [],
                    normalize: TagRules.normalize,
                    onChanged: (tags) => WorkspaceActions.setTags(ref, tab.savedRequestId!, tags),
                  ),
                ),
              ),
            if (spec.settings.verifyTls == false)
              RqBanner(
                icon: Icons.lock_open,
                message:
                    'TLS certificate checks are off for this request. Anyone on the network path could read or change it.',
                action: RqButton(
                  label: 'Turn on',
                  size: RqButtonSize.compact,
                  variant: RqButtonVariant.ghost,
                  onPressed: () => update((s) => s.copyWith(settings: s.settings.copyWith(verifyTls: true))),
                ),
              ),
            RqUnderlineTabs<RequestSection>(
              tabs: [
                RqSegment(RequestSection.params, 'Params', badge: paramCount > 0 ? '$paramCount' : null),
                RqSegment(RequestSection.headers, 'Headers', badge: headerCount > 0 ? '$headerCount' : null),
                RqSegment(RequestSection.body, 'Body', badge: spec.body is NoBody ? null : spec.body.type),
                RqSegment(
                  RequestSection.auth,
                  'Auth',
                  badge: spec.auth is InheritAuth || spec.auth is NoAuth ? null : spec.auth.type,
                ),
                RqSegment(RequestSection.vars, 'Vars', badge: varCount > 0 ? '$varCount' : null),
                RqSegment(
                  RequestSection.extract,
                  'Extract',
                  badge: spec.extractors.isEmpty ? null : '${spec.extractors.length}',
                ),
                const RqSegment(RequestSection.settings, 'Settings'),
              ],
              value: _section,
              onChanged: (s) => setState(() => _section = s),
            ),
            Expanded(
              child: switch (_section) {
                RequestSection.params => _scroll(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const RqSectionLabel('Query parameters'),
                      const SizedBox(height: RqSpace.s),
                      RqKeyValueEditor(
                        rows: toRows(spec.params),
                        newId: newId,
                        isKnownVariable: isKnown,
                        variableOptions: options,
                        onChanged: (rows) => update((s) {
                          final params = fromRows(rows);
                          return s.copyWith(params: params, url: UrlQuery.urlForParams(s.url, params));
                        }),
                      ),
                      if (pathParams.isNotEmpty) ...[
                        const SizedBox(height: RqSpace.xl),
                        const RqSectionLabel('Path variables'),
                        const SizedBox(height: RqSpace.s),
                        RqKeyValueEditor(
                          rows: toRows(pathParams),
                          newId: newId,
                          keyHint: 'Variable',
                          isKnownVariable: isKnown,
                          variableOptions: options,
                          fixedKeys: true,
                          onChanged: (rows) => update((s) => s.copyWith(pathParams: fromRows(rows))),
                        ),
                      ],
                    ],
                  ),
                ),
                RequestSection.headers => _scroll(
                  RqKeyValueEditor(
                    rows: toRows(spec.headers),
                    newId: newId,
                    keyHint: 'Header',
                    isKnownVariable: isKnown,
                    variableOptions: options,
                    onChanged: (rows) => update((s) => s.copyWith(headers: fromRows(rows))),
                  ),
                ),
                RequestSection.body => _BodyEditor(
                  spec: spec,
                  isKnown: isKnown,
                  onChanged: (b) => update((s) => s.copyWith(body: b)),
                ),
                RequestSection.auth => _scroll(
                  AuthEditor(
                    auth: spec.auth,
                    onChanged: (a) => update((s) => s.copyWith(auth: a)),
                    inheritNote: _InheritedAuthNote(collectionId: spec.collectionId),
                  ),
                ),
                RequestSection.vars => _scroll(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      VariablesEditor(
                        variables: spec.variables,
                        options: () => variableOptions(chain),
                        onChanged: (v) => update((s) => s.copyWith(variables: v)),
                      ),
                      const SizedBox(height: RqSpace.m),
                      Text(
                        'Request variables win over environment, folder and global ones.',
                        style: RqText.of(context).caption,
                      ),
                    ],
                  ),
                ),
                RequestSection.extract => _scroll(
                  ExtractEditor(
                    rules: spec.extractors,
                    onChanged: (rules) => update((s) => s.copyWith(extractors: rules)),
                  ),
                ),
                RequestSection.settings => _scroll(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SettingsEditor(
                        settings: spec.settings,
                        defaults: ref.watch(defaultSettingsProvider),
                        onChanged: (v) => update((s) => s.copyWith(settings: v)),
                      ),
                      if (spec.extras[postmanEventsKey] case final List<Object?> events when events.isNotEmpty)
                        ImportedScripts(events: events),
                    ],
                  ),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _scroll(Widget child) => SingleChildScrollView(padding: const EdgeInsets.all(RqSpace.l), child: child);
}

class _UrlBar extends ConsumerStatefulWidget {
  const _UrlBar({required this.tab, required this.isKnown, required this.options, required this.describe});

  final RequestTab tab;
  final bool Function(String) isKnown;
  final List<RqVariableOption> Function() options;
  final RqVariableDescriber describe;

  @override
  ConsumerState<_UrlBar> createState() => _UrlBarState();
}

class _UrlBarState extends ConsumerState<_UrlBar> {
  late final RqVariableController _url = RqVariableController(
    text: widget.tab.spec.url,
    isKnown: widget.isKnown,
    pathParams: true,
  );
  String _last = '';

  @override
  void initState() {
    super.initState();
    _last = _url.text;
    urlFocusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(_UrlBar old) {
    super.didUpdateWidget(old);
    _url.isKnown = widget.isKnown;
    final url = widget.tab.spec.url;
    if (url != _url.text) {
      final atEnd = _url.selection.baseOffset >= _url.text.length;
      _url.value = TextEditingValue(
        text: url,
        selection: TextSelection.collapsed(offset: atEnd ? url.length : _url.selection.baseOffset.clamp(0, url.length)),
      );
      _last = url;
    }
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    urlFocusNode.removeListener(_onFocus);
    _url.dispose();
    super.dispose();
  }

  /// The text inserted by the last edit, or '' when text was only removed.
  static String _inserted(String before, String after) {
    var start = 0;
    while (start < before.length && start < after.length && before[start] == after[start]) {
      start++;
    }
    var endB = before.length;
    var endA = after.length;
    while (endB > start && endA > start && before[endB - 1] == after[endA - 1]) {
      endB--;
      endA--;
    }
    return after.substring(start, endA);
  }

  Future<void> _onChanged(String value) async {
    final inserted = _inserted(_last, value);
    _last = value;
    final tabs = ref.read(tabsProvider.notifier);
    // A paste that starts with "curl" fills the whole request. Read the
    // clipboard itself: the single-line field has already dropped newlines.
    if (inserted.length > 5 && inserted.trimLeft().startsWith('curl')) {
      final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      final command = CurlImporter.looksLikeCurl(clip) ? clip : inserted;
      if (CurlImporter.looksLikeCurl(command) && mounted) {
        if (RequestActions.applyCurl(context, ref, widget.tab.id, command)) return;
      }
    }
    tabs.updateSpec(
      widget.tab.id,
      (s) => s.copyWith(
        url: value,
        params: UrlQuery.paramsForUrl(value, s.params),
        pathParams: PathParams.sync(value, s.pathParams),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final tab = widget.tab;
    final spec = tab.spec;
    final tabs = ref.read(tabsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.all(RqSpace.l),
      child: Row(
        children: [
          Expanded(
            // The URL wins space over "Try a sample", which is Flexible.
            flex: 4,
            child: Container(
              height: RqSize.controlLarge,
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: RqRadius.mAll,
                border: Border.all(color: urlFocusNode.hasFocus ? c.accent : c.line),
              ),
              child: Row(
                children: [
                  PopupMenuButton<HttpMethod>(
                    tooltip: 'Method',
                    initialValue: spec.method,
                    onSelected: (m) => tabs.updateSpec(tab.id, (s) => s.copyWith(method: m)),
                    itemBuilder: (_) => [
                      for (final m in HttpMethod.values)
                        PopupMenuItem(value: m, height: 32, child: RqMethodBadge(m.label, width: 70, fontSize: 12)),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: c.line)),
                      ),
                      child: Row(
                        children: [
                          RqMethodBadge(spec.method.label, width: 56, fontSize: 12),
                          Icon(Icons.expand_more, size: 14, color: c.faint),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {const SingleActivator(LogicalKeyboardKey.enter): () => tabs.send(tab.id)},
                      child: RqVariableHover(
                        controller: _url,
                        describe: widget.describe,
                        child: RqVariableAutocomplete(
                          controller: _url,
                          focusNode: urlFocusNode,
                          options: widget.options,
                          onInserted: _onChanged,
                          child: RqTextField(
                            controller: _url,
                            focusNode: urlFocusNode,
                            mono: true,
                            borderless: true,
                            height: RqSize.controlLarge - 2,
                            hint: 'Enter a URL or paste a cURL command',
                            semanticLabel: 'Request URL',
                            focusOutline: false,
                            onChanged: _onChanged,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: RqSpace.s),
          if (!tab.isQuick) ...[
            RqIconButton(
              icon: tab.spec.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
              tooltip: tab.spec.favorite ? keys('Remove from favourites (⇧⌘F)') : keys('Add to favourites (⇧⌘F)'),
              color: tab.spec.favorite ? RqColors.of(context).warning : null,
              onPressed: () => WorkspaceActions.toggleFavorite(ref, tab.savedRequestId!),
            ),
            const SizedBox(width: RqSpace.s),
          ],
          if (tab.isRunning)
            RqButton(
              label: 'Cancel',
              size: RqButtonSize.large,
              icon: Icons.stop_circle_outlined,
              onPressed: () => tabs.cancel(tab.id),
            )
          else
            RqButton(
              label: 'Send',
              variant: RqButtonVariant.primary,
              size: RqButtonSize.large,
              // "Ctrl+Enter" is too wide for the button; elsewhere it is a tooltip.
              shortcut: defaultTargetPlatform == TargetPlatform.macOS ? '⌘↵' : null,
              tooltip: defaultTargetPlatform == TargetPlatform.macOS ? null : 'Send (Ctrl+Enter)',
              onPressed: () => tabs.send(tab.id),
            ),
          const SizedBox(width: RqSpace.s),
          RqButton(
            label: 'Save',
            size: RqButtonSize.large,
            icon: tab.dirty ? Icons.circle : Icons.bookmark_border,
            tooltip: tab.isQuick ? keys('Save to workspace (⌘S)') : keys('Save changes (⌘S)'),
            onPressed: tab.isQuick || tab.dirty ? () => RequestActions.save(context, ref, tab.id) : null,
          ),
          const SizedBox(width: RqSpace.xs),
          RqIconButton(
            icon: Icons.code,
            tooltip: keys('Generate code (⌥⌘C)'),
            onPressed: () => showCodegenDialog(context, tab.spec),
          ),
          if (spec.url.isEmpty) ...[
            const SizedBox(width: RqSpace.s),
            Flexible(
              child: Tooltip(
                message: 'Fill this tab with an example cURL command',
                child: TextButton(
                  onPressed: () => RequestActions.applyCurl(context, ref, tab.id, _sampleCurl),
                  child: Text(
                    'Try a sample',
                    style: t.caption.copyWith(color: c.accent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _sampleCurl = r'''curl -X POST 'https://httpbin.org/anything?source=reqly' \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer demo-token' \
  -d '{"name":"Ada Lovelace","role":"admin"}' ''';
}

enum _BodyKind { none, json, text, xml, form, multipart }

class _BodyEditor extends StatefulWidget {
  const _BodyEditor({required this.spec, required this.isKnown, required this.onChanged});

  final RequestSpec spec;
  final bool Function(String) isKnown;
  final ValueChanged<RequestBody> onChanged;

  @override
  State<_BodyEditor> createState() => _BodyEditorState();
}

class _BodyEditorState extends State<_BodyEditor> {
  late final _text = RqVariableController(text: _textOf(widget.spec.body), isKnown: widget.isKnown);
  String? _jsonError;

  static String _textOf(RequestBody b) => switch (b) {
    JsonBody(:final text) || TextBody(:final text) || XmlBody(:final text) => text,
    _ => '',
  };

  static _BodyKind _kind(RequestBody b) => switch (b) {
    NoBody() => _BodyKind.none,
    JsonBody() => _BodyKind.json,
    TextBody() => _BodyKind.text,
    XmlBody() => _BodyKind.xml,
    FormUrlEncodedBody() => _BodyKind.form,
    MultipartBody() => _BodyKind.multipart,
  };

  @override
  void didUpdateWidget(_BodyEditor old) {
    super.didUpdateWidget(old);
    _text.isKnown = widget.isKnown;
    final text = _textOf(widget.spec.body);
    if (text != _text.text && _kind(widget.spec.body) != _BodyKind.form) _text.text = text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _switch(_BodyKind kind) {
    final text = _text.text;
    final body = widget.spec.body;
    widget.onChanged(switch (kind) {
      _BodyKind.none => const NoBody(),
      _BodyKind.json => JsonBody(text),
      _BodyKind.text => TextBody(text),
      _BodyKind.xml => XmlBody(text),
      _BodyKind.form => FormUrlEncodedBody(body is FormUrlEncodedBody ? body.fields : const []),
      _BodyKind.multipart => MultipartBody(body is MultipartBody ? body.parts : const []),
    });
  }

  void _format() {
    try {
      final pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(_text.text));
      setState(() => _jsonError = null);
      widget.onChanged(JsonBody(pretty));
    } on FormatException catch (e) {
      setState(() => _jsonError = 'Not valid JSON: ${e.message}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final body = widget.spec.body;
    final kind = _kind(body);
    return Padding(
      padding: const EdgeInsets.all(RqSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RqSegmented<_BodyKind>(
                semanticLabel: 'Body type',
                segments: const [
                  RqSegment(_BodyKind.none, 'None'),
                  RqSegment(_BodyKind.json, 'JSON'),
                  RqSegment(_BodyKind.text, 'Text'),
                  RqSegment(_BodyKind.xml, 'XML'),
                  RqSegment(_BodyKind.form, 'Form'),
                  RqSegment(_BodyKind.multipart, 'Multipart'),
                ],
                value: kind,
                onChanged: _switch,
              ),
              const Spacer(),
              if (kind == _BodyKind.json)
                RqButton(
                  label: 'Format',
                  icon: Icons.auto_fix_high,
                  size: RqButtonSize.compact,
                  variant: RqButtonVariant.ghost,
                  onPressed: _format,
                ),
            ],
          ),
          const SizedBox(height: RqSpace.m),
          if (_jsonError != null && kind == _BodyKind.json)
            Padding(
              padding: const EdgeInsets.only(bottom: RqSpace.s),
              child: Text(_jsonError!, style: t.caption.copyWith(color: c.danger)),
            ),
          Expanded(
            child: switch (kind) {
              _BodyKind.none => RqEmptyState(
                title: 'This request has no body',
                message: widget.spec.method.allowsBody
                    ? 'Pick a body type above.'
                    : '${widget.spec.method.label} requests usually have no body.',
              ),
              _BodyKind.json || _BodyKind.text || _BodyKind.xml => RqVariableHover(
                controller: _text,
                child: RqTextField(
                  controller: _text,
                  mono: true,
                  maxLines: null,
                  hint: kind == _BodyKind.json ? '{ "key": "value" }' : null,
                  semanticLabel: 'Request body',
                  onChanged: (v) {
                    if (_jsonError != null) setState(() => _jsonError = null);
                    widget.onChanged(switch (kind) {
                      _BodyKind.json => JsonBody(v),
                      _BodyKind.xml => XmlBody(v),
                      _ => TextBody(v, contentType: body is TextBody ? body.contentType : null),
                    });
                  },
                ),
              ),
              _BodyKind.form => SingleChildScrollView(
                child: RqKeyValueEditor(
                  rows: toRows((body as FormUrlEncodedBody).fields),
                  newId: newId,
                  keyHint: 'Field',
                  isKnownVariable: widget.isKnown,
                  onChanged: (rows) => widget.onChanged(FormUrlEncodedBody(fromRows(rows))),
                ),
              ),
              _BodyKind.multipart => _MultipartEditor(
                body: body as MultipartBody,
                isKnown: widget.isKnown,
                onChanged: widget.onChanged,
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// Multipart fields. A value that starts with `@` is a file path, as in curl.
class _MultipartEditor extends StatelessWidget {
  const _MultipartEditor({required this.body, required this.isKnown, required this.onChanged});

  final MultipartBody body;
  final bool Function(String) isKnown;
  final ValueChanged<RequestBody> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    final rows = [
      for (final p in body.parts)
        RqKvRow(
          id: p.id,
          key: p.key,
          value: p.kind == MultipartKind.file ? '@${p.filePaths.join(',')}' : p.value,
          enabled: p.enabled,
        ),
    ];
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RqKeyValueEditor(
            rows: rows,
            newId: newId,
            keyHint: 'Field',
            valueHint: 'Value or @/path/to/file',
            isKnownVariable: isKnown,
            onChanged: (rows) {
              final old = {for (final p in body.parts) p.id: p};
              onChanged(
                MultipartBody([
                  for (final r in rows)
                    r.value.startsWith('@')
                        ? MultipartPart(
                            id: r.id,
                            key: r.key,
                            kind: MultipartKind.file,
                            filePaths: r.value
                                .substring(1)
                                .split(',')
                                .map((s) => s.trim())
                                .where((s) => s.isNotEmpty)
                                .toList(),
                            contentType: old[r.id]?.contentType,
                            enabled: r.enabled,
                          )
                        : MultipartPart(id: r.id, key: r.key, value: r.value, enabled: r.enabled),
                ]),
              );
            },
          ),
          const SizedBox(height: RqSpace.m),
          Text('Start a value with @ to send a file, for example @/Users/me/avatar.png.', style: t.caption),
        ],
      ),
    );
  }
}

class _SettingsEditor extends StatelessWidget {
  const _SettingsEditor({required this.settings, required this.defaults, required this.onChanged});

  final RequestSettings settings;
  final EffectiveSettings defaults;
  final ValueChanged<RequestSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    Widget toggle(String title, String detail, bool value, ValueChanged<bool> onChanged, {Color? warn}) => Padding(
      padding: const EdgeInsets.only(bottom: RqSpace.l),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.bodyStrong),
                Text(detail, style: t.caption.copyWith(color: warn ?? c.muted)),
              ],
            ),
          ),
          RqSwitch(label: title, value: value, onChanged: onChanged),
        ],
      ),
    );
    final verify = settings.verifyTls ?? defaults.verifyTls;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Timeout', style: t.bodyStrong),
                    Text(
                      'Whole request, in milliseconds. Default ${defaults.timeout.inMilliseconds}.',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 120,
                child: _NumberField(
                  value: settings.timeoutMs,
                  hint: '${defaults.timeout.inMilliseconds}',
                  onChanged: (v) => onChanged(
                    RequestSettings(
                      timeoutMs: v,
                      followRedirects: settings.followRedirects,
                      maxRedirects: settings.maxRedirects,
                      verifyTls: settings.verifyTls,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: RqSpace.l),
          toggle(
            'Follow redirects',
            'Up to ${settings.maxRedirects ?? defaults.maxRedirects} hops. Credentials are not sent to other hosts.',
            settings.followRedirects ?? defaults.followRedirects,
            (v) => onChanged(settings.copyWith(followRedirects: v)),
          ),
          toggle(
            'Verify TLS certificates',
            verify
                ? 'On. Self-signed or expired certificates are rejected.'
                : 'Off. Use only for local servers you control.',
            verify,
            (v) => onChanged(settings.copyWith(verifyTls: v)),
            warn: verify ? null : c.warning,
          ),
        ],
      ),
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({required this.value, required this.hint, required this.onChanged});

  final int? value;
  final String hint;
  final ValueChanged<int?> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _c = TextEditingController(text: widget.value?.toString() ?? '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: RqText.of(context).code,
    decoration: InputDecoration(hintText: widget.hint),
    onChanged: (v) => widget.onChanged(v.isEmpty ? null : int.tryParse(v)),
  );
}

/// Under Inherit: which folder supplies auth, with a link to its settings.
class _InheritedAuthNote extends ConsumerWidget {
  const _InheritedAuthNote({required this.collectionId});

  final String? collectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = RqText.of(context);
    final c = RqColors.of(context);
    if (collectionId == null) {
      return Text('Requests at the top level have no folder to inherit from, so no auth is sent.', style: t.caption);
    }
    final tree = ref.watch(workspaceTreeProvider).value;
    final folders = {for (final (f, _) in tree?.flatFolders ?? const <(Collection, int)>[]) f.id: f};
    Collection? source;
    AuthConfig? auth;
    String? id = collectionId;
    final seen = <String>{};
    while (id != null && seen.add(id)) {
      final f = folders[id];
      if (f == null) break;
      if (f.authJson != null) {
        final a = AuthConfig.fromJson((jsonDecode(f.authJson!) as Map).cast<String, Object?>());
        if (a is! InheritAuth) {
          source = f;
          auth = a;
          break;
        }
      }
      id = f.parentId;
    }
    final own = folders[collectionId];
    final summary = switch (auth) {
      BearerAuth(:final token) => 'Bearer $token',
      BasicAuth(:final username) => 'Basic · $username',
      ApiKeyAuth(:final name) => 'API key · $name',
      NoAuth() => 'No auth',
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.m, vertical: RqSpace.s + 1),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: RqRadius.mAll,
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          Icon(Icons.subdirectory_arrow_right, size: 14, color: c.muted),
          const SizedBox(width: RqSpace.s),
          Expanded(
            child: source == null
                ? Text('No folder above this request sets auth, so none is sent.', style: t.caption)
                : Text.rich(
                    TextSpan(
                      style: t.caption,
                      children: [
                        const TextSpan(text: 'Inherited from folder '),
                        TextSpan(
                          text: source.name,
                          style: t.caption.copyWith(color: c.text, fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: ' · $summary'),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          if (source ?? own case final target?)
            RqButton(
              label: source == null ? 'Set on folder' : 'Edit folder',
              size: RqButtonSize.compact,
              variant: RqButtonVariant.ghost,
              onPressed: () => showFolderSettings(context, ref, target),
            ),
        ],
      ),
    );
  }
}

/// Postman scripts that came with an imported request. Shown as read-only
/// text; Reqly never runs them.
class ImportedScripts extends StatelessWidget {
  const ImportedScripts({super.key, required this.events});

  final List<Object?> events;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final scripts = [
      for (final e in events)
        if (e is Map)
          (
            e['listen'] == 'prerequest' ? 'Pre-request' : (e['listen'] == 'test' ? 'Tests' : '${e['listen']}'),
            postmanScriptText(e),
          ),
    ].where((s) => s.$2.trim().isNotEmpty).toList();
    if (scripts.isEmpty) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: RqSpace.l),
          Row(
            children: [
              Text('Imported scripts', style: t.bodyStrong),
              const SizedBox(width: RqSpace.s),
              RqTag('not run', color: c.warning),
            ],
          ),
          Text(
            'From Postman. Reqly keeps them for reference and never runs them. They are exported again to Postman.',
            style: t.caption,
          ),
          for (final (label, code) in scripts) ...[
            const SizedBox(height: RqSpace.m),
            Text(label, style: t.caption.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: RqSpace.xs),
            Container(
              padding: const EdgeInsets.all(RqSpace.m),
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: RqRadius.mAll,
                border: Border.all(color: c.line),
              ),
              child: SelectableText(code, style: t.code),
            ),
          ],
        ],
      ),
    );
  }
}
