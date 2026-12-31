import 'package:material_ui/material_ui.dart';

import '../request/request_editor.dart';

/// The main window's keyboard regions, in order. Tab stays inside a region;
/// F6 and Shift+F6 move between them.
enum ShellRegion { titleBar, sidebar, tabs, request, response }

final Map<ShellRegion, FocusNode> shellRegionNodes = {
  for (final r in ShellRegion.values) r: FocusNode(debugLabel: 'region ${r.name}', skipTraversal: true),
};

/// Wraps one region: its own traversal group, and a node F6 can find.
class FocusRegion extends StatelessWidget {
  const FocusRegion(this.region, {super.key, required this.child});

  final ShellRegion region;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: Focus(focusNode: shellRegionNodes[region], canRequestFocus: false, skipTraversal: true, child: child),
  );
}

/// Moves focus to the next ([delta] 1) or previous (-1) region that has
/// something to focus. The request region starts at the URL field.
void moveFocusRegion(int delta) {
  const regions = ShellRegion.values;
  final current = regions.indexWhere((r) => shellRegionNodes[r]!.hasFocus);
  for (var k = 1; k <= regions.length; k++) {
    final region = regions[((current < 0 ? (delta > 0 ? -1 : 0) : current) + delta * k) % regions.length];
    final FocusNode? target = region == ShellRegion.request && urlFocusNode.context != null
        ? urlFocusNode
        : shellRegionNodes[region]!.traversalDescendants.where((n) => n.canRequestFocus).firstOrNull;
    if (target != null) {
      target.requestFocus();
      return;
    }
  }
}
