import 'package:material_ui/material_ui.dart';

/// A switch that always has a name for screen readers. The visible text next
/// to it is usually the same words.
class RqSwitch extends StatelessWidget {
  const RqSwitch({super.key, required this.label, required this.value, required this.onChanged});

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Switch(value: value, onChanged: onChanged),
  );
}
