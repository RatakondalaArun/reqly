import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reqly_ui/reqly_ui.dart';

import 'providers.dart';

/// Where the response sits next to the request.
enum ResponsePosition { right, bottom }

/// The window layout: sidebar width and visibility, response position.
/// Stored as one JSON value in `app_settings` under [settingKey].
@immutable
class WindowLayout {
  const WindowLayout({
    this.sidebarWidth = RqSize.sidebar,
    this.sidebarHidden = false,
    this.response = ResponsePosition.right,
  });

  factory WindowLayout.parse(String? text) {
    if (text == null) return const WindowLayout();
    try {
      final j = (jsonDecode(text) as Map).cast<String, Object?>();
      return WindowLayout(
        sidebarWidth: ((j['sidebarWidth'] as num?)?.toDouble() ?? RqSize.sidebar).clamp(minSidebar, maxSidebar),
        sidebarHidden: j['sidebarHidden'] as bool? ?? false,
        response: ResponsePosition.values.asNameMap()[j['response']] ?? ResponsePosition.right,
      );
    } on Object {
      return const WindowLayout();
    }
  }

  static const settingKey = 'window_layout';
  static const minSidebar = 200.0;
  static const maxSidebar = 480.0;

  /// A drag narrower than this hides the sidebar.
  static const collapseBelow = 140.0;

  final double sidebarWidth;
  final bool sidebarHidden;
  final ResponsePosition response;

  WindowLayout copyWith({double? sidebarWidth, bool? sidebarHidden, ResponsePosition? response}) => WindowLayout(
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    sidebarHidden: sidebarHidden ?? this.sidebarHidden,
    response: response ?? this.response,
  );

  String encode() => jsonEncode({
    'sidebarWidth': sidebarWidth.roundToDouble(),
    'sidebarHidden': sidebarHidden,
    'response': response.name,
  });

  @override
  bool operator ==(Object other) => other is WindowLayout && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

class WindowLayoutController extends Notifier<WindowLayout> {
  WindowLayoutController([this._initial = const WindowLayout()]);

  final WindowLayout _initial;

  @override
  WindowLayout build() => _initial;

  Future<void> _set(WindowLayout next) async {
    if (next == state) return;
    state = next;
    await ref.read(settingsRepositoryProvider).set(WindowLayout.settingKey, next.encode());
  }

  Future<void> setSidebarWidth(double width) => _set(
    state.copyWith(sidebarWidth: width.clamp(WindowLayout.minSidebar, WindowLayout.maxSidebar), sidebarHidden: false),
  );

  Future<void> setSidebarHidden(bool hidden) => _set(state.copyWith(sidebarHidden: hidden));

  Future<void> toggleSidebar() => setSidebarHidden(!state.sidebarHidden);

  Future<void> setResponse(ResponsePosition position) => _set(state.copyWith(response: position));

  Future<void> toggleResponse() =>
      setResponse(state.response == ResponsePosition.right ? ResponsePosition.bottom : ResponsePosition.right);
}

/// Overridden in `main` with the stored value so the first frame is right.
final windowLayoutProvider = NotifierProvider<WindowLayoutController, WindowLayout>(WindowLayoutController.new);
