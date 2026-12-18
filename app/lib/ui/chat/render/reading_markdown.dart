// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'reading_paragraph.dart';

/// Draws the same parsed Markdown and visual components as GptMarkdown, with
/// block boundaries that survive a stream append. The dependency's animated
/// tree deliberately hides its children on every append, even with reveal
/// disabled. The ordinary renderer still owns the non-reading path.
class ReadingMarkdown extends StatelessWidget {
  const ReadingMarkdown({super.key, required this.source, required this.config, this.onLongPress});

  /// Already repaired by the chat Markdown preparation pipeline.
  final String source;
  final GptMarkdownConfig config;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // Streaming transports can cut a surrogate pair after its first unit.
    final text = source.trim().replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final wellFormed = text.replaceAllMapped(
      RegExp(r'[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]'),
      (match) => match.end == text.length && match.group(0)!.codeUnitAt(0) < 0xDC00 ? '' : '\uFFFD',
    );
    final patterns = config.inlinePatterns;
    final input = patterns == null || patterns.isEmpty
        ? wellFormed
        : maskInlinePatterns(wellFormed, patterns, blockRegistry: config.blockRegistry);
    final document = Plusparse.parse(input, html: config.markdownHtml, blockRegistry: config.blockRegistry);
    return Directionality(
      textDirection: config.textDirection,
      child: _column(context, document.children, config.copyWith(blocksRenderDirectly: true)),
    );
  }

  Widget _column(BuildContext context, List<MdNode> nodes, GptMarkdownConfig config) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: blockGap(context, config),
    children: [for (var i = 0; i < nodes.length; i++) _block(context, nodes[i], config, key: ValueKey(i))],
  );

  List<InlineSpan> _inline(BuildContext context, List<MdNode> nodes, GptMarkdownConfig config) =>
      PlusparseRenderer.renderDocument(
        context,
        MdDocument(children: [MdParagraph(children: nodes)]),
        config,
        inlineOnly: true,
      );

  Widget _text(BuildContext context, List<MdNode> nodes, GptMarkdownConfig config, {Key? key, String? marker}) =>
      ReadingParagraph(
        key: key,
        span: TextSpan(children: _inline(context, nodes, config), style: config.style),
        direction: config.textDirection,
        listMarker: marker,
        onLongPress: onLongPress,
      );

  Widget _block(BuildContext context, MdNode node, GptMarkdownConfig config, {Key? key}) {
    final result = switch (node) {
      MdParagraph(:final children) => _text(context, children, config),
      MdHeading(:final level, :final children) => _heading(context, level, children, config),
      MdOrderedList(:final items, :final start) => _list(context, items, config, start: start),
      MdUnorderedList(:final items) => _list(context, items, config),
      MdBlockQuote(:final children, :final alert) => _singleBlock(context, config, [
        if (alert == null)
          blockQuoteSpan(context, config, buildContent: (nested) => _column(context, children, nested))
        else
          alertSpan(
            context,
            config,
            type: alert.type,
            buildContent: (nested) => _column(context, alert.children, nested),
            buildQuoteContent: (nested) => _column(context, children, nested),
          ),
      ]),
      _ => _singleBlock(
        context,
        config,
        PlusparseRenderer.renderDocument(context, MdDocument(children: [node]), config),
      ),
    };
    return KeyedSubtree(
      key: key,
      child: node is MdHorizontalRule ? ExcludeSemantics(child: result) : result,
    );
  }

  Widget _heading(BuildContext context, int level, List<MdNode> content, GptMarkdownConfig config) {
    // Resolve the heading style using the same builder and config as
    // gpt_markdown; replace the rich node before the theme draws its frame.
    late List<InlineSpan> spans;
    return headingWidget(
      context,
      config.copyWith(
        headingBuilder: (context, level, _, style) {
          final paragraph = ReadingParagraph(
            span: TextSpan(children: spans),
            direction: config.textDirection,
            header: true,
            onLongPress: onLongPress,
          );
          return config.headingBuilder?.call(context, level, paragraph, style) ?? paragraph;
        },
      ),
      level: level,
      buildChildren: (headingConfig) => spans = _inline(context, content, headingConfig),
    );
  }

  Widget _list(BuildContext context, List<MdListItem> items, GptMarkdownConfig config, {int? start}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < items.length; i++)
        _listItem(context, items[i], config, start == null ? null : '${items[i].number ?? start + i}'),
    ],
  );

  Widget _listItem(BuildContext context, MdListItem item, GptMarkdownConfig config, String? number) {
    final leading = item.children.takeWhile(_isInline).toList(growable: false);
    final nested = item.children.skip(leading.length).toList(growable: false);
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (leading.isNotEmpty) _text(context, leading, config, marker: number == null ? '' : '$number.'),
        for (final node in nested) _block(context, node, config),
      ],
    );
    // Only its leading paragraph owns the ordinal and speaks it. The item
    // keeps its normal hanging indent but never becomes a focus stop itself.
    return number == null ? unorderedListItem(context, config, body) : orderedListItem(context, config, number, body);
  }

  static bool _isInline(MdNode node) => switch (node) {
    MdText() ||
    MdFootnoteReference() ||
    MdBold() ||
    MdItalic() ||
    MdStrike() ||
    MdUnderline() ||
    MdInlineCode() ||
    MdInlineLatex() ||
    MdLink() ||
    MdImage() ||
    MdSourceTag() ||
    MdLineBreak() ||
    MdSuperscript() ||
    MdSubscript() ||
    MdHighlight() => true,
    MdCustomBlock(:final HtmlElementData data) => !data.block,
    _ => false,
  };

  Widget _singleBlock(BuildContext context, GptMarkdownConfig config, List<InlineSpan> spans) {
    InlineSpan? wrapped = spans.length == 1 ? spans.single : null;
    while (wrapped is TextSpan && wrapped.text == null && wrapped.children?.length == 1) {
      wrapped = wrapped.children!.single;
    }
    // Move real blocks out of RenderParagraph placeholders so the semantics
    // tree sees a code block's language, buttons and contents as siblings.
    if (wrapped is BlockWidgetSpan) return wrapped.bare ?? wrapped.child;
    return config.getRich(TextSpan(children: spans, style: config.style), isRoot: true);
  }
}
