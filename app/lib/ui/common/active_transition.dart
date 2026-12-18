import 'package:flutter/widgets.dart';

/// An outgoing layer still paints until its animation finishes. It must not
/// keep handling activation, keyboard input or exploration in the meantime.
/// Keep the wrapper (and its key) on both sides to preserve the child's state.
class ActiveTransition extends StatelessWidget {
  const ActiveTransition({super.key, required this.active, required this.child, this.revealed = true});

  final bool active;
  final bool revealed;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !active,
    child: ExcludeFocus(
      excluding: !active,
      child: ExcludeSemantics(excluding: !active || !revealed, child: child),
    ),
  );

  static Widget stack(
    Widget? current,
    List<Widget> previous, {
    AlignmentGeometry alignment = Alignment.center,
    Clip clipBehavior = Clip.hardEdge,
  }) => Stack(
    alignment: alignment,
    clipBehavior: clipBehavior,
    children: [
      for (final page in previous) ActiveTransition(key: page.key, active: false, child: page),
      if (current != null) ActiveTransition(key: current.key, active: true, child: current),
    ],
  );
}
