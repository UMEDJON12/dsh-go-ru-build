import 'package:flutter/widgets.dart';

/// A row that mirrors a visual switch is one toggle, not two tap targets.
class SwitchRowSemantics extends StatelessWidget {
  const SwitchRowSemantics({
    super.key,
    required this.title,
    required this.value,
    required this.onToggle,
    required this.child,
    this.hint,
  });

  final String title;
  final bool value;
  final VoidCallback? onToggle;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    excludeSemantics: true,
    label: title,
    hint: hint,
    enabled: onToggle != null,
    toggled: value,
    onTap: onToggle,
    child: child,
  );
}
