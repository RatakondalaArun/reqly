import 'package:material_ui/material_ui.dart';

import '../theme/rq_theme.dart';
import '../tokens/rq_colors.dart';
import '../tokens/rq_tokens.dart';

/// HTTP method in its colour, mono, fixed width so lists align.
class RqMethodBadge extends StatelessWidget {
  const RqMethodBadge(this.method, {super.key, this.width = 44, this.fontSize = 11});

  final String method;
  final double? width;
  final double fontSize;

  static String short(String m) => switch (m.toUpperCase()) {
    'DELETE' => 'DEL',
    'OPTIONS' => 'OPT',
    'PATCH' => 'PATCH',
    final other => other,
  };

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return SizedBox(
      width: width,
      child: Text(
        short(method),
        style: t.code.copyWith(fontSize: fontSize, fontWeight: FontWeight.w600, color: c.method(method)),
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    );
  }
}

/// Status code pill, for example `200 OK`.
class RqStatusBadge extends StatelessWidget {
  const RqStatusBadge({super.key, required this.code, this.reason});

  final int code;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final color = c.status(code);
    final text = reason == null || reason!.isEmpty ? '$code' : '$code $reason';
    return Semantics(
      label: 'Status $text',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: RqSpace.xxs),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: RqRadius.sAll),
        child: Text(
          text,
          style: t.code.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: color),
        ),
      ),
    );
  }
}

/// Keyboard key hint, for example `⌘K`.
class RqKbd extends StatelessWidget {
  const RqKbd(this.keys, {super.key});

  final String keys;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.xs + 1, vertical: 1),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: RqRadius.sAll,
        border: Border.all(color: c.lineStrong),
      ),
      child: Text(keys, style: t.codeSmall.copyWith(fontSize: 11)),
    );
  }
}

/// Small neutral label, optionally tinted.
class RqTag extends StatelessWidget {
  const RqTag(this.label, {super.key, this.color, this.icon});

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = RqColors.of(context);
    final t = RqText.of(context);
    final fg = color ?? c.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: RqSpace.s, vertical: 1),
      decoration: BoxDecoration(color: fg.withValues(alpha: 0.12), borderRadius: RqRadius.sAll),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: RqSpace.xs)],
          Text(label, style: t.caption.copyWith(color: fg, fontSize: 11.5)),
        ],
      ),
    );
  }
}

/// Upper-case section label.
class RqSectionLabel extends StatelessWidget {
  const RqSectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = RqText.of(context);
    return Row(
      children: [
        Expanded(child: Text(text.toUpperCase(), style: t.label)),
        if (trailing != null) trailing!,
      ],
    );
  }
}
