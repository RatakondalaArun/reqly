import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_badges.dart';

/// Formats a combination stored as `ctrl+alt+space` for display, with macOS
/// symbols when [mac] is true.
List<String> rqHotkeyLabels(String combo, {required bool mac}) => [
  for (final part in combo.split('+'))
    if (part.isNotEmpty)
      switch (part) {
        'meta' => mac ? '⌘' : 'Win',
        'ctrl' => mac ? '⌃' : 'Ctrl',
        'alt' => mac ? '⌥' : 'Alt',
        'shift' => mac ? '⇧' : 'Shift',
        _ => part.length == 1 ? part.toUpperCase() : '${part[0].toUpperCase()}${part.substring(1)}',
      },
];

/// Click, then press a combination with at least one modifier. Esc cancels.
class RqHotkeyRecorder extends StatefulWidget {
  const RqHotkeyRecorder({super.key, required this.value, required this.onChanged, required this.mac});

  /// Stored form, such as `ctrl+alt+space`.
  final String value;
  final ValueChanged<String> onChanged;
  final bool mac;

  /// `ctrl+alt+space` from a key event, or null without a modifier or
  /// when only a modifier is pressed.
  static String? comboFrom(KeyEvent e, Set<LogicalKeyboardKey> pressed) {
    final key = e.logicalKey;
    final modifiers = {
      LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight, LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight, LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight,
      LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight, //
    };
    if (modifiers.contains(key)) return null;
    bool any(LogicalKeyboardKey a, LogicalKeyboardKey b) => pressed.contains(a) || pressed.contains(b);
    final parts = [
      if (any(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaRight)) 'meta',
      if (any(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlRight)) 'ctrl',
      if (any(LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight)) 'alt',
      if (any(LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.shiftRight)) 'shift',
    ];
    if (parts.isEmpty) return null;
    final label = key == LogicalKeyboardKey.space ? 'space' : key.keyLabel.toLowerCase().replaceAll(' ', '');
    if (label.isEmpty) return null;
    return [...parts, label].join('+');
  }

  @override
  State<RqHotkeyRecorder> createState() => _RqHotkeyRecorderState();
}

class _RqHotkeyRecorderState extends State<RqHotkeyRecorder> {
  final _focus = FocusNode(debugLabel: 'hotkey recorder');
  bool _recording = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!_recording || e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      setState(() => _recording = false);
      return KeyEventResult.handled;
    }
    final combo = RqHotkeyRecorder.comboFrom(e, HardwareKeyboard.instance.logicalKeysPressed);
    if (combo != null) {
      setState(() => _recording = false);
      widget.onChanged(combo);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      onFocusChange: (f) {
        if (!f && _recording) setState(() => _recording = false);
      },
      child: Semantics(
        button: true,
        label: _recording ? 'Press a key combination' : 'Shortcut ${widget.value}. Click to change',
        child: InkWell(
          borderRadius: RqRadius.mAll,
          onTap: () {
            setState(() => _recording = true);
            _focus.requestFocus();
          },
          child: Container(
            height: RqSize.control,
            padding: const EdgeInsets.symmetric(horizontal: RqSpace.s),
            decoration: BoxDecoration(
              borderRadius: RqRadius.mAll,
              border: Border.all(color: _recording ? c.accent : c.line),
              color: _recording ? c.accentSoft : c.raised,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: _recording
                  ? [Text('Press keys…', style: t.caption.copyWith(color: c.accent))]
                  : [
                      for (final l in rqHotkeyLabels(widget.value, mac: widget.mac)) ...[
                        RqKbd(l),
                        const SizedBox(width: 3),
                      ],
                    ],
            ),
          ),
        ),
      ),
    );
  }
}
