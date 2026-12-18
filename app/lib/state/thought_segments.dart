// SPDX-License-Identifier: AGPL-3.0-only
import '../l10n/l10n.dart';

// The gateway can prepend a mixed-language notice. It is a visible UI
// marker, not a language hint for all prose and not a command to execute.
final _notice = RegExp(
  r'^([ \t]{0,3}(?:\*\*)?)(?:\[后台通知\s*[·•]\s*system\](?:\s*\[Notice\])?|\[Notice\])(?=[ \t]|$)',
  multiLine: true,
  caseSensitive: false,
);

String localizeThoughtNotice(String source) {
  if (!AppLocale.isRussian || !source.contains('[')) return source;
  String? fence;
  return source
      .split('\n')
      .map((line) {
        final marker = _fence.firstMatch(line.trimLeft())?.group(1);
        if (marker != null) {
          if (fence == null) {
            fence = marker;
          } else if (marker.startsWith(fence!) && marker == line.trim()) {
            fence = null;
          }
          return line;
        }
        if (fence != null) return line;
        return line.replaceFirstMapped(_notice, (m) => '${m[1]}${appL10n.thoughtNoticeHeader}');
      })
      .join('\n');
}

final _fence = RegExp(r'^(?:>\s*)*(`{3,}|~{3,})');
final _command = RegExp(
  r'^(?:[\$%]|[\w.-]+@[\w.-]+:|[A-Za-z_]\w*=|(?:sudo|env|sh|zsh|bash|fish|pwsh|powershell|cmd|'
  r'git|gh|curl|wget|python\d*|pip\d*|node|npm|npx|yarn|pnpm|java|javac|ssh|scp|rsync|kubectl|docker|'
  r'ls|cd|cat|cp|mv|rm|rmdir|mkdir|chmod|chown|touch|find|pwd|echo|printf|test|rg|grep|sort|head|tail|tee|'
  r'zip|unzip|tar|gradle|gradlew|flutter|dart|cargo|adb|apt|export|source|sed|awk|make|go|'
  r'import|from|def|class|const|let|var|final|return|function|fun|if|for|while|package|SELECT|INSERT|UPDATE|DELETE)(?:\s|$))',
);
final _codeOrCredential = RegExp(
  r'''(?:^\s*(?:[\[{]\s*(?:$|["'{\d])|["'}\]])|[{}|\\$]|(?:\w|\])\(|(?:^|\s)-[a-zA-Z]\b|--\w|'''
  r'''\b(?:authorization|cookie|bearer|api[ _-]?key|token|secret|password|passwd|credential|signature)["']?\s*[:=]|'''
  r'''\b(?:bearer|basic|cookie)\s+[a-z\d./_+~=-]{12,}|\b(?:token|password)\s+(?=[a-z\d./_+~=-]*[\d./_+~=-])[a-z\d./_+~=-]{12,}|(?:[A-Za-z\d_-]{25,})|'''
  r'''\b(?:git|curl|wget|bash|sudo|ls|cat|npm|python\d*|adb|flutter|gradlew?)\s+[-./~]\S*)''',
  caseSensitive: false,
);

// Gaps including URLs, resource names, technical identifiers, versions,
// flags, code, grammar delimiters and punctuation are copied byte for byte.
// No substitutions/placeholders have to survive a round-trip through ML Kit.
final _literal = RegExp(
  r'''"[^"\n]*[/\\][^"\n]*"|'[^'\n]*[/\\][^'\n]*'|'''
  r'`+[^`]*(?:`+|$)|\[[^\]]*\](?:\([^)]*\))?|<[^>\n]*>|'
  r'''(?:[A-Za-z][A-Za-z0-9+.-]*://|www\.)[^\s<>\u3400-\u9fff\u0400-\u052f]+|'''
  r'''(?<![^\s\u3400-\u9fff\u0400-\u052f])(?:[^\s\u3400-\u9fff\u0400-\u052f]*[/@_])[^\s\u3400-\u9fff\u0400-\u052f]*|'''
  r'''\b(?:[A-Za-z0-9]+[.-][A-Za-z0-9._-]+|[a-z]+[A-Z]\w*|[A-Z]{2,}\d*|\w*\d\w*)\b|'''
  r'''\b(?:Android|Flutter|Telegram|DeepSeek|Google|GitHub|JavaScript|Python|Dart|Kotlin|Linux|Windows|WebView|Ubuntu|ChatGPT)\b|[*~]+''',
);

final _segments = RegExp(
  r'''[A-Za-z][A-Za-z \t’‘“”'":;,!?().…–—-]*|'''
  r'[\u3400-\u4dbf\u4e00-\u9fff][\u3400-\u4dbf\u4e00-\u9fff \t，。、；？！：、“”‘’…]*',
);
final _han = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff]');
final _sentence = RegExp(r'[.?!]+(?=\s|$)|[。！？]+');
final _cyrillic = RegExp('[а-яА-ЯёЁ]');
final _letters = RegExp(r'[A-Za-z]{2,}');
final _invalidResult = RegExp(r'[\x00-\x1f<>{}\[\]@#^*_|~\\$`]');
final _riskySuffix = RegExp(r'\b(?:[a-z_]+[=:]|https?://|www\.)', caseSensitive: false);

/// Output from a model may not introduce another Markdown element, shell
/// syntax, link, interpolation, extra line or HTML into the existing widget.
bool safeThoughtResult(String value) =>
    value.length <= 4096 &&
    _cyrillic.hasMatch(value) &&
    !_invalidResult.hasMatch(value) &&
    !_riskySuffix.hasMatch(value);

/// Split within one line, never decide the language of the whole message.
/// The Android plugin's hard gate is 1024 UTF-16 units per request. Both
/// alphabets in _segments are BMP; other graphemes are not cut or rewritten.
Iterable<(int, int, bool)> thoughtSegments(String input) sync* {
  String? fence;
  var offset = 0;
  var continuation = false;
  for (final raw in input.split('\n')) {
    final base = offset;
    offset += raw.length + 1;
    final line = raw.trim();
    final indent = raw.length - raw.trimLeft().length;
    final marker = _fence.firstMatch(line)?.group(1);
    if (fence != null) {
      if (marker != null && marker.startsWith(fence) && marker == line) fence = null;
      continue;
    }
    if (marker != null) {
      fence = marker;
      continue;
    }
    final continued = continuation;
    continuation = line.endsWith('\\');
    if (line.isEmpty ||
        indent >= 4 ||
        raw.startsWith('\t') ||
        continued ||
        _command.hasMatch(line) ||
        _codeOrCredential.hasMatch(
          line.startsWith('{') || line.startsWith('[') || line.startsWith('"') ? line : line.replaceAll(_literal, ' '),
        )) {
      continue;
    }
    final mixedWithRussian = _cyrillic.hasMatch(line);
    var cursor = 0;
    for (final token in [..._literal.allMatches(line), null]) {
      final stop = token?.start ?? line.length;
      final gap = line.substring(cursor, stop);
      for (final run in _segments.allMatches(gap)) {
        final phrase = run[0]!;
        final chinese = _han.hasMatch(phrase[0]);
        var left = 0;
        for (final boundary in [..._sentence.allMatches(phrase), null]) {
          final right = boundary?.end ?? phrase.length;
          while (left < right) {
            var end = right;
            if (end - left > 960) {
              end = left + 960;
              if (!chinese) {
                final lastSpace = phrase.lastIndexOf(' ', end);
                if (lastSpace > left + 240) end = lastSpace;
              }
            }
            final slice = phrase.substring(left, end);
            final value = slice.trim();
            final from = base + indent + cursor + run.start + left + slice.length - slice.trimLeft().length;
            left = end;
            if (value.isEmpty) continue;
            if (!chinese &&
                (!_letters.hasMatch(value) ||
                    (mixedWithRussian &&
                        RegExp(r'^[A-Za-z]+$').hasMatch(value) &&
                        !RegExp(
                          r'^(?:done|ready|checking|waiting|starting|finished|complete|error|failed)$',
                          caseSensitive: false,
                        ).hasMatch(value)))) {
              continue;
            }
            yield (from, from + value.length, chinese);
          }
        }
      }
      cursor = token?.end ?? stop;
    }
  }
}
