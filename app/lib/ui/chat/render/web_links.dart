// SPDX-License-Identifier: AGPL-3.0-only
import 'package:gpt_markdown/plusparse/entities.dart' show decodeEntities;
import 'package:gpt_markdown/plusparse/plusparse.dart';

final _scheme = RegExp(r'^https?://', caseSensitive: false);
final _invalid = RegExp(r'[\s\\\x00-\x1f\x7f]');
final _webText = RegExp(
  r'''(?<![\w./@])https?://(?:\[[\da-f:.]+\]|[^\s<>\[\]{}"'«»“”‘’`*|\uE000])+''',
  caseSensitive: false,
);
final _punctuation = RegExp(r'[.,!?;:…。，！？；：]+$');

/// Validate the scheme and authority without reconstructing the URL. The
/// query (including duplicate keys, escapes and +) belongs to the recipient.
Uri? chatWebUri(String target) {
  if (!_scheme.hasMatch(target) || _invalid.hasMatch(target)) return null;
  final uri = Uri.tryParse(target);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.authority.contains('@')) return null;
  if (uri.port <= 0 || uri.port > 65535) return null;
  return uri;
}

typedef ChatWebLink = ({int start, int end, String text, Uri uri});

Iterable<ChatWebLink> chatWebLinks(String source) sync* {
  if (!source.contains('://')) return;
  for (final match in _webText.allMatches(source)) {
    final raw = match[0]!;
    var end = raw.length;
    var balance = '('.allMatches(raw).length - ')'.allMatches(raw).length;
    while (end > 0) {
      if (raw[end - 1] == ')' && balance < 0) {
        end--;
        balance++;
        continue;
      }
      final suffix = _punctuation.firstMatch(raw.substring(0, end));
      if (suffix == null || (suffix.start > 0 && raw[suffix.start - 1] == '=')) break;
      end = suffix.start;
    }
    final text = raw.substring(0, end);
    final uri = chatWebUri(text);
    if (uri != null) yield (start: match.start, end: match.start + end, text: text, uri: uri);
  }
}

/// GFM only auto-links dotted names without ports. CommonMark's `<URL>`
/// syntax also handles localhost, IP literals and explicit ports. Ask the
/// same parser which occurrences are prose: an identical address can also
/// be a code sample, an image source, a link label or a reference target.
String autolinkChatWebText(String source, {MarkdownHtml? html}) {
  final links = chatWebLinks(source).where((link) {
    final authority = link.text.substring(link.text.indexOf('://') + 3).split(RegExp('[/?#]')).first;
    return !authority.contains('.') || authority.contains(':') || link.text.contains('@');
  }).toList();
  if (links.isEmpty) return source;
  final marker = 'dshchaturl${source.length}x';
  if (decodeEntities(source).contains(marker)) return source;
  final probe = StringBuffer();
  var at = 0;
  for (final (i, link) in links.indexed) {
    final host = link.start + link.text.indexOf('://') + 3;
    probe.write(source.substring(at, host));
    probe.write('$marker$i.');
    at = host;
  }
  probe.write(source.substring(at));
  final pattern = RegExp('$marker([0-9]+)\\.');
  final plain = <int>{};
  final pending = [...Plusparse.parse(probe.toString(), html: html).children];
  while (pending.isNotEmpty) {
    switch (pending.removeLast()) {
      case MdText(:final text):
        for (final match in pattern.allMatches(text)) {
          plain.add(int.parse(match[1]!));
        }
      case MdParagraph(:final children) ||
          MdHeading(:final children) ||
          MdBlockQuote(:final children) ||
          MdBold(:final children) ||
          MdItalic(:final children) ||
          MdStrike(:final children) ||
          MdUnderline(:final children) ||
          MdSuperscript(:final children) ||
          MdSubscript(:final children) ||
          MdHighlight(:final children) ||
          MdCheckbox(:final children) ||
          MdRadio(:final children) ||
          MdCustomBlock(data: HtmlElementData(:final children)):
        pending.addAll(children);
      case MdUnorderedList(:final items) || MdOrderedList(:final items):
        for (final item in items) {
          pending.addAll(item.children);
        }
      case MdTable(:final header, :final rows):
        for (final row in [header, ...rows]) {
          for (final cell in row.cells) {
            pending.addAll(cell.content);
          }
        }
      case MdFootnoteDefinitions(:final footnotes):
        for (final note in footnotes) {
          pending.addAll(note.children);
        }
      default:
        break;
    }
  }
  if (plain.isEmpty) return source;
  final result = StringBuffer();
  at = 0;
  for (final (i, link) in links.indexed) {
    if (!plain.contains(i)) continue;
    result.write(source.substring(at, link.start));
    result.write('<${link.text}>');
    at = link.end;
  }
  result.write(source.substring(at));
  return result.toString();
}
