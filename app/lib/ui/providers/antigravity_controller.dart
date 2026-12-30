// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/android_features.dart';
import '../../state/hosts_state.dart';
import '../../state/models_state.dart';

final antigravityVisibleProvider = Provider<bool>(
  (ref) => ref.watch(operatingSystemProvider) == 'android' && ref.watch(activeHostProvider).isLocal,
);

const _stageText = {
  'checking': 'Проверяем подключение…',
  'prepare': 'Подготовка компонентов…',
  'install': 'Загружаем и проверяем клиент Google…',
  'config': 'Настраиваем подключение для одного аккаунта…',
  'browser': 'Ожидание входа в браузере…',
  'manual': 'Ожидание кода из браузера…',
  'invalid': 'Проверьте код из браузера',
  'verifying': 'Подтверждаем вход…',
  'quota': 'Проверяем лимиты Gemini…',
  'disconnect': 'Отключаем Antigravity…',
  'shortcut': 'Выберите папку плагинов Jieshuo+',
  'cancel': 'Отменяем операцию…',
};
const _failures = {
  'failed': 'Не удалось выполнить действие. Попробуйте ещё раз.',
  'network': 'Нет соединения с Google. Проверьте интернет.',
  'engine': 'Запустите локальный движок в обычном режиме и повторите попытку.',
  'timeout': 'Время ожидания истекло. Начните вход заново или выберите вход по коду.',
  'busy': 'Другая операция ещё не завершилась. Подождите немного.',
  'storage': 'Не удалось записать данные в хранилище приложения. Проверьте свободное место.',
  'settings': 'Не удалось безопасно изменить настройки. Исходный файл сохранён.',
  'install': 'Не удалось установить клиент Google. Проверьте интернет и свободное место.',
  'unverified': 'Не удалось подтвердить подлинность установщика. Потребуется обновление DSH Go RU.',
  'existing': 'Не удалось установить клиент рядом с прежней версией. Ваши файлы не заменены.',
  'url': 'Не удалось проверить адрес входа Google. Попробуйте вход по коду.',
  'browser': 'Не удалось открыть браузер. Оставьте приложение на экране и проверьте браузер по умолчанию.',
  'input': 'Нужна ссылка или код именно от этого входа. Скопируйте их заново.',
  'clipboard': 'В буфере обмена нет подходящего текста. Вставьте код в поле вручную.',
  'auth': 'Сеанс Google недоступен. Войдите заново в тот же аккаунт.',
  'port': 'Не удалось принять ответ браузера. Выберите вход по коду.',
  'unavailable': 'Не удалось запустить клиент Google в локальной среде. Перезапустите движок.',
  'logout': 'Не удалось подтвердить выход. Проверьте подключение ещё раз.',
  'quotaFormat': 'Клиент Google не передал сведения о лимитах Gemini в поддерживаемом формате.',
  'format': 'Получен непонятный ответ. Попробуйте обновить приложение.',
  'folder': 'Выберите папку «Плагины» внутри «解说» или Jieshuo во внутренней памяти и разрешите запись.',
  'backup': 'В папке уже есть другая резервная копия. Сохраните её отдельно и повторите.',
  'changed': 'Содержимое папки изменилось. Проверьте его и выберите папку ещё раз.',
};
const _noticeText = {
  'old': 'Установлен старый клиент Google. Подключение установит новую версию отдельно.',
  'ready': 'Вход выполнен. Выберите модель Google Antigravity в чате.',
  'disconnected': 'Вы вышли из аккаунта Google Antigravity на этом устройстве.',
  'cancelled': 'Действие отменено.',
  'installed': 'Ярлык «Узнать лимит Gemini» сохранён. Обновите список плагинов Jieshuo+.',
  'same': 'Актуальный ярлык уже установлен.',
  'replaced': 'Ярлык обновлён. Предыдущая версия сохранена в файле main.lua.bak.',
};

class GeminiWindow {
  const GeminiWindow(this.weekly, this.remaining, this.reset);
  final bool weekly;
  final double? remaining;
  final DateTime? reset;
  static GeminiWindow? read(Object? row) {
    if (row is! Map || !const {'five', 'weekly'}.contains(row['window'])) return null;
    final amount = row['remaining'];
    final stamp = row['reset'];
    final remaining = amount is num && amount.isFinite && amount >= 0 && amount <= 100 ? amount.toDouble() : null;
    final time = stamp is int && stamp >= 1577836800000 && stamp < 4102444800000
        ? DateTime.fromMillisecondsSinceEpoch(stamp)
        : null;
    if (remaining == null && time == null) return null;
    return GeminiWindow(row['window'] == 'weekly', remaining, time);
  }

  String describe(DateTime now) {
    final title = weekly ? 'Недельный лимит' : 'Лимит на 5 часов';
    final n = remaining;
    final amount = n == null
        ? 'Процент не указан'
        : 'Осталось ${n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '').replaceFirst('.', ',')} %';
    final end = reset?.toLocal();
    if (end == null) return '$title. $amount. Время сброса не указано.';
    String two(int v) => v.toString().padLeft(2, '0');
    final at = '${two(end.day)}.${two(end.month)} в ${two(end.hour)}:${two(end.minute)}';
    final micros = end.difference(now).inMicroseconds;
    if (micros <= 0) return '$title. $amount. Время сброса уже наступило. Проверьте лимит снова.';
    final m = (micros / Duration.microsecondsPerMinute).ceil();
    final until = [
      if (m >= 1440) '${m ~/ 1440} дн.',
      if (m ~/ 60 % 24 != 0) '${m ~/ 60 % 24} ч.',
      if (m % 60 != 0) '${m % 60} мин.',
    ].join(' ');
    return '$title. $amount. Сброс через $until, $at по местному времени.';
  }
}

class AgState {
  const AgState({
    this.account = 'unknown',
    this.stage = '',
    this.action = '',
    this.failure = '',
    this.notice = '',
    this.rows = const [],
    this.quotaUpdatedAt,
  });
  final String account;
  final String stage;
  final String action;
  final String failure;
  final String notice;
  final List<GeminiWindow> rows;
  final DateTime? quotaUpdatedAt;
  bool get connected => account == 'connected';
  bool get busy => stage.isNotEmpty;
  bool get awaitingCode => stage == 'manual' || stage == 'invalid';
  bool get browser => stage == 'browser' || awaitingCode;
  GeminiWindow? get fiveHourWindow => rows.where((r) => !r.weekly).firstOrNull;
  GeminiWindow? get weeklyWindow => rows.where((r) => r.weekly).firstOrNull;
  bool hasExpiredReset(DateTime now) => rows.any((r) => r.reset != null && !r.reset!.isAfter(now));
  String get label =>
      _stageText[stage] ??
      switch (account) {
        'off' => 'Не подключено',
        'connected' => 'Подключено',
        'expired' => 'Требуется повторный вход',
        _ => 'Подключение не проверено',
      };
  String? get message => switch ((failure, action)) {
    ('timeout', 'quota') => 'Не удалось получить лимиты вовремя. Проверьте интернет и повторите проверку.',
    ('timeout', 'status') => 'Время ожидания истекло. Повторите проверку подключения.',
    ('timeout', 'disconnect') => 'Не удалось подтвердить выход вовремя. Проверьте состояние подключения.',
    ('timeout', 'shortcut') => 'Не удалось установить ярлык вовремя. Выберите папку ещё раз.',
    _ => _failures[failure] ?? _noticeText[notice],
  };
  AgState phase(String next, [String problem = '']) =>
      AgState(account: account, stage: next, action: action, failure: problem);
}

final antigravityChannelProvider = Provider<MethodChannel>((ref) => const MethodChannel('dsh/antigravity'));
final antigravityProvider = NotifierProvider<AntigravityController, AgState>(AntigravityController.new);

class AntigravityController extends Notifier<AgState> {
  static int _lastId = 0;
  int _id = 0;
  late MethodChannel _bridge;
  Future<void>? _current;
  DateTime? _lastQuotaAttemptAt;
  bool _queuedQuotaRefresh = false;
  @override
  AgState build() {
    _bridge = ref.watch(antigravityChannelProvider);
    _bridge.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (!ref.mounted ||
          !state.busy ||
          call.method != 'phase' ||
          args is! Map ||
          args['id'] != _id ||
          state.stage == 'cancel') {
        return;
      }
      final stage = args['phase'];
      if (stage is String && const {'install', 'config', 'browser', 'manual', 'invalid', 'verifying'}.contains(stage)) {
        state = state.phase(stage, stage == 'invalid' ? 'input' : '');
      }
    });
    ref.onDispose(() {
      _queuedQuotaRefresh = false;
      _bridge.setMethodCallHandler(null);
      if (_current != null) unawaited(_send('cancel'));
    });
    return const AgState();
  }

  Future<bool> _send(String method, [String? value]) async {
    try {
      return await _bridge.invokeMethod<bool>(method, {'id': _id, 'value': ?value}) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> cancel() async {
    if (!state.busy || state.stage == 'cancel' || state.action == 'shortcut') return;
    final current = _current;
    state = state.phase('cancel');
    await _send('cancel');
    await current;
  }

  int _pageGeneration = 0;

  /// Navigating back or switching away from the phone must not open a browser later.
  /// This does not sign the user out or change any saved setting.
  void leavePage({required bool quotaOnly, required bool checkedQuota}) {
    if (!ref.mounted) return;
    if (!quotaOnly) _pageGeneration++;
    if (!state.busy || state.stage == 'cancel') return;
    if (quotaOnly
        ? checkedQuota && state.action == 'quota'
        : const {'manual', 'connect', 'reconnect'}.contains(state.action)) {
      unawaited(_send('cancel'));
    }
  }

  Future<void> manual() async {
    final page = _pageGeneration;
    if (state.stage == 'browser') await cancel();
    if (ref.mounted && page == _pageGeneration && !state.busy) await run('manual');
  }

  int? get codePromptId => state.awaitingCode ? _id : null;

  Future<void> answer(String raw) async {
    if (!state.awaitingCode) return;
    if (raw.trim().isEmpty || raw.length > 8192) {
      state = state.phase('invalid', 'input');
      return;
    }
    final id = _id;
    state = state.phase('verifying');
    final accepted = await _send('answer', raw);
    if (!accepted && ref.mounted && _id == id && state.stage == 'verifying') state = state.phase('invalid', 'input');
  }

  void emptyClipboard() {
    if (state.awaitingCode) state = state.phase('invalid', 'clipboard');
  }

  Future<void> reopen() async {
    final id = _id;
    if (state.browser && !await _send('reopen') && ref.mounted && id == _id && state.browser) {
      state = state.phase(state.stage, 'browser');
    }
  }

  Future<void> refreshQuotaIfNeeded({
    Duration maxAge = const Duration(seconds: 60),
    Duration minInterval = const Duration(seconds: 20),
    bool queueIfBusy = false,
  }) {
    if (!ref.read(antigravityVisibleProvider)) {
      return Future<void>.value();
    }
    if (state.busy) {
      if (queueIfBusy && state.action == 'quota') {
        _queuedQuotaRefresh = true;
      }
      return Future<void>.value();
    }
    final now = DateTime.now();
    final lastAttempt = _lastQuotaAttemptAt;
    if (lastAttempt != null && now.difference(lastAttempt) < minInterval) {
      return Future<void>.value();
    }
    final updated = state.quotaUpdatedAt;
    final resetDue = state.hasExpiredReset(now);
    if (!resetDue && maxAge > Duration.zero && state.rows.isNotEmpty && updated != null && now.difference(updated) < maxAge) {
      return Future<void>.value();
    }
    return run('quota');
  }

  Future<void> run(String action) {
    if (state.busy) return _current ?? Future<void>.value();
    if (!ref.read(antigravityVisibleProvider)) {
      state = const AgState(failure: 'engine');
      return Future<void>.value();
    }
    final task = _run(action);
    _current = task;
    return task;
  }

  Future<void> _run(String action) async {
    final id = _id = ++_lastId;
    final account = state.account;
    final isQuota = action == 'quota';
    if (!isQuota) _queuedQuotaRefresh = false;
    final prevRows = isQuota ? state.rows : const <GeminiWindow>[];
    final prevQuotaAt = isQuota ? state.quotaUpdatedAt : null;
    if (isQuota) _lastQuotaAttemptAt = DateTime.now();
    final stage = switch (action) {
      'status' => 'checking',
      'disconnect' || 'quota' || 'shortcut' => action,
      _ => 'prepare',
    };
    state = AgState(
      account: account,
      action: action,
      stage: stage,
      rows: prevRows,
      quotaUpdatedAt: prevQuotaAt,
    );
    try {
      if (action == 'shortcut') {
        final status = await _bridge.invokeMethod<String>('shortcut', {'id': id});
        if (!ref.mounted || _id != id) return;
        state = AgState(
          account: account,
          action: action,
          notice: _noticeText.containsKey(status) ? status! : '',
          failure: _noticeText.containsKey(status)
              ? ''
              : _failures.containsKey(status)
              ? status!
              : 'folder',
        );
        return;
      }
      final res = await _bridge.invokeMapMethod<Object?, Object?>('run', {'id': id, 'action': action});
      if (!ref.mounted || _id != id) return;
      final problem = res?['error'];
      final next = res?['state'];
      if (problem != null || next is! String || !const {'connected', 'off', 'expired'}.contains(next)) {
        final cancelled = problem == 'cancelled';
        final keepRows = isQuota && problem != 'auth';
        state = AgState(
          account: problem == 'auth' ? 'expired' : account,
          action: action,
          notice: cancelled ? 'cancelled' : '',
          rows: keepRows ? prevRows : const [],
          quotaUpdatedAt: keepRows ? prevQuotaAt : null,
          failure: cancelled
              ? ''
              : problem is String && _failures.containsKey(problem)
              ? problem
              : 'failed',
        );
        if (problem == 'auth') ref.invalidate(modelCatalogProvider);
        return;
      }
      final raw = res?['rows'];
      final buckets = <bool, GeminiWindow>{};
      if (isQuota && next == 'connected' && raw is List) {
        for (final entry in raw.take(8)) {
          final row = GeminiWindow.read(entry);
          if (row != null) buckets.putIfAbsent(row.weekly, () => row);
        }
      }
      final rows = buckets.values.toList();
      final notice = res?['notice'];
      final keepFallback = isQuota && next == 'connected' && rows.isEmpty;
      state = AgState(
        account: next,
        action: action,
        notice: notice is String && _noticeText.containsKey(notice) ? notice : '',
        rows: keepFallback ? prevRows : rows,
        quotaUpdatedAt: isQuota && next == 'connected'
            ? (rows.isNotEmpty ? DateTime.now() : prevQuotaAt)
            : null,
        failure: !isQuota
            ? ''
            : next != 'connected'
            ? 'auth'
            : rows.isEmpty
            ? 'quotaFormat'
            : '',
      );
      if (next != account || const {'status', 'connect', 'reconnect', 'manual'}.contains(action)) {
        ref.invalidate(modelCatalogProvider);
      }
    } catch (_) {
      if (ref.mounted && _id == id) {
        state = AgState(
          account: account,
          action: action,
          failure: 'failed',
          rows: prevRows,
          quotaUpdatedAt: prevQuotaAt,
        );
      }
    } finally {
      if (_id == id) {
        _current = null;
        if (isQuota && _queuedQuotaRefresh) {
          _queuedQuotaRefresh = false;
          if (ref.mounted &&
              !state.busy &&
              state.account == 'connected' &&
              state.notice != 'cancelled' &&
              ref.read(antigravityVisibleProvider)) {
            scheduleMicrotask(() {
              if (ref.mounted && !state.busy && ref.read(antigravityVisibleProvider)) {
                unawaited(run('quota'));
              }
            });
          }
        }
      }
    }
  }
}
