import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

/// `⌘` on macOS, `Ctrl+` elsewhere; `⇧`, `⌥` and `↵` likewise. Every
/// shortcut shown to a person goes through this.
String keys(String mac) {
  if (defaultTargetPlatform == TargetPlatform.macOS) return mac;
  return mac
      .replaceAll('⇧', 'Shift+')
      .replaceAll('⌥', 'Alt+')
      .replaceAll('⌘', 'Ctrl+')
      .replaceAll('⌃', 'Ctrl+')
      .replaceAll('↵', 'Enter');
}

/// Every keyboard shortcut, for the sheet (⌘/), Settings and search.
List<RqShortcutGroup> shortcutGroups() => [
  RqShortcutGroup('General', [
    RqShortcut('Search and commands', keys('⌘K')),
    RqShortcut('Import', keys('⌘O')),
    RqShortcut('Settings', keys('⌘,')),
    RqShortcut('Keyboard shortcuts', keys('⌘/')),
    RqShortcut('Switch environment', keys('⌘E')),
    RqShortcut('Manage environments', keys('⇧⌘E')),
    RqShortcut('Show or hide the sidebar', keys('⌘B')),
    RqShortcut('Search the sidebar', keys('⌘F')),
    RqShortcut('Response on the right or at the bottom', keys('⇧⌘L')),
    const RqShortcut('Next / previous area of the window', 'F6 / Shift+F6'),
  ]),
  RqShortcutGroup('Request', [
    RqShortcut('Send', keys('⌘↵')),
    RqShortcut('Save', keys('⌘S')),
    RqShortcut('Focus URL', keys('⌘L')),
    RqShortcut('Add to favourites', keys('⇧⌘F')),
    RqShortcut('Generate code', keys('⌥⌘C')),
    const RqShortcut('Cancel a running request', 'Esc'),
  ]),
  RqShortcutGroup('Tabs', [
    RqShortcut('New quick tab', keys('⌘N')),
    RqShortcut('Close tab', keys('⌘W')),
    RqShortcut('Next tab', keys('⌃Tab')),
    RqShortcut('Previous tab', keys('⌃⇧Tab')),
  ]),
  RqShortcutGroup('Sidebar', [
    const RqShortcut('Rename', 'F2'),
    RqShortcut('Duplicate', keys('⌘D')),
    const RqShortcut('Delete', '⌫'),
    RqShortcut('Move up / down', keys('⌥↑ ⌥↓')),
  ]),
];

Future<void> showShortcutSheet(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) => RqDialog(
    title: 'Keyboard shortcuts',
    width: 620,
    actions: [RqButton(label: 'Close', variant: RqButtonVariant.primary, onPressed: () => Navigator.of(context).pop())],
    child: RqShortcutSheet(groups: shortcutGroups()),
  ),
);
