import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

import '../../app_version.dart';
import '../../data/settings/app_prefs.dart';
import '../../state/layout_controller.dart';
import '../../state/providers.dart';
import '../../state/tabs_controller.dart';
import '../chaining/extraction.dart';
import '../codegen/codegen_dialog.dart';
import '../environments/environment_actions.dart';
import '../import_export/import_dialog.dart';
import '../palette/palette.dart';
import '../request/request_actions.dart';
import '../request/request_editor.dart';
import '../response/response_view.dart';
import '../settings/about.dart';
import '../sidebar/sidebar.dart';
import '../sidebar/sidebar_search.dart';
import '../workspace/workspace_actions.dart';
import 'app_title_bar.dart';
import 'focus_regions.dart';
import 'shortcut_map.dart';

class _NewTabIntent extends Intent {
  const _NewTabIntent();
}

class _PaletteIntent extends Intent {
  const _PaletteIntent();
}

class _SaveIntent extends Intent {
  const _SaveIntent();
}

class _SendIntent extends Intent {
  const _SendIntent();
}

class _CloseTabIntent extends Intent {
  const _CloseTabIntent();
}

class _FocusUrlIntent extends Intent {
  const _FocusUrlIntent();
}

class _SettingsIntent extends Intent {
  const _SettingsIntent();
}

class _CancelIntent extends Intent {
  const _CancelIntent();
}

class _EnvMenuIntent extends Intent {
  const _EnvMenuIntent();
}

class _ManageEnvsIntent extends Intent {
  const _ManageEnvsIntent();
}

class _ShortcutsIntent extends Intent {
  const _ShortcutsIntent();
}

class _FavouriteIntent extends Intent {
  const _FavouriteIntent();
}

class _CodegenIntent extends Intent {
  const _CodegenIntent();
}

class _ImportIntent extends Intent {
  const _ImportIntent();
}

class _SidebarIntent extends Intent {
  const _SidebarIntent();
}

class _SearchSidebarIntent extends Intent {
  const _SearchSidebarIntent();
}

class _LayoutIntent extends Intent {
  const _LayoutIntent();
}

class _RegionIntent extends Intent {
  const _RegionIntent(this.delta);

  final int delta;
}

class _NextTabIntent extends Intent {
  const _NextTabIntent(this.delta);

  final int delta;
}

/// Both ⌘ (macOS) and Ctrl (Windows, Linux) work everywhere.
Map<ShortcutActivator, Intent> _shortcuts() {
  final map = <ShortcutActivator, Intent>{};
  void both(LogicalKeyboardKey key, Intent intent, {bool shift = false, bool alt = false}) {
    map[SingleActivator(key, meta: true, shift: shift, alt: alt)] = intent;
    map[SingleActivator(key, control: true, shift: shift, alt: alt)] = intent;
  }

  both(LogicalKeyboardKey.keyN, const _NewTabIntent());
  both(LogicalKeyboardKey.keyT, const _NewTabIntent());
  both(LogicalKeyboardKey.keyK, const _PaletteIntent());
  both(LogicalKeyboardKey.keyP, const _PaletteIntent(), shift: true);
  both(LogicalKeyboardKey.keyS, const _SaveIntent());
  both(LogicalKeyboardKey.enter, const _SendIntent());
  both(LogicalKeyboardKey.keyW, const _CloseTabIntent());
  both(LogicalKeyboardKey.keyL, const _FocusUrlIntent());
  both(LogicalKeyboardKey.comma, const _SettingsIntent());
  both(LogicalKeyboardKey.keyE, const _EnvMenuIntent());
  both(LogicalKeyboardKey.keyE, const _ManageEnvsIntent(), shift: true);
  both(LogicalKeyboardKey.keyO, const _ImportIntent());
  both(LogicalKeyboardKey.slash, const _ShortcutsIntent());
  both(LogicalKeyboardKey.keyC, const _CodegenIntent(), alt: true);
  both(LogicalKeyboardKey.keyF, const _FavouriteIntent(), shift: true);
  both(LogicalKeyboardKey.keyB, const _SidebarIntent());
  both(LogicalKeyboardKey.keyF, const _SearchSidebarIntent());
  both(LogicalKeyboardKey.keyL, const _LayoutIntent(), shift: true);
  both(LogicalKeyboardKey.bracketRight, const _NextTabIntent(1), shift: true);
  both(LogicalKeyboardKey.bracketLeft, const _NextTabIntent(-1), shift: true);
  map[const SingleActivator(LogicalKeyboardKey.tab, control: true)] = const _NextTabIntent(1);
  map[const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true)] = const _NextTabIntent(-1);
  map[const SingleActivator(LogicalKeyboardKey.escape)] = const _CancelIntent();
  map[const SingleActivator(LogicalKeyboardKey.f6)] = const _RegionIntent(1);
  map[const SingleActivator(LogicalKeyboardKey.f6, shift: true)] = const _RegionIntent(-1);
  return map;
}

/// Narrowest request area that still shows request and response side by side.
const double _minSideBySide = 720;

/// The main window: title bar, sidebar, tabs, request and response.
class WorkspacePage extends ConsumerWidget {
  const WorkspacePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) UpdateNote.check(context, ref);
    });
    ref.listen(extractionEventProvider, (_, e) {
      if (e != null) showExtractionToast(context, ref, e.outcome);
    });
    final state = ref.watch(tabsProvider);
    final active = state.active;
    final tabs = ref.read(tabsProvider.notifier);
    final response = ref.watch(windowLayoutProvider.select((l) => l.response));

    void newTab() {
      tabs.newTab();
      WidgetsBinding.instance.addPostFrameCallback((_) => urlFocusNode.requestFocus());
    }

    return Shortcuts(
      shortcuts: _shortcuts(),
      child: Actions(
        actions: {
          _NewTabIntent: CallbackAction<_NewTabIntent>(onInvoke: (_) => newTab()),
          _PaletteIntent: CallbackAction<_PaletteIntent>(onInvoke: (_) => openPalette(context, ref)),
          _SaveIntent: CallbackAction<_SaveIntent>(
            onInvoke: (_) => active == null ? null : RequestActions.save(context, ref, active.id),
          ),
          _SendIntent: CallbackAction<_SendIntent>(onInvoke: (_) => active == null ? null : tabs.send(active.id)),
          _CloseTabIntent: CallbackAction<_CloseTabIntent>(
            onInvoke: (_) => active == null ? null : tabs.close(active.id),
          ),
          _FocusUrlIntent: CallbackAction<_FocusUrlIntent>(onInvoke: (_) => urlFocusNode.requestFocus()),
          _SettingsIntent: CallbackAction<_SettingsIntent>(onInvoke: (_) => context.go('/settings')),
          _EnvMenuIntent: CallbackAction<_EnvMenuIntent>(onInvoke: (_) => EnvironmentActions.showMenu(context, ref)),
          _ManageEnvsIntent: CallbackAction<_ManageEnvsIntent>(onInvoke: (_) => EnvironmentActions.manage(context)),
          _ImportIntent: CallbackAction<_ImportIntent>(onInvoke: (_) => showImportDialog(context)),
          _ShortcutsIntent: CallbackAction<_ShortcutsIntent>(onInvoke: (_) => showShortcutSheet(context)),
          _RegionIntent: CallbackAction<_RegionIntent>(onInvoke: (i) => moveFocusRegion(i.delta)),
          _SidebarIntent: CallbackAction<_SidebarIntent>(
            onInvoke: (_) => ref.read(windowLayoutProvider.notifier).toggleSidebar(),
          ),
          _SearchSidebarIntent: CallbackAction<_SearchSidebarIntent>(onInvoke: (_) => focusSidebarSearch(ref)),
          _LayoutIntent: CallbackAction<_LayoutIntent>(
            onInvoke: (_) => ref.read(windowLayoutProvider.notifier).toggleResponse(),
          ),
          _CodegenIntent: CallbackAction<_CodegenIntent>(
            onInvoke: (_) => active == null ? null : showCodegenDialog(context, active.spec),
          ),
          _FavouriteIntent: CallbackAction<_FavouriteIntent>(
            onInvoke: (_) =>
                active?.savedRequestId == null ? null : WorkspaceActions.toggleFavorite(ref, active!.savedRequestId!),
          ),
          _CancelIntent: CallbackAction<_CancelIntent>(
            onInvoke: (_) => active != null && active.isRunning ? tabs.cancel(active.id) : null,
          ),
          _NextTabIntent: CallbackAction<_NextTabIntent>(
            onInvoke: (i) {
              if (state.tabs.isEmpty || active == null) return null;
              final index = state.tabs.indexWhere((t) => t.id == active.id);
              tabs.select(state.tabs[(index + i.delta) % state.tabs.length].id);
              return null;
            },
          ),
        },
        child: FocusScope(
          autofocus: true,
          child: Scaffold(
            body: Column(
              children: [
                const FocusRegion(ShellRegion.titleBar, child: _TitleBar()),
                const KeychainBanner(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SidebarSlot(),
                      Expanded(
                        child: Column(
                          children: [
                            FocusRegion(
                              ShellRegion.tabs,
                              child: RqTabStrip(
                                tabs: [
                                  for (final t in state.tabs)
                                    RqTabItem(
                                      id: t.id,
                                      title: t.spec.displayName,
                                      method: t.spec.method.label,
                                      dirty: t.dirty,
                                      italic: t.isQuick,
                                    ),
                                ],
                                activeId: active?.id,
                                onSelect: tabs.select,
                                onClose: tabs.close,
                                onNew: newTab,
                                newTooltip: keys('New request (⌘N)'),
                              ),
                            ),
                            Expanded(
                              child: active == null
                                  ? const SizedBox.shrink()
                                  : LayoutBuilder(
                                      builder: (context, box) {
                                        // Side by side when chosen and both panes fit; stacked otherwise.
                                        final wide =
                                            response == ResponsePosition.right && box.maxWidth >= _minSideBySide;
                                        return RqSplitPane(
                                          key: ValueKey(wide),
                                          axis: wide ? Axis.horizontal : Axis.vertical,
                                          minFirst: wide ? 360 : 200,
                                          minSecond: wide ? 320 : 160,
                                          first: FocusRegion(
                                            ShellRegion.request,
                                            child: RequestEditor(key: ValueKey('req-${active.id}'), tabId: active.id),
                                          ),
                                          second: FocusRegion(
                                            ShellRegion.response,
                                            child: ResponseView(key: ValueKey('res-${active.id}'), tabId: active.id),
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _StatusBar(color: c),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The sidebar at its stored width, with a draggable edge; nothing when hidden.
class _SidebarSlot extends ConsumerWidget {
  const _SidebarSlot();

  /// The request area keeps at least this much when the sidebar grows.
  static const _minMain = 560.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(windowLayoutProvider);
    if (layout.sidebarHidden) return const SizedBox.shrink();
    final controller = ref.read(windowLayoutProvider.notifier);
    final window = MediaQuery.sizeOf(context).width;
    final max = (window - _minMain).clamp(WindowLayout.minSidebar, WindowLayout.maxSidebar);
    return RqResizablePanel(
      width: layout.sidebarWidth,
      minWidth: WindowLayout.minSidebar,
      maxWidth: max,
      collapseBelow: WindowLayout.collapseBelow,
      onResized: controller.setSidebarWidth,
      onCollapse: () => controller.setSidebarHidden(true),
      child: const FocusRegion(ShellRegion.sidebar, child: Sidebar()),
    );
  }
}

class _TitleBar extends ConsumerWidget {
  const _TitleBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = RqText.of(context);
    final mode = ref.watch(themeModeProvider);
    final layout = ref.watch(windowLayoutProvider);
    return AppTitleBar(
      children: [
        const RqLogo(size: 18),
        const SizedBox(width: RqSpace.s),
        Text('Reqly', style: t.bodyStrong),
        const SizedBox(width: RqSpace.m),
        RqIconButton(
          icon: Icons.view_sidebar_outlined,
          mirror: true,
          selected: !layout.sidebarHidden,
          tooltip: keys(layout.sidebarHidden ? 'Show sidebar (⌘B)' : 'Hide sidebar (⌘B)'),
          onPressed: ref.read(windowLayoutProvider.notifier).toggleSidebar,
        ),
        const SizedBox(width: RqSpace.xl),
        Expanded(
          child: Align(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _PaletteLauncher(onTap: () => openPalette(context, ref)),
            ),
          ),
        ),
        const SizedBox(width: RqSpace.xl),
        const EnvironmentSwitcher(),
        const SizedBox(width: RqSpace.m),
        RqSegmented<ResponsePosition>(
          semanticLabel: 'Response position',
          iconOnly: true,
          segments: [
            RqSegment(
              ResponsePosition.right,
              'Right',
              icon: Icons.vertical_split_outlined,
              tooltip: keys('Response on the right (⇧⌘L)'),
            ),
            RqSegment(
              ResponsePosition.bottom,
              'Bottom',
              icon: Icons.horizontal_split_outlined,
              tooltip: keys('Response at the bottom (⇧⌘L)'),
            ),
          ],
          value: layout.response,
          onChanged: ref.read(windowLayoutProvider.notifier).setResponse,
        ),
        const SizedBox(width: RqSpace.s),
        RqSegmented<ThemeMode>(
          semanticLabel: 'Theme',
          iconOnly: true,
          segments: const [
            RqSegment(ThemeMode.light, 'Light', icon: Icons.light_mode_outlined, tooltip: 'Light theme'),
            RqSegment(ThemeMode.dark, 'Dark', icon: Icons.dark_mode_outlined, tooltip: 'Dark theme'),
            RqSegment(
              ThemeMode.system,
              'Auto',
              icon: Icons.brightness_auto_outlined,
              tooltip: 'Auto: follow the system',
            ),
          ],
          value: mode,
          onChanged: ref.read(themeModeProvider.notifier).set,
        ),
        const SizedBox(width: RqSpace.s),
        RqIconButton(
          icon: Icons.settings_outlined,
          tooltip: keys('Settings (⌘,)'),
          onPressed: () => context.go('/settings'),
        ),
      ],
    );
  }
}

class _PaletteLauncher extends StatelessWidget {
  const _PaletteLauncher({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Semantics(
      button: true,
      label: 'Open command palette',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: RqSize.controlCompact,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: RqRadius.mAll,
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Icon(Icons.search, size: 14, color: c.faint),
                const SizedBox(width: RqSpace.s),
                Expanded(
                  child: Text(
                    'Search or paste cURL',
                    style: t.caption.copyWith(color: c.faint),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                RqKbd(keys('⌘K')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBar extends ConsumerWidget {
  const _StatusBar({required this.color});

  final RqColors color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = RqText.of(context);
    final c = color;
    final count = ref.watch(tabsProvider.select((s) => s.tabs.length));
    final prefs = ref.watch(prefsProvider);
    final proxy = switch (prefs.proxyMode) {
      ProxyMode.none => null,
      ProxyMode.system => 'system',
      ProxyMode.manual => prefs.proxyHost.isEmpty ? null : '${prefs.proxyHost}:${prefs.proxyPort}',
    };
    final style = t.caption.copyWith(fontSize: 11, color: c.faint);
    return Container(
      height: RqSize.statusBar,
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.l),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Icon(Icons.circle, size: 7, color: c.success),
          const SizedBox(width: RqSpace.s),
          Text('Local · no account', style: style),
          const SizedBox(width: RqSpace.l),
          Text('$count tab${count == 1 ? '' : 's'}', style: style),
          if (!prefs.verifyTls) ...[
            const SizedBox(width: RqSpace.l),
            Icon(Icons.warning_amber_rounded, size: 12, color: c.danger),
            const SizedBox(width: RqSpace.xs),
            Text(
              'TLS verification off',
              style: style.copyWith(color: c.danger, fontWeight: FontWeight.w600),
            ),
          ],
          if (proxy != null) ...[
            const SizedBox(width: RqSpace.l),
            Flexible(
              child: Text('Proxy: $proxy', style: style, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
          const SizedBox(width: RqSpace.l),
          // Hints sit at the right and give way first when the window is
          // narrow or text is large.
          Expanded(
            child: Text(
              keys('⌘N new  ·  ⌘K commands  ·  ⌘B sidebar  ·  ⌘E environment  ·  ⌘↵ send  ·  ⌘S save'),
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
            ),
          ),
          const SizedBox(width: RqSpace.m),
          RqLinkButton(
            label: 'v$appVersion',
            tooltip: "What's new in this version",
            style: t.codeSmall.copyWith(fontSize: 11, color: c.muted),
            onPressed: () => showWhatsNew(context),
          ),
        ],
      ),
    );
  }
}
