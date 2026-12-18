// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gpt_markdown/custom_widgets/bidi_rich_text.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'markdown_blocks.dart';

/// The Android accessibility service can request a semantics tree before
/// the first node query flips MediaQuery.accessibleNavigation.
class ChatReadingScope extends InheritedWidget {
  const ChatReadingScope({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      MediaQuery.accessibleNavigationOf(context) ||
      (context.dependOnInheritedWidgetOfExactType<ChatReadingScope>()?.active ?? false);

  @override
  bool updateShouldNotify(ChatReadingScope oldWidget) => active != oldWidget.active;
}

/// Uses the same selectable Bidi paragraph and tap ranges as the normal
/// Markdown renderer. Only its semantics differ: full text on the paragraph,
/// one actionable node per complete link, no extra stops for text fragments.
class ReadingParagraph extends StatelessWidget {
  const ReadingParagraph({
    super.key,
    required this.span,
    this.direction = TextDirection.ltr,
    this.header = false,
    this.listMarker,
    this.onTap,
    this.onLongPress,
  });

  final InlineSpan span;
  final TextDirection direction;
  final bool header;
  // Non-null for a list's leading paragraph, including a bullet (empty).
  final String? listMarker;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    final bold = MediaQuery.boldTextOf(context);
    final text = TextSpan(
      style: bold ? defaults.style.merge(const TextStyle(fontWeight: FontWeight.bold)) : defaults.style,
      children: [span],
    );
    return _ReadingRichText(
      text: text,
      direction: direction,
      scaler: MediaQuery.textScalerOf(context),
      alignment: defaults.textAlign ?? TextAlign.start,
      widthBasis: defaults.textWidthBasis,
      heightBehavior: defaults.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context),
      registrar: SelectionContainer.maybeOf(context),
      selectionColor: DefaultSelectionStyle.of(context).selectionColor ?? DefaultSelectionStyle.defaultColor,
      data: (header: header, marker: listMarker, tap: onTap, longPress: onLongPress),
    );
  }
}

typedef _ReadingData = ({bool header, String? marker, VoidCallback? tap, VoidCallback? longPress});

class _ReadingRichText extends BidiRichText {
  _ReadingRichText({
    required super.text,
    required TextDirection direction,
    required TextScaler scaler,
    required TextAlign alignment,
    required TextWidthBasis widthBasis,
    required TextHeightBehavior? heightBehavior,
    required SelectionRegistrar? registrar,
    required super.selectionColor,
    required this.data,
  }) : super(
         bidiEnabled: needsBidiPlaceholderFix(text),
         inlineCodeRuns: collectInlineCodeRuns(text),
         inlineTapRuns: collectInlineTapRuns(text),
         textDirection: direction,
         textScaler: scaler,
         textAlign: alignment,
         textWidthBasis: widthBasis,
         textHeightBehavior: heightBehavior,
         selectionRegistrar: registrar,
       );

  final _ReadingData data;

  @override
  RenderParagraph createRenderObject(BuildContext context) => _RenderReadingParagraph(this, context);

  @override
  void updateRenderObject(BuildContext context, covariant _RenderReadingParagraph renderObject) {
    super.updateRenderObject(context, renderObject);
    renderObject.readingData = data;
  }
}

class _RenderReadingParagraph extends RenderBidiParagraph {
  _RenderReadingParagraph(_ReadingRichText widget, BuildContext context)
    : _data = widget.data,
      super(
        widget.text,
        bidiEnabled: widget.bidiEnabled,
        inlineCodeRuns: widget.inlineCodeRuns,
        inlineTapRuns: widget.inlineTapRuns,
        textDirection: widget.textDirection!,
        textScaler: widget.textScaler,
        textAlign: widget.textAlign,
        textWidthBasis: widget.textWidthBasis,
        textHeightBehavior: widget.textHeightBehavior,
        registrar: widget.selectionRegistrar,
        selectionColor: widget.selectionColor,
        locale: Localizations.maybeLocaleOf(context),
      );

  _ReadingData _data;
  set readingData(_ReadingData value) {
    if (_data == value) return;
    _data = value;
    markNeedsSemanticsUpdate();
  }

  // Reuse IDs as a later part of a paragraph updates or gets re-laid out.
  Map<(int, int), SemanticsNode> _links = {};
  Map<(int, int), Rect> _linkTargets = {};

  @override
  Rect get semanticBounds {
    final bounds = super.semanticBounds;
    if (_data.marker == null) return bounds;
    // A numbered list's marker is painted by ListItem, outside the text box.
    // Its reading rectangle must still include the painted number, without
    // consuming any of the nested items that follow.
    for (var box = parent; box != null; box = box.parent) {
      if (box case final RenderBox list when list is ListItemGeometry) {
        final marker = (list as ListItemGeometry).markerRect;
        if (marker != null) {
          return bounds.expandToInclude(MatrixUtils.transformRect(list.getTransformTo(this), marker));
        }
        break;
      }
    }
    return bounds;
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    final visible = text.toPlainText(includePlaceholders: false).trim();
    final marker = _data.marker;
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true
      ..textDirection = textDirection
      ..isHeader = _data.header
      ..label = marker == null || marker.isEmpty ? visible : '$marker $visible';
    if (_data.tap case final tap?) config.onTap = tap;
    if (_data.longPress case final longPress?) config.onLongPress = longPress;
  }

  @override
  void assembleSemanticsNode(SemanticsNode node, SemanticsConfiguration config, Iterable<SemanticsNode> children) {
    final textWithOffsets = text.toPlainText(includeSemanticsLabels: false);
    final next = <(int, int), SemanticsNode>{};
    final targets = <(int, int), Rect>{};
    final bounds = Offset.zero & size;
    final clip = node.parentPaintClipRect?.intersect(bounds) ?? bounds;
    for (final run in inlineTapRuns) {
      final tap = run.onTap;
      if (tap == null || run.end > textWithOffsets.length) continue;
      final label = textWithOffsets.substring(run.start, run.end).replaceAll('\uFFFC', '').trim();
      if (label.isEmpty) continue;
      final boxes = getBoxesForSelection(
        TextSelection(baseOffset: run.start, extentOffset: run.end),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isEmpty) continue;
      // Intersect individual lines *before* taking their union. A link
      // wrapped onto the next line must not swallow an unrelated word at
      // the edge of the viewport when only its last line is still visible.
      Rect? full;
      Rect? visible;
      for (final box in boxes) {
        final line = box.toRect().intersect(bounds);
        if (line.isEmpty) continue;
        full = full?.expandToInclude(line) ?? line;
        final painted = line.intersect(clip);
        if (!painted.isEmpty) visible = visible?.expandToInclude(painted) ?? painted;
      }
      if (full == null) continue;
      final key = (run.start, run.end);
      targets[key] = full;
      final link =
          _links[key] ??
          SemanticsNode(
            showOnScreen: () {
              final target = _linkTargets[key];
              if (target != null) showOnScreen(descendant: this, rect: target);
            },
          );
      link
        ..rect = visible ?? full
        ..updateWith(
          config: SemanticsConfiguration()
            ..label = label
            ..textDirection = boxes.first.direction
            ..isLink = true
            ..isHidden = visible == null
            ..onTap = tap,
        );
      next[key] = link;
    }
    _links = next;
    _linkTargets = targets;
    // Placeholder children (inline pictures and formulas) retain their own
    // semantics and geometry; only RenderParagraph's synthetic fragments
    // are replaced. Inverse paint order gives links priority over the parent
    // when exploring by touch.
    node.updateWith(config: config, childrenInInversePaintOrder: [...next.values, ...children]);
  }

  @override
  void clearSemantics() {
    super.clearSemantics();
    _links = {};
    _linkTargets = {};
  }
}
