import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../data/secrets/secret_store.dart';
import '../../data/settings/app_prefs.dart';
import '../../platform/hotkey.dart';
import '../../state/providers.dart';
import '../shell/app_title_bar.dart';
import '../shell/shortcut_map.dart';
import '../workspace/prompt.dart';
import 'about.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final mode = ref.watch(themeModeProvider);
    final prefs = ref.watch(prefsProvider);
    final defaults = ref.watch(defaultSettingsProvider);
    final controller = ref.read(prefsProvider.notifier);
    final hotkeyError = ref.watch(hotkeyStatusProvider);
    ref.watch(secretStatusProvider);
    final hasProxyPassword = ref.read(secretStoreProvider).peek(SecretStore.proxyKey) != null;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;

    Widget row(String title, String detail, Widget control, {Color? detailColor}) => Container(
      padding: const EdgeInsets.symmetric(vertical: RqSpace.l),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.bodyStrong),
                const SizedBox(height: 2),
                Text(detail, style: t.caption.copyWith(color: detailColor)),
              ],
            ),
          ),
          const SizedBox(width: RqSpace.l),
          control,
        ],
      ),
    );

    Future<void> setVerify(bool on) async {
      if (!on) {
        final ok = await confirmDanger(
          context,
          title: 'Turn off TLS verification?',
          message:
              'Every request that does not set its own value will accept any certificate, including forged '
              'ones. Use this only with local servers you control.',
          action: 'Turn off',
        );
        if (!ok) return;
      }
      await controller.set(prefs.copyWith(verifyTls: on));
    }

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => context.go('/')},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              AppTitleBar(
                children: [
                  RqIconButton(icon: Icons.arrow_back, tooltip: 'Back (Esc)', onPressed: () => context.go('/')),
                  const SizedBox(width: RqSpace.s),
                  Text('Settings', style: t.bodyStrong),
                ],
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: RqSpace.xxl, horizontal: RqSpace.xxxl),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const RqSectionLabel('Appearance'),
                            row(
                              'Theme',
                              'Auto follows your system setting and switches when it changes.',
                              RqSegmented<ThemeMode>(
                                semanticLabel: 'Theme',
                                segments: const [
                                  RqSegment(ThemeMode.light, 'Light', icon: Icons.light_mode_outlined),
                                  RqSegment(ThemeMode.dark, 'Dark', icon: Icons.dark_mode_outlined),
                                  RqSegment(ThemeMode.system, 'Auto', icon: Icons.brightness_auto_outlined),
                                ],
                                value: mode,
                                onChanged: ref.read(themeModeProvider.notifier).set,
                              ),
                            ),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Requests'),
                            row(
                              'Timeout',
                              'Whole request, in milliseconds, when a request does not set its own.',
                              PrefField(
                                label: 'Default timeout',
                                value: '${prefs.timeoutMs}',
                                width: 110,
                                digits: true,
                                onCommit: (v) {
                                  final n = int.tryParse(v);
                                  if (n != null && n >= 100) controller.set(prefs.copyWith(timeoutMs: n));
                                },
                              ),
                            ),
                            row(
                              'Follow redirects',
                              'Up to this many hops. Credentials are not sent to other hosts.',
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PrefField(
                                    label: 'Maximum redirects',
                                    value: '${prefs.maxRedirects}',
                                    width: 60,
                                    digits: true,
                                    onCommit: (v) {
                                      final n = int.tryParse(v);
                                      if (n != null) controller.set(prefs.copyWith(maxRedirects: n.clamp(0, 50)));
                                    },
                                  ),
                                  const SizedBox(width: RqSpace.m),
                                  RqSwitch(
                                    label: 'Follow redirects',
                                    value: prefs.followRedirects,
                                    onChanged: (v) => controller.set(prefs.copyWith(followRedirects: v)),
                                  ),
                                ],
                              ),
                            ),
                            row(
                              'Verify TLS certificates',
                              prefs.verifyTls
                                  ? 'On. A request can still turn it off in its Settings tab.'
                                  : 'Off for every request that does not set its own value.',
                              RqSwitch(label: 'Verify TLS certificates', value: prefs.verifyTls, onChanged: setVerify),
                              detailColor: prefs.verifyTls ? null : c.danger,
                            ),
                            row(
                              'Response size',
                              'Larger bodies are kept on disk; above the limit the request stops.',
                              Text(
                                '${defaults.maxInMemoryBytes ~/ (1024 * 1024)} MB / '
                                '${defaults.maxBodyBytes ~/ (1024 * 1024)} MB',
                                style: t.code,
                              ),
                            ),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Proxy'),
                            row(
                              'Mode',
                              switch (prefs.proxyMode) {
                                ProxyMode.none => 'Requests go straight to the server.',
                                ProxyMode.system =>
                                  'Reads HTTPS_PROXY, HTTP_PROXY and NO_PROXY from the environment Reqly was '
                                      'started with. macOS network settings are not read.',
                                ProxyMode.manual => 'Every request goes through this proxy, except the bypass list.',
                              },
                              RqSegmented<ProxyMode>(
                                semanticLabel: 'Proxy mode',
                                segments: const [
                                  RqSegment(ProxyMode.none, 'None'),
                                  RqSegment(ProxyMode.system, 'System'),
                                  RqSegment(ProxyMode.manual, 'Manual'),
                                ],
                                value: prefs.proxyMode,
                                onChanged: (m) => controller.set(prefs.copyWith(proxyMode: m)),
                              ),
                            ),
                            if (prefs.proxyMode == ProxyMode.manual) ...[
                              row(
                                'Host and port',
                                'For example proxy.example.com and 8080.',
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    PrefField(
                                      label: 'Proxy host',
                                      value: prefs.proxyHost,
                                      width: 200,
                                      hint: 'proxy.example.com',
                                      onCommit: (v) => controller.set(prefs.copyWith(proxyHost: v.trim())),
                                    ),
                                    const SizedBox(width: RqSpace.s),
                                    PrefField(
                                      label: 'Proxy port',
                                      value: '${prefs.proxyPort}',
                                      width: 76,
                                      digits: true,
                                      onCommit: (v) {
                                        final n = int.tryParse(v);
                                        if (n != null && n > 0 && n < 65536) {
                                          controller.set(prefs.copyWith(proxyPort: n));
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              row(
                                'User name and password',
                                'Optional. The password is kept in the system keychain.',
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    PrefField(
                                      label: 'Proxy user name',
                                      value: prefs.proxyUser,
                                      width: 130,
                                      onCommit: (v) => controller.set(prefs.copyWith(proxyUser: v.trim())),
                                    ),
                                    const SizedBox(width: RqSpace.s),
                                    PrefField(
                                      label: 'Proxy password',
                                      value: '',
                                      width: 130,
                                      obscure: true,
                                      hint: hasProxyPassword ? '•••••• saved' : 'Password',
                                      clearOnCommit: true,
                                      onCommit: (v) {
                                        if (v.isNotEmpty) controller.setProxyPassword(v);
                                      },
                                    ),
                                    if (hasProxyPassword)
                                      RqIconButton(
                                        icon: Icons.close,
                                        tooltip: 'Forget the proxy password',
                                        onPressed: () => controller.setProxyPassword(''),
                                      ),
                                  ],
                                ),
                              ),
                              row(
                                'Bypass',
                                'Hosts reached directly, separated by commas. *.example.com matches subdomains.',
                                PrefField(
                                  label: 'Proxy bypass list',
                                  value: prefs.proxyBypass,
                                  width: 260,
                                  onCommit: (v) => controller.set(prefs.copyWith(proxyBypass: v)),
                                ),
                              ),
                            ],
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Global shortcut'),
                            row(
                              'Bring Reqly to the front with a new quick tab',
                              hotkeyError ??
                                  'Works from any app while Reqly is running. '
                                      '${defaultTargetPlatform == TargetPlatform.linux ? 'Not available on Wayland. ' : ''}'
                                      'Off by default.',
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  RqHotkeyRecorder(
                                    value: prefs.hotkey,
                                    mac: mac,
                                    onChanged: (v) => controller.set(prefs.copyWith(hotkey: v)),
                                  ),
                                  const SizedBox(width: RqSpace.m),
                                  RqSwitch(
                                    label: 'Global shortcut',
                                    value: prefs.hotkeyEnabled,
                                    onChanged: (v) => controller.set(prefs.copyWith(hotkeyEnabled: v)),
                                  ),
                                ],
                              ),
                              detailColor: hotkeyError == null ? null : c.danger,
                            ),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Keyboard shortcuts'),
                            RqShortcutSheet(groups: shortcutGroups()),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Privacy'),
                            row(
                              'Storage',
                              'Everything stays on this computer. Reqly has no account and sends no telemetry.',
                              const SizedBox(),
                            ),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('About'),
                            const SizedBox(height: RqSpace.m),
                            const AboutSection(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A text field that saves when Enter is pressed or focus leaves it.
class PrefField extends StatefulWidget {
  const PrefField({
    super.key,
    required this.label,
    required this.value,
    required this.onCommit,
    this.width = 120,
    this.hint,
    this.digits = false,
    this.obscure = false,
    this.clearOnCommit = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onCommit;
  final double width;
  final String? hint;
  final bool digits;
  final bool obscure;

  /// Empties the field after saving (passwords).
  final bool clearOnCommit;

  @override
  State<PrefField> createState() => _PrefFieldState();
}

class _PrefFieldState extends State<PrefField> {
  late final _controller = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(PrefField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final text = _controller.text;
    if (text != widget.value) widget.onCommit(text);
    if (widget.clearOnCommit) _controller.clear();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    child: RqTextField(
      controller: _controller,
      focusNode: _focus,
      mono: widget.digits,
      obscure: widget.obscure,
      hint: widget.hint,
      semanticLabel: widget.label,
      onSubmitted: (_) => _commit(),
    ),
  );
}
