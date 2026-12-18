// Screen-reader view of the same PTY. Incoming output never requests focus,
// opens a keyboard or announces every byte. Editing is local until submission.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../l10n/l10n.dart';
import '../common/reader_icon_button.dart';
import '../common/unfocused_editing_actions.dart';
import '../theme/app_icons.dart';

class TerminalReader extends StatefulWidget {
  const TerminalReader({
    super.key,
    required this.terminal,
    required this.snapshot,
    required this.onSubmit,
    required this.onClose,
  });
  final Terminal terminal;
  final String Function() snapshot;
  final bool Function(String)? onSubmit;
  final VoidCallback onClose;
  @override
  State<TerminalReader> createState() => _TerminalReaderState();
}

class _TerminalReaderState extends State<TerminalReader> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  static final _controlCharacters = RegExp(r'[\x00-\x1f\x7f]');
  // Reject a multi-line clipboard draft intact rather than silently turning
  // separate commands into one. Explicit Send is still the only PTY write.
  static final _commandFormat = TextInputFormatter.withFunction(
    (oldValue, newValue) => _controlCharacters.hasMatch(newValue.text) ? oldValue : newValue,
  );
  Timer? _update;
  @override
  void initState() {
    super.initState();
    widget.terminal.addListener(_onOutput);
  }

  @override
  void didUpdateWidget(TerminalReader old) {
    super.didUpdateWidget(old);
    if (!identical(old.terminal, widget.terminal)) {
      old.terminal.removeListener(_onOutput);
      widget.terminal.addListener(_onOutput);
      _input.clear();
    }
    if (old.onSubmit != null && widget.onSubmit == null) _input.clear();
  }

  void _onOutput() {
    // Batch frames, not bytes; leave the scroll position and node IDs alone.
    _update ??= Timer(const Duration(milliseconds: 180), () {
      _update = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    widget.terminal.removeListener(_onOutput);
    _update?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _input.text;
    if (text.isEmpty || _controlCharacters.hasMatch(text)) return;
    if (widget.onSubmit?.call(text) == true) _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.l10n;
    final buffer = widget.terminal.buffer;
    final lines = buffer.lines;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    container: true,
                    header: true,
                    child: Text(t.terminalReaderTitle, style: Theme.of(context).textTheme.titleSmall),
                  ),
                  readerIconButton(
                    tooltip: t.terminalReaderCopy,
                    icon: const Icon(AppIcons.copy),
                    onPressed: () async {
                      final value = widget.snapshot();
                      if (value.isNotEmpty) await Clipboard.setData(ClipboardData(text: value));
                    },
                  ),
                  readerIconButton(
                    tooltip: t.terminalReaderClose,
                    icon: const Icon(AppIcons.close),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
          ),
          if (widget.onSubmit != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: UnfocusedEditingActions(
                        controller: _input,
                        inputFormatters: [_commandFormat],
                        builder: (context, focus) => TextField(
                          controller: _input,
                          focusNode: focus,
                          autocorrect: false,
                          enableSuggestions: false,
                          inputFormatters: [_commandFormat],
                          textInputAction: TextInputAction.done,
                          // An IME action is not permission to execute pasted text.
                          onSubmitted: (_) {},
                          decoration: InputDecoration(labelText: t.terminalReaderCommand),
                        ),
                      ),
                    ),
                    readerIconButton(
                      tooltip: t.terminalReaderSend,
                      icon: const Icon(AppIcons.send),
                      onPressed: _submit,
                    ),
                  ],
                ),
              ),
            ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final line = lines[i];
                final key = ObjectKey(line);
                if (i > 0 && line.isWrapped) return SizedBox.shrink(key: key);
                final value = StringBuffer(line.getText());
                for (int j = i + 1; j < lines.length && lines[j].isWrapped; j++) {
                  value.write(lines[j].getText());
                }
                final text = value.toString();
                if (text.trim().isEmpty) return SizedBox.shrink(key: key);
                return Semantics(
                  key: key,
                  container: true,
                  excludeSemantics: true,
                  label: text,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(text, style: const TextStyle(fontFamily: 'monospace')),
                    ),
                  ),
                );
              },
              childCount: lines.length,
              addSemanticIndexes: false,
              findChildIndexCallback: (key) {
                if (key is! ObjectKey || key.value is! BufferLine) return null;
                final line = key.value! as BufferLine;
                if (!line.attached) return null;
                final i = line.index;
                return i >= 0 && i < lines.length && identical(lines[i], line) ? i : null;
              },
            ),
          ),
        ],
      ),
    );
  }
}
