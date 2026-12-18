// SPDX-License-Identifier: AGPL-3.0-only

import 'agy_error_catalog.dart';

/// The failure may come from a remote host or an old transcript. Validate it
/// again, including the numbers, before putting anything on the clipboard.
/// Never copy the raw message, a server detail field or the error code.
class AgyFailure {
  const AgyFailure._(this.summary, this.details);
  final String summary;
  final String details;
  static const _shapeKeys = {
    'Поля события',
    'Поля чанка',
    'Поля содержимого',
    'Поля обновления',
    'Поля JSON-RPC',
    'Поля результата',
  };
  static const _shapeReasons = {'THOUGHT_ONLY', 'EMPTY_RESPONSE', 'ACP_STOP', 'ACP_INCOMPLETE', 'ACP_FRAME'};

  /// Long diagnostic reports are split into stable, separately focusable
  /// sections. Old, shorter transport messages retain their existing target.
  Iterable<String> get readerBlocks sync* {
    const boundary = '\nСобытия ACP: ';
    final i = details.indexOf(boundary);
    if (i < 0) {
      yield details;
    } else {
      yield details.substring(0, i);
      yield* details.substring(i + 1).split('\n');
    }
  }

  static const _prefix = 'Google Antigravity: ';
  static const _unknown = AgyFailure._(
    'Google Antigravity: не удалось проверить формат сообщения об ошибке.',
    'Источник: неизвестен. Непроверенные данные скрыты.',
  );

  String get clipboard => '$summary\n$details';

  static AgyFailure? parse(String? message) {
    if (message == null || !message.startsWith(_prefix)) return null;
    if (message.length > 1600) return _unknown;
    final lines = message.split('\n');
    if (lines.length < 4 || lines.length > 17) return _unknown;
    String? field(int index, String prefix) =>
        lines[index].startsWith(prefix) ? lines[index].substring(prefix.length) : null;
    final stage = field(1, 'Этап: ');
    final source = field(2, 'Источник: ');
    final reason = field(3, 'Причина: ');
    final text = agyReasons[reason];
    if (text == null || !agyStages.contains(stage) || !agySources.contains(source) || lines.first != '$_prefix$text') {
      return _unknown;
    }
    final details = ['Этап: $stage', 'Источник: $source', 'Причина: $reason'];
    final extras = <String, String>{};
    for (final line in lines.skip(4)) {
      final parts = line.split(': ');
      if (parts.length != 2 || extras.containsKey(parts.first)) return _unknown;
      final value = parts.last;
      final field = parts.first;
      if (field == 'События ACP' || _shapeKeys.contains(field) || field == 'Продолжение') {
        if (!_shapeReasons.contains(reason)) return _unknown;
        if (field == 'Продолжение') {
          if (value != 'запрошено один раз' && value != 'не запрашивалось') return _unknown;
        } else {
          final names = value.split(', ');
          final events = field == 'События ACP';
          final allowed = events ? agyAcpEvents : agyAcpKeys;
          if (names.length > (events ? 14 : 8) ||
              names.toSet().length != names.length ||
              names.where((v) => v.startsWith('другие')).length > 1 ||
              !names.every(allowed.contains)) {
            return _unknown;
          }
        }
      } else if (field == 'Сигнал') {
        if (!const {
          'SIGTERM',
          'SIGKILL',
          'SIGINT',
          'SIGABRT',
          'SIGSEGV',
          'SIGILL',
          'SIGPIPE',
          'SIGHUP',
          'SIGBUS',
          'SIGTRAP',
        }.contains(value)) {
          return _unknown;
        }
      } else {
        final time = field == 'Время запроса';
        if (time && !value.endsWith(' мс')) return _unknown;
        final raw = time ? value.substring(0, value.length - 3) : value;
        final n = int.tryParse(raw);
        if (n == null || n.toString() != raw) return _unknown;
        final allowed = switch (field) {
          'HTTP' => n >= 400 && n <= 599,
          'Код JSON-RPC' => n >= -32768 && n <= 32767,
          'Код выхода agy' => n >= 0 && n <= 255,
          'Время запроса' => n >= 0 && n <= 999999,
          _ => false,
        };
        if (!allowed) return _unknown;
      }
      extras[field] = value;
    }
    final shapeFields = extras.keys.where((k) => k == 'События ACP' || _shapeKeys.contains(k) || k == 'Продолжение');
    if (shapeFields.isNotEmpty &&
        (shapeFields.first != 'События ACP' ||
            extras.keys.last != 'Продолжение' ||
            extras.keys.skipWhile((k) => k != 'События ACP').length != shapeFields.length)) {
      return _unknown;
    }
    details.addAll(extras.entries.map((e) => '${e.key}: ${e.value}'));
    return AgyFailure._('$_prefix$text', details.join('\n'));
  }
}
