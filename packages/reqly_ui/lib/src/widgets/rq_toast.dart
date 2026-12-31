import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

enum RqToastTone { neutral, success, warning, danger }

@immutable
class RqToastAction {
  const RqToastAction(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;
}

/// Shows short messages at the bottom of the window. Put one [RqToaster]
/// above the app's content and call `RqToaster.of(context).show(...)`.
class RqToaster extends StatefulWidget {
  const RqToaster({super.key, required this.child});

  final Widget child;

  static RqToasterState of(BuildContext context) {
    final state = context.findAncestorStateOfType<RqToasterState>();
    assert(state != null, 'No RqToaster above this context.');
    return state!;
  }

  @override
  State<RqToaster> createState() => RqToasterState();
}

class _Toast {
  _Toast(this.id, this.message, this.tone, this.actions, this.detail);

  final int id;
  final String message;
  final String? detail;
  final RqToastTone tone;
  final List<RqToastAction> actions;
}

class RqToasterState extends State<RqToaster> {
  final List<_Toast> _toasts = [];
  final Map<int, Timer> _timers = {};
  int _seq = 0;

  /// Shows a toast. Returns its id, for [dismiss].
  int show(
    String message, {
    String? detail,
    RqToastTone tone = RqToastTone.neutral,
    List<RqToastAction> actions = const [],
    Duration duration = const Duration(seconds: 5),
  }) {
    final id = ++_seq;
    setState(() {
      _toasts.add(_Toast(id, message, tone, actions, detail));
      if (_toasts.length > 3) {
        final removed = _toasts.removeAt(0);
        _timers.remove(removed.id)?.cancel();
      }
    });
    _timers[id] = Timer(duration, () => dismiss(id));
    return id;
  }

  void dismiss(int id) {
    _timers.remove(id)?.cancel();
    if (!mounted) return;
    setState(() => _toasts.removeWhere((t) => t.id == id));
  }

  @override
  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  // The toaster usually sits above the Navigator (in MaterialApp.builder),
  // where there is no Overlay for tooltips. It brings its own.
  late final OverlayEntry _entry = OverlayEntry(builder: _buildLayer);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _entry.markNeedsBuild();
  }

  @override
  void didUpdateWidget(RqToaster oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);

  Widget _buildLayer(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 0,
          right: 0,
          bottom: RqSize.statusBar + RqSpace.l,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final toast in _toasts)
                Padding(
                  padding: const EdgeInsets.only(top: RqSpace.s),
                  child: Semantics(
                    liveRegion: true,
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 560),
                        padding: const EdgeInsets.fromLTRB(RqSpace.l, RqSpace.s, RqSpace.xs, RqSpace.s),
                        decoration: BoxDecoration(
                          color: c.raised,
                          borderRadius: RqRadius.lAll,
                          border: Border.all(color: c.lineStrong),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              switch (toast.tone) {
                                RqToastTone.success => Icons.check_circle_outline,
                                RqToastTone.warning => Icons.warning_amber_rounded,
                                RqToastTone.danger => Icons.error_outline,
                                RqToastTone.neutral => Icons.info_outline,
                              },
                              size: 16,
                              color: switch (toast.tone) {
                                RqToastTone.success => c.success,
                                RqToastTone.warning => c.warning,
                                RqToastTone.danger => c.danger,
                                RqToastTone.neutral => c.muted,
                              },
                            ),
                            const SizedBox(width: RqSpace.m),
                            Flexible(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(toast.message, style: t.bodyStrong),
                                  if (toast.detail != null)
                                    Text(toast.detail!, style: t.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                            const SizedBox(width: RqSpace.m),
                            for (final a in toast.actions)
                              TextButton(
                                onPressed: () {
                                  dismiss(toast.id);
                                  a.onPressed();
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: c.accent,
                                  textStyle: t.bodyStrong,
                                  padding: const EdgeInsets.symmetric(horizontal: RqSpace.m),
                                  minimumSize: const Size(0, 28),
                                ),
                                child: Text(a.label),
                              ),
                            IconButton(
                              onPressed: () => dismiss(toast.id),
                              tooltip: 'Dismiss',
                              icon: Icon(Icons.close, size: 14, color: c.muted),
                              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                              padding: EdgeInsets.zero,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
