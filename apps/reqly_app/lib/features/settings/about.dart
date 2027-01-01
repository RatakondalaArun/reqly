import 'dart:ffi' show Abi;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../app_version.dart';
import '../../data/changelog.dart';
import '../../state/providers.dart';

/// `Reqly 0.2.0 (build 2) · macOS arm64`, for the About section and bug reports.
String versionLine() {
  final abi = Abi.current().toString(); // such as macos_arm64
  final parts = abi.split('_');
  final os = switch (parts.first) {
    'macos' => 'macOS',
    'windows' => 'Windows',
    'linux' => 'Linux',
    final other => other,
  };
  return 'Version $appVersion (build $appBuild) · $os ${parts.skip(1).join('_')}'.trim();
}

/// Settings › About: name, version, and the changelog.
class AboutSection extends ConsumerWidget {
  const AboutSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final changelog = ref.watch(changelogProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const RqLogo(size: 44),
            const SizedBox(width: RqSpace.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Reqly', style: t.title),
                  const SizedBox(height: 2),
                  SelectableText(versionLine(), style: t.codeSmall.copyWith(color: c.muted)),
                ],
              ),
            ),
            RqButton(
              label: 'Copy version',
              size: RqButtonSize.compact,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: 'Reqly ${versionLine()}'));
                if (context.mounted) RqToaster.of(context).show('Version copied', duration: const Duration(seconds: 2));
              },
            ),
          ],
        ),
        const SizedBox(height: RqSpace.m),
        Text(
          'Local-first REST client. No account, no cloud, no telemetry. Reqly does not check for updates online: '
          'new versions come from the releases page.',
          style: t.caption,
        ),
        const SizedBox(height: RqSpace.xl),
        const RqSectionLabel("What's new"),
        const SizedBox(height: RqSpace.s),
        changelog.when(
          loading: () => const SizedBox(height: 40),
          error: (e, _) => Text('Could not read the changelog: $e', style: t.caption.copyWith(color: c.danger)),
          data: (releases) => RqChangelogView(releases: releases, installed: appVersion),
        ),
      ],
    );
  }
}

/// The changelog in a dialog, opened on the installed version.
Future<void> showWhatsNew(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => RqDialog(
    title: "What's new in Reqly",
    width: 620,
    actions: [RqButton(label: 'Close', variant: RqButtonVariant.primary, onPressed: () => Navigator.of(context).pop())],
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 520),
      child: SingleChildScrollView(
        child: Consumer(
          builder: (context, ref, _) => ref
              .watch(changelogProvider)
              .when(
                loading: () => const SizedBox(height: 40),
                error: (e, _) => Text('Could not read the changelog: $e', style: RqText.of(context).caption),
                data: (releases) => RqChangelogView(releases: releases, installed: appVersion),
              ),
        ),
      ),
    ),
  ),
);

/// False in tests, so a toast timer does not outlive them.
final updateNoteEnabledProvider = Provider<bool>((ref) => true);

/// After an update, says once which version is now running, with a link to
/// its notes. The last version seen is stored as `last_seen_version`. With
/// none stored, a database that already holds requests or history counts as
/// an update from a version that did not store it.
class UpdateNote {
  static const settingKey = 'last_seen_version';
  static bool _checked = false;

  static Future<void> check(BuildContext context, WidgetRef ref) async {
    if (_checked || !ref.read(updateNoteEnabledProvider)) return;
    _checked = true;
    final settings = ref.read(settingsRepositoryProvider);
    final seen = await settings.get(settingKey);
    if (seen == appVersion) return;
    var show = seen != null;
    if (seen == null) {
      final db = ref.read(databaseProvider);
      final row = await db
          .customSelect('SELECT EXISTS(SELECT 1 FROM requests) OR EXISTS(SELECT 1 FROM history_entries) AS used')
          .getSingle();
      show = row.read<bool>('used');
    }
    await settings.set(settingKey, appVersion);
    if (!show || !context.mounted) return;
    RqToaster.of(context).show(
      'Updated to Reqly $appVersion',
      detail: 'See what changed in this version.',
      tone: RqToastTone.success,
      duration: const Duration(seconds: 12),
      actions: [RqToastAction("See what's new", () => showWhatsNew(context))],
    );
  }
}
