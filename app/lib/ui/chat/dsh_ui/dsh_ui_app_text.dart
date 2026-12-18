// A local, passive reading view for a mini-app or a complete HTML fence.
// This is deliberately NOT another browser: no script, requests, local
// storage, forms, link activation or private WebView state cross this boundary.
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../../../l10n/l10n.dart';
import '../../common/app_sheet.dart';
import '../../common/sheet_title_bar.dart';
import 'dsh_ui_app_document.dart';

String get dshAppTextTitle => AppLocale.inline('阅读页面文字', 'Read page text', 'Читать текст страницы');

/// Source-level blocks. Never substitute interactive controls: those remain
/// available in the live Android WebView or in the source view.
typedef DshTextBlock = ({String text, bool heading});

List<DshTextBlock> dshAppTextBlocks(String source) {
  if (source.isEmpty || dshAppTooLarge(source)) return const [];
  const skip = {'head', 'script', 'template', 'style', 'noscript', 'iframe', 'object', 'embed', 'input', 'textarea'};
  const blocks = {
    'p',
    'li',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'article',
    'header',
    'footer',
    'section',
    'div',
    'main',
    'nav',
    'ol',
    'ul',
    'pre',
    'blockquote',
    'table',
    'tr',
    'dl',
    'dt',
    'dd',
    'details',
    'summary',
    'figcaption',
    'button',
    'label',
    'caption',
    'address',
    'legend',
    'hr',
    'br',
  };
  final hide = RegExp(r'(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)\b', caseSensitive: false);
  final whitespace = RegExp(r'[\s\u00a0]+');
  final document = html.parse(source, generateSpans: false);
  final result = <DshTextBlock>[];
  final buffer = StringBuffer();
  var headline = false;
  // Keep one Android focus stop per paragraph, without filling the screen
  // with one enormous focus rectangle for long minified pages.
  void flush() {
    final line = buffer.toString().replaceAll(whitespace, ' ').trim();
    buffer.clear();
    if (line.isEmpty) return;
    var chunk = StringBuffer();
    for (final word in line.split(' ')) {
      if (chunk.isNotEmpty && chunk.length + word.length > 480) {
        result.add((text: chunk.toString(), heading: headline));
        chunk.clear();
      }
      if (chunk.isNotEmpty) chunk.write(' ');
      if (word.length <= 480) {
        chunk.write(word);
      } else {
        for (final grapheme in word.characters) {
          if (chunk.length >= 480) {
            result.add((text: chunk.toString(), heading: headline));
            chunk.clear();
          }
          chunk.write(grapheme);
        }
      }
    }
    if (chunk.isNotEmpty) result.add((text: chunk.toString(), heading: headline));
  }

  // Iterative walk: a deeply nested untrusted document must not overflow
  // Dart's call stack. Hidden content and form values are never copied.
  final body = document.body;
  if (body == null) return const [];
  final stack = <(dom.Node, bool)>[(body, false)];
  while (stack.isNotEmpty) {
    final (node, closing) = stack.removeLast();
    if (node is dom.Text) {
      buffer.write(node.data);
      continue;
    }
    if (node is! dom.Element) continue;
    final tag = node.localName ?? '';
    if (skip.contains(tag) ||
        node.attributes.containsKey('hidden') ||
        node.attributes['aria-hidden']?.toLowerCase() == 'true' ||
        hide.hasMatch(node.attributes['style'] ?? '')) {
      continue;
    }
    final isHeading =
        (tag.length == 2 && tag.startsWith('h') && '123456'.contains(tag[1])) || node.attributes['role'] == 'heading';
    final block = blocks.contains(tag) || isHeading;
    if (block) flush();
    if (closing) {
      if (isHeading) headline = false;
      continue;
    }
    if (isHeading) headline = true;
    if (tag == 'img' || tag == 'canvas' || tag == 'svg') {
      final label = node.attributes['alt'] ?? node.attributes['aria-label'] ?? node.attributes['title'];
      if (label != null && label.trim().isNotEmpty) {
        buffer.write(' $label ');
        continue;
      }
    }
    if ((tag == 'td' || tag == 'th') && buffer.isNotEmpty) buffer.write(' · ');
    if (block) stack.add((node, true));
    for (final child in node.nodes.reversed) {
      stack.add((child, false));
    }
  }
  flush();
  return result;
}

Future<void> showDshAppText(BuildContext context, String source) {
  final blocks = source.length > 8192 ? compute(dshAppTextBlocks, source) : Future.sync(() => dshAppTextBlocks(source));
  return showAppSheet<void>(
    context,
    heightFactor: .85,
    builder: (context) {
      final theme = Theme.of(context).textTheme;
      return SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitleBar(dshAppTextTitle, maxLines: 2),
            Expanded(
              child: FutureBuilder<List<DshTextBlock>>(
                future: blocks,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return Center(child: CircularProgressIndicator(semanticsLabel: context.l10n.viewAppStarting));
                  }
                  final rows = snapshot.data ?? const <DshTextBlock>[];
                  final note = rows.isEmpty
                      ? AppLocale.inline(
                          '没有可读的静态文字。请返回网页或查看源代码。',
                          'No static text. Return to the page or view its source.',
                          'В исходной разметке нет доступного текста. Вернитесь к странице или откройте её код.',
                        )
                      : AppLocale.inline(
                          '仅显示原始页面的文字。请在网页上进行操作。',
                          'Text from the original page. For live updates or actions, return to the page.',
                          'Здесь только текст исходной страницы. Чтобы увидеть обновления или выполнить действие, вернитесь на страницу.',
                        );
                  return ListView.builder(
                    key: const ValueKey('dsh-app-reading-view'),
                    padding: const EdgeInsets.fromLTRB(kSheetGutter, 4, kSheetGutter, 28),
                    itemCount: rows.length + 1,
                    itemBuilder: (context, index) {
                      final row = index == 0 ? (text: note, heading: false) : rows[index - 1];
                      return Semantics(
                        container: true,
                        header: row.heading,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            row.text,
                            style: index == 0
                                ? theme.bodySmall
                                : row.heading
                                ? theme.titleMedium
                                : theme.bodyLarge,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
