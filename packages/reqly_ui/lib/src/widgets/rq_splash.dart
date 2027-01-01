import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';
import 'rq_button.dart';
import 'rq_logo.dart';

/// A button on the launch screen.
@immutable
class RqSplashAction {
  const RqSplashAction(this.label, this.onPressed, {this.primary = false});

  final String label;
  final VoidCallback onPressed;
  final bool primary;
}

/// Why the app could not start: a title, what to try, and the raw error.
@immutable
class RqSplashError {
  const RqSplashError({required this.title, required this.message, this.detail});

  final String title;
  final String message;
  final String? detail;
}

/// The launch screen, shown while the app loads. Empty (only the background)
/// until [showLogo]; then the logo and a loading bar, a [status] line with a
/// [detail] and [actions] when loading is slow, or an [error] instead of the
/// bar when it failed. The bar stands still when [RqMotion.reduced] is set.
class RqSplash extends StatelessWidget {
  const RqSplash({super.key, this.showLogo = true, this.status, this.detail, this.actions = const [], this.error});

  final bool showLogo;
  final String? status;
  final String? detail;
  final List<RqSplashAction> actions;
  final RqSplashError? error;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final error = this.error;
    final visible = showLogo || error != null;
    return ColoredBox(
      color: c.bg,
      child: !visible
          ? const SizedBox.expand()
          : Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(RqSpace.xxl),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ExcludeSemantics(child: RqLogo(size: 56)),
                      if (error == null) ...[
                        const SizedBox(height: RqSpace.xl),
                        const _LoadingBar(),
                        if (status != null) ...[
                          const SizedBox(height: RqSpace.l),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              status!,
                              style: t.body.copyWith(color: c.text),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                        if (detail != null) ...[
                          const SizedBox(height: RqSpace.xs),
                          Text(detail!, style: t.caption, textAlign: TextAlign.center),
                        ],
                      ] else ...[
                        const SizedBox(height: RqSpace.xl),
                        Semantics(
                          header: true,
                          liveRegion: true,
                          child: Text(error.title, style: t.title.copyWith(fontSize: 15), textAlign: TextAlign.center),
                        ),
                        const SizedBox(height: RqSpace.s),
                        Text(error.message, style: t.caption, textAlign: TextAlign.center),
                        if (error.detail != null) ...[
                          const SizedBox(height: RqSpace.s),
                          SelectableText(
                            error.detail!,
                            style: t.codeSmall.copyWith(color: c.muted),
                            textAlign: TextAlign.center,
                            maxLines: 4,
                          ),
                        ],
                      ],
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: RqSpace.xl),
                        Wrap(
                          spacing: RqSpace.s,
                          runSpacing: RqSpace.s,
                          alignment: WrapAlignment.center,
                          children: [
                            for (final a in actions)
                              RqButton(
                                label: a.label,
                                size: RqButtonSize.compact,
                                variant: a.primary ? RqButtonVariant.primary : RqButtonVariant.secondary,
                                onPressed: a.onPressed,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// A thin bar with a block sliding across it; a still, half-filled bar when
/// motion is reduced.
class _LoadingBar extends StatefulWidget {
  const _LoadingBar();

  @override
  State<_LoadingBar> createState() => _LoadingBarState();
}

class _LoadingBarState extends State<_LoadingBar> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    if (!RqMotion.reduced) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    return Semantics(
      label: 'Loading Reqly',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          width: 120,
          height: 3,
          child: ColoredBox(
            color: c.line,
            child: RqMotion.reduced
                ? FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: 0.5,
                    child: ColoredBox(color: c.accent),
                  )
                : AnimatedBuilder(
                    animation: _c,
                    builder: (context, _) => FractionalTranslation(
                      translation: Offset(-0.4 + Curves.easeInOut.transform(_c.value) * 1.4, 0),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: 0.4,
                        child: ColoredBox(color: c.accent),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
