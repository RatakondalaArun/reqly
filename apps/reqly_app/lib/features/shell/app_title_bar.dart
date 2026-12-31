import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../../platform/native_titlebar.dart';

/// The top bar. On macOS it is the window's title bar: it sits right of the
/// traffic lights, drags the window, and double-click zooms. Elsewhere it is
/// a plain bar under the system title bar.
class AppTitleBar extends ConsumerWidget {
  const AppTitleBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = RqColors.of(context);
    final native = ref.watch(nativeTitlebarProvider);
    final bar = AnimatedContainer(
      duration: RqMotion.fast,
      height: RqSize.titleBar,
      padding: EdgeInsets.only(left: RqSpace.l + (native?.leadingInset ?? 0), right: RqSpace.l),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(children: children),
    );
    // Buttons and fields win their own taps; drags and double-clicks on the
    // rest of the bar go to the window.
    return native == null ? bar : DragToMoveArea(child: bar);
  }
}
