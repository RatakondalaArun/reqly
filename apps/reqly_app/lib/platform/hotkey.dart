import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Registers the system-wide shortcut. Replaced with a fake in tests.
abstract class HotkeyService {
  /// Registers [combo] (`ctrl+alt+space`), replacing any earlier one; null
  /// unregisters. Throws when the system refuses the combination.
  Future<void> apply(String? combo, void Function() onPressed);
}

class SystemHotkeyService implements HotkeyService {
  HotKey? _current;

  @override
  Future<void> apply(String? combo, void Function() onPressed) async {
    if (_current case final old?) {
      _current = null;
      await hotKeyManager.unregister(old);
    }
    if (combo == null) return;
    final hotKey = parseHotkey(combo);
    if (hotKey == null) throw const FormatException('That combination cannot be used.');
    await hotKeyManager.register(hotKey, keyDownHandler: (_) => onPressed());
    _current = hotKey;
  }
}

/// `ctrl+alt+space` → a system-scope [HotKey], or null when malformed.
HotKey? parseHotkey(String combo) {
  final parts = combo.split('+').where((p) => p.isNotEmpty).toList();
  if (parts.length < 2) return null;
  final modifiers = <HotKeyModifier>[];
  for (final m in parts.take(parts.length - 1)) {
    final mod = switch (m) {
      'meta' => HotKeyModifier.meta,
      'ctrl' => HotKeyModifier.control,
      'alt' => HotKeyModifier.alt,
      'shift' => HotKeyModifier.shift,
      _ => null,
    };
    if (mod == null) return null;
    modifiers.add(mod);
  }
  final label = parts.last;
  final LogicalKeyboardKey? key = label == 'space'
      ? LogicalKeyboardKey.space
      : LogicalKeyboardKey.knownLogicalKeys
            .where((k) => k.keyLabel.toLowerCase().replaceAll(' ', '') == label)
            .firstOrNull;
  if (key == null) return null;
  return HotKey(key: key, modifiers: modifiers, scope: HotKeyScope.system);
}

final hotkeyServiceProvider = Provider<HotkeyService>((ref) => SystemHotkeyService());

/// Null when fine; otherwise why the shortcut is off, shown in Settings.
class HotkeyStatusController extends Notifier<String?> {
  @override
  String? build() => null;

  // ignore: use_setters_to_change_properties
  void set(String? error) => state = error;
}

final hotkeyStatusProvider = NotifierProvider<HotkeyStatusController, String?>(HotkeyStatusController.new);

/// Brings the window to the front (desktop only).
Future<void> bringToFront() async {
  if (!(Platform.isMacOS || Platform.isWindows || Platform.isLinux)) return;
  try {
    final window = WindowManager.instance.getCurrent();
    window?.show();
    window?.focus();
  } on Object {
    // Not available in tests or when the window manager is not set up.
  }
}
