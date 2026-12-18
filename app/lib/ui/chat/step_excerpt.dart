// SPDX-License-Identifier: AGPL-3.0-only
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../diagnostics/secret_mask.dart' show findSecrets;
import '../../l10n/l10n.dart';

final _uuid = RegExp(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}|\b[0-9a-f]{24,}\b', caseSensitive: false);
final _callId = RegExp(
  r'\b(?:call|toolu|tool_call|run|attempt|thread|session|evt|trace|req|task|agent|invocation)[_-][a-z0-9:_-]{6,}\b',
  caseSensitive: false,
);
final _ansi = RegExp(r'\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*?(?:\x07|\x1b\\|$))');
final _spaces = RegExp(r'[\s\x00-\x1f\u200b-\u200f\u202a-\u202e\u2066-\u2069]+');
final _link = RegExp(r'''\b([a-z][a-z0-9+.-]*://)(?:[^/\s@]+@)?([^?#\s'"]+)(?:[?#][^\s'"]*)?''', caseSensitive: false);
final _sensitive = RegExp(
  r'''(?:\b(?:authorization|proxy-authorization|cookie|set-cookie|bearer|basic|ssh-rsa|ssh-ed25519)\s*(?:[:=]|\s)|'''
  r'''(?:^|[^\w])(?:[\w.-]+[_-])?(?:api[ _-]?key|private[ _-]?key|access[ _-]?key|(?:access|refresh|auth|session|id)?token|secret|password|passphrase|passwd|pwd|auth|credential|signature|client[_-]?secret|пароль|токен)["']?\s*(?:[=:]|\s)|'''
  r'''(?:^|\s)(?:-u|-H|--user|--header|--cookie|--oauth2-bearer)(?:\s|=)|-{3,}BEGIN [^\n]*PRIVATE KEY)''',
  caseSensitive: false,
);

/// Use only for a collapsed preview. Never mutate the source, target URI,
/// clipboard or full, explicitly opened details. Keep expensive work bounded
/// even if a tool returned a multi-megabyte log.
String stepExcerpt(String source, int limit) {
  if (source.isEmpty) return '';
  final cut = source.length > 4096;
  final stop = cut && (source.codeUnitAt(4095) & 0xfc00) == 0xd800 ? 4095 : 4096;
  var text = (cut ? source.substring(0, stop) : source).replaceAll(_ansi, '');
  // Some terminals print one assignment on a line; do not guess the end of
  // quoted, escaped or space-containing credentials. Discard the rest.
  final sensitive = _sensitive.firstMatch(text);
  if (sensitive != null) text = '${text.substring(0, sensitive.start)} ${appL10n.stepReaderHidden}';
  text = text.replaceAllMapped(_link, (m) => '${m[1]}${m[2]}');
  final secrets = findSecrets(text);
  if (secrets.isNotEmpty) {
    final out = StringBuffer();
    var pos = 0;
    for (final secret in secrets) {
      out.write(text.substring(pos, secret.start));
      out.write(appL10n.stepReaderHidden);
      pos = secret.end;
    }
    text = (out..write(text.substring(pos))).toString();
  }
  text = text.replaceAll(_uuid, '').replaceAll(_callId, '').replaceAll(_spaces, ' ').trim();
  if (text.isEmpty) return '';
  final prefix = text.characters.take(limit).toString().trimRight();
  return cut || prefix.length < text.length ? '$prefix…' : prefix;
}

// Real, provider-supplied summary only. Unlike tool logs this can contain
// several paragraphs; neither the first line nor an arbitrary length is a
// valid truncation boundary. Keep credentials out of the automatic reading.
final _assignment = RegExp(
  r'''(?:\b(?:proxy-)?authorization\s*[:=]|\b(?:cookie|set-cookie|token|access[_-]?token|secret|password|passwd|api[_-]?key|credential|пароль|токен)["']?\s*[:=]|\b(?:bearer|basic)\s+|--(?:header|cookie|user)\s+)[^\n]*''',
  caseSensitive: false,
);

String spokenThought(String source) {
  if (source.isEmpty) return '';
  var value = source
      .replaceAll(_ansi, '')
      .replaceAllMapped(_link, (m) => '${m[1]}${m[2]}')
      .replaceAll(_assignment, appL10n.stepReaderHidden);
  final hits = findSecrets(value);
  if (hits.isNotEmpty) {
    final safe = StringBuffer();
    var pos = 0;
    for (final hit in hits) {
      safe
        ..write(value.substring(pos, hit.start))
        ..write(appL10n.stepReaderHidden);
      pos = hit.end;
    }
    value = (safe..write(value.substring(pos))).toString();
  }
  return value.replaceAll('**', '').replaceAll(_uuid, '').replaceAll(_callId, '').replaceAll(_spaces, ' ').trim();
}
