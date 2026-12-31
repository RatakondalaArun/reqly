import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

void main() => runApp(const GalleryApp());

/// Every reqly_ui widget on one page, in light and dark.
class GalleryApp extends StatefulWidget {
  const GalleryApp({super.key});

  @override
  State<GalleryApp> createState() => _GalleryAppState();
}

class _GalleryAppState extends State<GalleryApp> {
  ThemeMode _mode = ThemeMode.system;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'reqly_ui gallery',
    debugShowCheckedModeBanner: false,
    theme: RqTheme.light(),
    darkTheme: RqTheme.dark(),
    themeMode: _mode,
    home: RqToaster(
      child: _Gallery(mode: _mode, onMode: (m) => setState(() => _mode = m)),
    ),
  );
}

class _Gallery extends StatefulWidget {
  const _Gallery({required this.mode, required this.onMode});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  var _rows = const [
    RqKvRow(id: '1', key: 'Accept', value: 'application/json'),
    RqKvRow(id: '2', key: 'Authorization', value: 'Bearer {{token}}', secret: true),
    RqKvRow(id: '3', key: 'X-Debug', value: '1', enabled: false),
  ];
  var _tab = 'params';
  var _activeTab = 'a';
  var _seq = 10;
  final _url = RqVariableController(text: '{{baseUrl}}/v1/users?page={{page}}', isKnown: (n) => n == 'baseUrl');

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    Widget section(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: RqSpace.xxxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RqSectionLabel(title),
          const SizedBox(height: RqSpace.l),
          child,
        ],
      ),
    );

    return Scaffold(
      body: Column(
        children: [
          Container(
            height: RqSize.titleBar,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
            decoration: BoxDecoration(
              color: c.panel,
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                Text('reqly_ui', style: t.bodyStrong),
                const Spacer(),
                RqSegmented<ThemeMode>(
                  semanticLabel: 'Theme',
                  segments: const [
                    RqSegment(ThemeMode.light, 'Light', icon: Icons.light_mode_outlined),
                    RqSegment(ThemeMode.dark, 'Dark', icon: Icons.dark_mode_outlined),
                    RqSegment(ThemeMode.system, 'Auto', icon: Icons.brightness_auto_outlined),
                  ],
                  value: widget.mode,
                  onChanged: widget.onMode,
                ),
              ],
            ),
          ),
          RqTabStrip(
            tabs: const [
              RqTabItem(id: 'a', title: 'List users', method: 'GET'),
              RqTabItem(id: 'b', title: 'Create user', method: 'POST', dirty: true),
              RqTabItem(id: 'c', title: 'Quick request', method: 'DELETE', italic: true),
            ],
            activeId: _activeTab,
            onSelect: (id) => setState(() => _activeTab = id),
            onClose: (_) {},
            onNew: () {},
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(RqSpace.xxxl),
              children: [
                section(
                  'Buttons',
                  Wrap(
                    spacing: RqSpace.m,
                    runSpacing: RqSpace.m,
                    children: [
                      RqButton(label: 'Send', variant: RqButtonVariant.primary, shortcut: '⌘↵', onPressed: () {}),
                      RqButton(label: 'Save', icon: Icons.bookmark_border, onPressed: () {}),
                      RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () {}),
                      RqButton(label: 'Delete', variant: RqButtonVariant.danger, onPressed: () {}),
                      const RqButton(label: 'Disabled'),
                      const RqButton(label: 'Sending', variant: RqButtonVariant.primary, loading: true),
                      RqIconButton(icon: Icons.copy, tooltip: 'Copy', onPressed: () {}),
                    ],
                  ),
                ),
                section(
                  'Badges',
                  Wrap(
                    spacing: RqSpace.l,
                    runSpacing: RqSpace.m,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (final m in ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'])
                        RqMethodBadge(m, width: null),
                      const RqStatusBadge(code: 200, reason: 'OK'),
                      const RqStatusBadge(code: 301, reason: 'Moved'),
                      const RqStatusBadge(code: 404, reason: 'Not Found'),
                      const RqStatusBadge(code: 500, reason: 'Server Error'),
                      const RqKbd('⌘K'),
                      const RqTag('cURL'),
                      RqTag('TLS off', color: c.warning, icon: Icons.lock_open),
                    ],
                  ),
                ),
                section(
                  'URL field with variables',
                  RqTextField(controller: _url, mono: true, height: RqSize.controlLarge),
                ),
                section(
                  'Tabs',
                  RqUnderlineTabs<String>(
                    tabs: const [
                      RqSegment('params', 'Params', badge: '2'),
                      RqSegment('headers', 'Headers', badge: '3'),
                      RqSegment('body', 'Body'),
                      RqSegment('auth', 'Auth'),
                    ],
                    value: _tab,
                    onChanged: (v) => setState(() => _tab = v),
                  ),
                ),
                section(
                  'Key / value editor',
                  RqKeyValueEditor(
                    rows: _rows,
                    allowSecret: true,
                    newId: () => '${_seq++}',
                    isKnownVariable: (n) => n == 'token',
                    onChanged: (r) => setState(() => _rows = r),
                  ),
                ),
                section(
                  'Tree',
                  SizedBox(
                    width: RqSize.sidebar,
                    child: Column(
                      children: [
                        RqTreeRow(label: 'Users', icon: Icons.folder_outlined, expanded: true, onToggle: () {}),
                        RqTreeRow(label: 'List users', method: 'GET', depth: 1, selected: true, onTap: () {}),
                        RqTreeRow(label: 'Create user', method: 'POST', depth: 1, onTap: () {}),
                        RqTreeRow(label: 'Auth', icon: Icons.folder_outlined, expanded: false, onToggle: () {}),
                      ],
                    ),
                  ),
                ),
                section(
                  'Code view',
                  Container(
                    height: 180,
                    decoration: BoxDecoration(
                      border: Border.all(color: c.line),
                      borderRadius: RqRadius.lAll,
                    ),
                    child: const RqCodeView(
                      language: RqCodeLanguage.json,
                      text: '{\n  "id": 42,\n  "name": "Ada Lovelace",\n  "admin": true,\n  "team": null\n}',
                    ),
                  ),
                ),
                section('Banner', const RqBanner(message: 'TLS verification is off for this request.')),
                section(
                  'Overlays',
                  Wrap(
                    spacing: RqSpace.m,
                    children: [
                      RqButton(
                        label: 'Command palette',
                        shortcut: '⌘K',
                        onPressed: () => RqCommandPalette.show(
                          context,
                          items: [
                            RqPaletteItem(
                              id: '1',
                              label: 'New request',
                              icon: Icons.add,
                              shortcut: '⌘N',
                              onSelect: () {},
                            ),
                            RqPaletteItem(
                              id: '2',
                              label: 'List users',
                              method: 'GET',
                              section: 'Requests',
                              onSelect: () {},
                            ),
                          ],
                        ),
                      ),
                      RqButton(
                        label: 'Toast',
                        onPressed: () => RqToaster.of(context).show(
                          'Filled from cURL',
                          detail: 'POST · 2 headers · JSON body · Bearer auth',
                          tone: RqToastTone.success,
                          actions: [RqToastAction('Undo', () {}), RqToastAction('Save', () {})],
                        ),
                      ),
                      RqButton(
                        label: 'Dialog',
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => RqDialog(
                            title: 'Save request',
                            actions: [
                              RqButton(
                                label: 'Cancel',
                                variant: RqButtonVariant.ghost,
                                onPressed: () => Navigator.pop(context),
                              ),
                              RqButton(
                                label: 'Save',
                                variant: RqButtonVariant.primary,
                                onPressed: () => Navigator.pop(context),
                              ),
                            ],
                            child: const RqTextField(hint: 'Name', autofocus: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                section(
                  'Empty state',
                  const RqEmptyState(
                    icon: Icons.send_outlined,
                    title: 'Send a request to see the response',
                    message: 'Press ⌘↵ to send.',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
