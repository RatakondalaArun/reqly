import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

/// Asks for one line of text. Returns the trimmed text, or null if cancelled.
Future<String?> promptText(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
  String action = 'OK',
}) => showDialog<String>(
  context: context,
  builder: (_) => _PromptDialog(title: title, hint: hint, initial: initial, action: action),
);

/// Owns its controller, so it is disposed only after the closing animation.
class _PromptDialog extends StatefulWidget {
  const _PromptDialog({required this.title, required this.hint, required this.initial, required this.action});

  final String title;
  final String hint;
  final String initial;
  final String action;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => RqDialog(
    title: widget.title,
    width: 380,
    actions: [
      RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.pop(context)),
      RqButton(label: widget.action, variant: RqButtonVariant.primary, onPressed: _submit),
    ],
    child: RqTextField(controller: _controller, hint: widget.hint, autofocus: true, onSubmitted: (_) => _submit()),
  );
}

/// Asks to confirm a destructive action. Returns true when confirmed.
Future<bool> confirmDanger(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => RqDialog(
      title: title,
      width: 400,
      actions: [
        RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.pop(context, false)),
        RqButton(label: action, variant: RqButtonVariant.danger, onPressed: () => Navigator.pop(context, true)),
      ],
      child: Text(message, style: RqText.of(context).body),
    ),
  );
  return ok ?? false;
}
