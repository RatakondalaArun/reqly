import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// The app draws into the macOS title bar: the native bar is hidden, the
/// traffic lights stay, and Flutter content fills the whole window.
class NativeTitlebar {
  const NativeTitlebar({this.fullscreen = false});

  /// In full screen the traffic lights are hidden, so no inset is needed.
  final bool fullscreen;

  /// Room left of the content for the close, minimise and zoom buttons.
  double get leadingInset => fullscreen ? 0 : 72;
}

/// Null when the system draws the title bar (Windows, Linux and tests).
final nativeTitlebarProvider = NotifierProvider<NativeTitlebarController, NativeTitlebar?>(
  () => NativeTitlebarController(null),
);

class NativeTitlebarController extends Notifier<NativeTitlebar?> {
  NativeTitlebarController(this._initial);

  final NativeTitlebar? _initial;

  @override
  NativeTitlebar? build() => _initial;

  void setFullscreen(bool value) {
    if (state != null && state!.fullscreen != value) state = NativeTitlebar(fullscreen: value);
  }
}

/// Hides the macOS title bar, keeping the traffic lights. Returns null on
/// other platforms or when there is no window yet. Call before `runApp`.
NativeTitlebar? setUpNativeTitlebar() {
  if (!Platform.isMacOS) return null;
  final window = WindowManager.instance.getCurrent();
  if (window == null) return null;
  window.titleBarStyle = TitleBarStyle.hidden;
  // The hidden style also hides the buttons; turn them back on afterwards.
  window.isWindowControlButtonsVisible = true;
  return NativeTitlebar(fullscreen: window.isFullScreen);
}

/// Keeps [nativeTitlebarProvider] in step with full-screen changes.
void watchFullscreen(ProviderContainer container) {
  WindowManager.instance.getCurrent()?.addListener((event) {
    switch (event) {
      case WindowEnteredFullScreenEvent():
        container.read(nativeTitlebarProvider.notifier).setFullscreen(true);
      case WindowExitedFullScreenEvent():
        container.read(nativeTitlebarProvider.notifier).setFullscreen(false);
      default:
        break;
    }
  });
}
