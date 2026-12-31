import 'package:material_ui/material_ui.dart';
import 'package:reqly_ui/reqly_ui.dart';

/// Asks for one line of text. Returns the trimmed text, or null if cancelled.
Future<String?> promptText(
  BuildContext context,
  String title,
  String hint, {
  String initial = '',
  String action = 'OK',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.pop(context, v);
      }

      return RqDialog(
        title: title,
        width: 380,
        actions: [
          RqButton(label: 'Cancel', variant: RqButtonVariant.ghost, onPressed: () => Navigator.pop(context)),
          RqButton(label: action, variant: RqButtonVariant.primary, onPressed: submit),
        ],
        child: RqTextField(controller: controller, hint: hint, autofocus: true, onSubmitted: (_) => submit()),
      );
    },
  ).whenComplete(controller.dispose);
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
