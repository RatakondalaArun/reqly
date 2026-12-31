import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final mode = ref.watch(themeModeProvider);
    final defaults = ref.watch(defaultSettingsProvider);

    Widget row(String title, String detail, Widget control) => Container(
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
                Text(detail, style: t.caption),
              ],
            ),
          ),
          control,
        ],
      ),
    );

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => context.go('/')},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Column(
            children: [
              Container(
                height: RqSize.titleBar,
                padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
                decoration: BoxDecoration(
                  color: c.bg,
                  border: Border(bottom: BorderSide(color: c.line)),
                ),
                child: Row(
                  children: [
                    RqIconButton(icon: Icons.arrow_back, tooltip: 'Back (Esc)', onPressed: () => context.go('/')),
                    const SizedBox(width: RqSpace.s),
                    Text('Settings', style: t.bodyStrong),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: RqSpace.xxl, horizontal: RqSpace.xxxl),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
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
                              'Applies when a request does not set its own.',
                              Text('${defaults.timeout.inSeconds} s', style: t.code),
                            ),
                            row(
                              'Redirects',
                              'Followed automatically, up to this many hops.',
                              Text('${defaults.maxRedirects}', style: t.code),
                            ),
                            row(
                              'Response size',
                              'Larger bodies are kept on disk; above the limit the request stops.',
                              Text(
                                '${defaults.maxInMemoryBytes ~/ (1024 * 1024)} MB / ${defaults.maxBodyBytes ~/ (1024 * 1024)} MB',
                                style: t.code,
                              ),
                            ),
                            row(
                              'TLS verification',
                              'On by default. Turn it off per request in its Settings tab.',
                              Text('On', style: t.code),
                            ),
                            const SizedBox(height: RqSpace.xxl),
                            const RqSectionLabel('Privacy'),
                            row(
                              'Storage',
                              'Everything stays on this computer. Reqly has no account and sends no telemetry.',
                              const SizedBox(),
                            ),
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
