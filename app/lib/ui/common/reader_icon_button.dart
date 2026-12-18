import 'package:flutter/material.dart';

/// The Android bridge may expose a Tooltip as a hint rather than the name
/// of a control. Keep the visual tooltip while exposing one labelled button
/// with exactly the callback and enabled state of the physical action.
Widget readerIconButton({
  required Widget icon,
  required String tooltip,
  required VoidCallback? onPressed,
  Key? key,
  ButtonStyle? style,
  Color? color,
  BoxConstraints? constraints,
  double? iconSize,
  EdgeInsetsGeometry? padding,
  VisualDensity? visualDensity,
}) => Semantics(
  container: true,
  button: true,
  enabled: onPressed != null,
  label: tooltip,
  onTap: onPressed,
  excludeSemantics: true,
  child: IconButton(
    key: key,
    color: color,
    style: style,
    constraints: constraints,
    icon: icon,
    iconSize: iconSize,
    padding: padding,
    visualDensity: visualDensity,
    tooltip: tooltip,
    onPressed: onPressed,
  ),
);
