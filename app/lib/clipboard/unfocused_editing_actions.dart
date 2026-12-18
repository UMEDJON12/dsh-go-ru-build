// Accessibility focus is not keyboard focus. Keep paste and direct editing
// available on the real text-field node without opening an input connection.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class UnfocusedEditingActions extends StatefulWidget {
  const UnfocusedEditingActions({
    super.key,
    required this.controller,
    this.focusNode,
    this.label,
    this.readOnly = false,
    this.singleLine = false,
    this.inputFormatters = const [],
    this.onChanged,
    required this.builder,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;

  /// For an otherwise unnamed, plain input only. Never use this to combine
  /// an editor with an independently interactive suffix/prefix.
  final String? label;
  final bool readOnly;
  final bool singleLine;

  /// Mirror any explicit formatters and listener given to the TextField.
  /// Native IME edits never go through this widget's callbacks.
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final Widget Function(BuildContext, FocusNode) builder;

  /// Let screen readers reach the field without an unsolicited keyboard.
  /// Keep the existing autofocus behavior for ordinary touch/keyboard use.
  static bool autofocus(BuildContext context, bool requested) =>
      requested &&
      (kIsWeb || defaultTargetPlatform != TargetPlatform.android || !MediaQuery.accessibleNavigationOf(context));

  @override
  State<UnfocusedEditingActions> createState() => _UnfocusedEditingActionsState();
}

class _UnfocusedEditingActionsState extends State<UnfocusedEditingActions> {
  late final _internal = FocusNode(debugLabel: 'Accessible text field');
  FocusNode get _focus => widget.focusNode ?? _internal;
  Object? _pasteRequest;
  bool get _canEdit => !widget.readOnly && !_focus.hasFocus && ModalRoute.isCurrentOf(context) != false;

  @override
  void didUpdateWidget(UnfocusedEditingActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode ||
        oldWidget.controller != widget.controller ||
        oldWidget.readOnly != widget.readOnly) {
      _pasteRequest = null;
    }
  }

  @override
  void dispose() {
    _internal.dispose();
    super.dispose();
  }

  void _apply(TextEditingValue next) {
    final controller = widget.controller;
    final old = controller.value;
    if (next.text != old.text || !old.composing.isCollapsed) {
      if (widget.singleLine) {
        next = FilteringTextInputFormatter.singleLineFormatter.formatEditUpdate(old, next);
      }
      for (final format in widget.inputFormatters) {
        next = format.formatEditUpdate(old, next);
      }
    }
    if (next == old) return;
    controller.value = next;
    if (next.text != old.text) widget.onChanged?.call(next.text);
  }

  void _setText(String text) {
    if (!_canEdit) return;
    _pasteRequest = null;
    _apply(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }

  Future<void> _paste() async {
    if (!_canEdit || _pasteRequest != null) return;
    final request = _pasteRequest = Object();
    final controller = widget.controller;
    final prev = controller.value;
    try {
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted ||
          request != _pasteRequest ||
          !_canEdit ||
          !identical(controller, widget.controller) ||
          controller.value != prev ||
          text == null ||
          text.isEmpty) {
        return;
      }
      final sel = prev.selection;
      final range = sel.isValid && sel.end <= prev.text.length
          ? sel
          : TextSelection.collapsed(offset: prev.text.length);
      final next = prev.text.replaceRange(range.start, range.end, text);
      _apply(
        TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: range.start + text.length),
        ),
      );
    } on PlatformException {
      // Clipboard denied or unavailable: leave the draft untouched.
    } finally {
      if (_pasteRequest == request) _pasteRequest = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final focus = _focus;
    return ListenableBuilder(
      listenable: focus,
      child: widget.builder(context, focus),
      builder: (context, child) {
        // TextField supplies the standard actions once the keyboard owns input.
        // Let this annotation merge into the native field, never add a second
        // proxy field or flatten its own selection, tap and value semantics.
        final extra = !kIsWeb && defaultTargetPlatform == TargetPlatform.android && _canEdit;
        final editor = Semantics(
          label: widget.label,
          onPaste: extra ? () => unawaited(_paste()) : null,
          onSetText: extra ? _setText : null,
          child: child,
        );
        return widget.label == null ? editor : MergeSemantics(child: editor);
      },
    );
  }
}
