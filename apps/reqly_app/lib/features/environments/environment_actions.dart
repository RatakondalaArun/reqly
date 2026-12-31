import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../state/providers.dart';
import '../shell/shortcut_map.dart';
import '../workspace/prompt.dart';

/// The title bar switcher's key, so ⌘E can open its menu under it.
final environmentSwitcherKey = GlobalKey(debugLabel: 'env-switcher');

abstract final class EnvironmentActions {
  static void _toast(BuildContext context, String message) {
    if (context.mounted) RqToaster.of(context).show(message, duration: const Duration(seconds: 3));
  }

  static Future<void> setActive(BuildContext context, WidgetRef ref, String? id) async {
    await ref.read(activeEnvironmentIdProvider.notifier).set(id);
    final name = ref.read(environmentsProvider).value?.where((e) => e.environment.id == id).firstOrNull;
    if (context.mounted) _toast(context, name == null ? 'No environment' : 'Environment: ${name.environment.name}');
  }

  /// Asks for a name and creates an environment. Returns its id.
  static Future<String?> create(BuildContext context, WidgetRef ref, {bool activate = false}) async {
    final name = await promptText(context, 'New environment', 'Name, such as Staging', action: 'Create');
    if (name == null) return null;
    final id = await ref.read(environmentRepositoryProvider).createEnvironment(ref.read(projectIdProvider), name);
    if (activate) await ref.read(activeEnvironmentIdProvider.notifier).set(id);
    return id;
  }

  static void manage(BuildContext context, {String? select}) =>
      context.go(select == null ? '/environments' : '/environments?select=$select');

  /// The switcher menu, under the title bar button (or at [position]).
  static Future<void> showMenu(BuildContext context, WidgetRef ref, {Offset? position}) async {
    var at = position;
    if (at == null) {
      final box = environmentSwitcherKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      at = box.localToGlobal(Offset(0, box.size.height + 4));
    }
    final envs = await ref.read(environmentsProvider.future);
    if (!context.mounted) return;
    final active = ref.read(activeEnvironmentProvider)?.environment.id;
    final project = ref.read(projectsProvider).value?.where((p) => p.project.id == ref.read(projectIdProvider));
    final c = RqColors.of(context);
    await showRqMenu(context, at, [
      RqMenuLabel('Environment · ${project?.firstOrNull?.project.name ?? ''}'),
      for (final e in envs)
        RqMenuItem(
          e.environment.name,
          () => setActive(context, ref, e.environment.id),
          leading: RqColorDot(color: rqSwatchColor(context, e.environment.color)),
          shortcut: e.environment.id == active ? null : '${e.variables}',
          checked: e.environment.id == active,
        ),
      RqMenuItem(
        'No environment',
        () => setActive(context, ref, null),
        leading: RqColorDot(color: c.lineStrong, outlined: true),
        checked: active == null,
      ),
      const RqMenuDivider(),
      RqMenuItem('New environment…', () async {
        await create(context, ref, activate: true);
      }, icon: Icons.add),
      RqMenuItem('Manage environments…', () => manage(context), icon: Icons.tune, shortcut: keys('⇧⌘E')),
    ]);
  }
}

/// "● Development ▾" in the title bar.
class EnvironmentSwitcher extends ConsumerWidget {
  const EnvironmentSwitcher({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    ref.watch(environmentsProvider); // keeps the list ready for the menu and palette
    final env = ref.watch(activeEnvironmentProvider);
    final name = env?.environment.name ?? 'No environment';
    return Semantics(
      button: true,
      label: 'Environment: $name',
      child: Tooltip(
        message: keys('Switch environment (⌘E)'),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: environmentSwitcherKey,
            onTap: () => EnvironmentActions.showMenu(context, ref),
            child: Container(
              height: RqSize.controlCompact,
              constraints: const BoxConstraints(maxWidth: 200),
              padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
              decoration: BoxDecoration(
                color: c.raised,
                borderRadius: RqRadius.mAll,
                border: Border.all(color: c.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RqColorDot(
                    color: env == null ? c.lineStrong : rqSwatchColor(context, env.environment.color),
                    outlined: env == null,
                  ),
                  const SizedBox(width: RqSpace.s),
                  Flexible(
                    child: Text(
                      name,
                      style: t.caption.copyWith(color: env == null ? c.muted : c.text, fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: RqSpace.xs),
                  Icon(Icons.expand_more, size: 14, color: c.faint),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Under the title bar when the keychain cannot be used.
class KeychainBanner extends ConsumerWidget {
  const KeychainBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(secretStatusProvider).available) {
      final lost = ref.watch(lostSecretsProvider);
      if (lost == 0) return const SizedBox.shrink();
      return RqBanner(
        icon: Icons.key_off_outlined,
        message:
            '$lost secret value${lost == 1 ? ' is' : 's are'} missing from the system keychain. '
            'This happens when the keychain is reset, or on Windows after moving to a new user profile '
            'or computer. Enter ${lost == 1 ? 'it' : 'them'} again in Environments.',
        action: RqButton(
          label: 'Dismiss',
          size: RqButtonSize.compact,
          variant: RqButtonVariant.ghost,
          onPressed: ref.read(lostSecretsProvider.notifier).dismiss,
        ),
      );
    }
    return RqBanner(
      icon: Icons.key_off_outlined,
      message: 'The system keychain is not available, so secret values cannot be read or saved.',
      action: RqButton(
        label: 'Retry',
        size: RqButtonSize.compact,
        variant: RqButtonVariant.ghost,
        onPressed: ref.read(secretStatusProvider.notifier).retry,
      ),
    );
  }
}
