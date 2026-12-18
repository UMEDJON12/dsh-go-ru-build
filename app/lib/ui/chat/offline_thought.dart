// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../state/thought_segments.dart';
import '../../state/thought_translation.dart';

class ThoughtScope extends InheritedWidget {
  const ThoughtScope({super.key, required this.service, required super.child});
  final ThoughtTranslator? service;

  @override
  bool updateShouldNotify(ThoughtScope oldWidget) => service != oldWidget.service;
}

/// The row and its semantic action remain mounted; only displayed text
/// changes. The original stays in ChatItem, selection/copy data and history.
class OfflineThought extends StatefulWidget {
  const OfflineThought({
    super.key,
    required this.text,
    required this.streaming,
    required this.builder,
    this.allowOriginal = false,
    this.inlineAttribution = false,
  });
  final String text;
  final bool streaming;
  final bool allowOriginal;
  final bool inlineAttribution;
  final Widget Function(String text, bool offlineEnabled, bool translated) builder;

  @override
  State<OfflineThought> createState() => _OfflineThoughtState();
}

class _OfflineThoughtState extends State<OfflineThought> {
  ThoughtTranslator? _service;
  String _committed = '';
  String _translated = '';
  String _requested = '';
  bool _original = false;
  int _generation = 0;
  int? _revision;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = context.dependOnInheritedWidgetOfExactType<ThoughtScope>()?.service;
    if (_service == next) return;
    _service?.removeListener(_changed);
    _service = next?..addListener(_changed);
    _reset();
    _update();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (_revision != _service?.revision || _service?.ready != true) _reset();
      _update();
    });
  }

  void _reset() {
    ++_generation;
    _revision = _service?.revision;
    _requested = _translated = _committed = '';
    _original = false;
  }

  @override
  void didUpdateWidget(OfflineThought oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text == oldWidget.text && widget.streaming == oldWidget.streaming) return;
    if (!widget.text.startsWith(oldWidget.text) || !oldWidget.streaming) _reset();
    _update();
  }

  // Flush a complete sentence before the next newline without translating
  // the last token, a path, or part of a protected span. Re-run the parser
  // over the whole prefix to retain fence context.
  int _finishedPrefix(String input) {
    final line = input.lastIndexOf('\n') + 1;
    final tail = input.substring(line);
    if (RegExp(r'[`~\\/{}<>\[\]$@_=|]').hasMatch(tail)) return line;
    final ends = RegExp(r'[.!?](?=\s)|[。！？]').allMatches(tail);
    return ends.isEmpty ? line : line + ends.last.end;
  }

  // Retain a committed prefix while another line is in flight. Append-only edits
  // do not cancel that work; truncations and replacements always do.
  void _update() {
    final service = _service;
    if (service == null || !service.ready || _requested.isNotEmpty) return;
    final input = widget.text;
    final end = widget.streaming ? _finishedPrefix(input) : input.length;
    if (end <= _committed.length) return;
    final source = input.substring(0, end);
    final cached = service.cached(source);
    if (cached != null) {
      _committed = source;
      _translated = cached;
      return;
    }
    final generation = _generation;
    _requested = source;
    bool obsolete() => !mounted || generation != _generation;
    unawaited(
      service.translate(source, cancelled: obsolete).then((value) {
        if (obsolete()) return;
        _requested = '';
        if (!service.ready || !widget.text.startsWith(source)) return;
        setState(() {
          _committed = source;
          _translated = value;
        });
        _update();
      }),
    );
  }

  @override
  void dispose() {
    ++_generation;
    _service?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.text;
    final hasTranslation = _service?.ready == true && _translated != localizeThoughtNotice(_committed);
    final translated = hasTranslation && !_original;
    final visible = translated ? _translated + raw.substring(_committed.length) : localizeThoughtNotice(raw);
    final text = _original ? raw : visible;
    final canRevealOriginal = hasTranslation || localizeThoughtNotice(raw) != raw;
    final l = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.builder(text, _service?.enabled == true, translated),
        if ((canRevealOriginal && widget.allowOriginal) || (translated && !widget.inlineAttribution))
          Wrap(
            alignment: WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              if (canRevealOriginal && widget.allowOriginal)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () => setState(() => _original = !_original),
                  child: Text(_original ? l.chatViewTranslation : l.chatViewOriginal),
                ),
              if (translated && !widget.inlineAttribution) const ThoughtAttribution(),
            ],
          ),
      ],
    );
  }
}

/// Original transparent graphic, not a control or an extra accessibility
/// stop. The settings page identifies the engine and explains limitations.
class ThoughtAttribution extends StatelessWidget {
  const ThoughtAttribution({super.key});
  @override
  Widget build(BuildContext context) => const ExcludeSemantics(child: IgnorePointer(child: _CreditImage()));
}

class _CreditImage extends StatelessWidget {
  const _CreditImage();
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/translate/google-translate.png',
    width: 132,
    height: 12,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
