import 'package:flutter/widgets.dart';

/// One complete control for a row whose children are all visual.
class RemoteA11yAction extends StatelessWidget {
  const RemoteA11yAction({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.value,
    this.hint,
    this.selected,
    this.expanded,
    this.liveRegion = false,
  });

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final String? value;
  final String? hint;
  final bool? selected;
  final bool? expanded;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    excludeSemantics: true,
    label: label,
    value: value,
    hint: hint,
    button: true,
    enabled: onTap != null,
    selected: selected,
    inMutuallyExclusiveGroup: selected != null ? true : null,
    expanded: expanded,
    liveRegion: liveRegion,
    onTap: onTap,
    child: child,
  );
}

/// Keep text plus a decorative glyph from producing two announcements.
class RemoteA11yStatus extends StatelessWidget {
  const RemoteA11yStatus({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(container: true, excludeSemantics: true, label: label, liveRegion: true, child: child);
}
