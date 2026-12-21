// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:dsh_client/dsh_client.dart' show ProviderGroup;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/connection_state.dart';
import '../../state/models_state.dart';
import '../common/app_dialog.dart';
import '../common/list_page_row.dart';
import '../shell/page_frame.dart';
import 'agy_orchestrator.dart';
import 'antigravity_controller.dart';
import 'provider_widgets.dart' show Monogram;

export 'antigravity_controller.dart' show antigravityProvider, antigravityVisibleProvider;

const _title = 'Google Antigravity';

/// This route is the *entire* capability provided by the optional Jieshuo+ shortcut.
/// There is no automatic run on entry, no return value containing a quota or a credential.
bool _quotaOpen = false;
Future<void> openAntigravityQuota(BuildContext context) async {
  if (_quotaOpen) return;
  _quotaOpen = true;
  try {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => const AntigravityPage(quotaOnly: true)));
  } finally {
    _quotaOpen = false;
  }
}

class AntigravityRow extends ConsumerStatefulWidget {
  const AntigravityRow({super.key});
  @override
  ConsumerState<AntigravityRow> createState() => _AntigravityRowState();
}

class _AntigravityRowState extends ConsumerState<AntigravityRow> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _check();
    });
  }

  void _check() {
    if (!ref.read(antigravityProvider).busy && ref.read(antigravityVisibleProvider)) {
      unawaited(ref.read(antigravityProvider.notifier).run('status'));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeConnectionProvider, (old, next) {
      if (next.value?.isLocal == true && next.value != old?.value) _check();
    });
    final state = ref.watch(antigravityProvider);
    void open() => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const AntigravityPage()));
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: '$_title. ${state.label}',
      onTap: open,
      child: ListPageRow(
        leading: const Monogram('Google'),
        title: _title,
        subtitle: state.label,
        onTap: open,
        titleMaxLines: 2,
        subtitleMaxLines: 3,
        chevron: true,
      ),
    );
  }
}

class AntigravityPage extends ConsumerStatefulWidget {
  const AntigravityPage({super.key, this.quotaOnly = false});
  final bool quotaOnly;
  @override
  ConsumerState<AntigravityPage> createState() => _AntigravityPageState();
}

class _AntigravityPageState extends ConsumerState<AntigravityPage> {
  final _answer = TextEditingController();
  bool _quotaRequested = false;
  bool _confirmationOpen = false;
  bool _holdingCodeField = false;
  bool _leaving = false;
  late final AntigravityController _commands;
  @override
  void initState() {
    super.initState();
    _commands = ref.read(antigravityProvider.notifier);
    if (!widget.quotaOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final prev = ref.read(antigravityProvider);
        if (!prev.busy && prev.account == 'unknown') unawaited(_commands.run('status'));
      });
    }
  }

  @override
  void dispose() {
    _leaving = true;
    _commands.leavePage(quotaOnly: widget.quotaOnly, checkedQuota: _quotaRequested);
    _answer.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final prompt = _commands.codePromptId;
    if (prompt == null) return;
    final previous = _answer.value;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {}
    if (!mounted ||
        !ref.read(antigravityVisibleProvider) ||
        _commands.codePromptId != prompt ||
        _answer.value != previous) {
      return;
    }
    if (text == null || text.trim().isEmpty || text.length > 8192) {
      _commands.emptyClipboard();
      return;
    }
    _answer.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _submit() {
    if (_commands.codePromptId == null) return;
    _holdingCodeField = true;
    final raw = _answer.text;
    _answer.clear();
    unawaited(_commands.answer(raw));
  }

  Future<void> _confirm(String action) async {
    if (_confirmationOpen) return;
    _confirmationOpen = true;
    final quit = action == 'disconnect';
    bool? ok;
    try {
      ok = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(quit ? 'Отключить Antigravity?' : 'Ярлык для Jieshuo+'),
          content: SingleChildScrollView(
            child: Text(
              quit
                  ? 'Клиент Google выйдет из аккаунта в локальной среде. Чаты и настройки DSH Go RU сохранятся. Для следующего подключения понадобится вход.'
                  : 'Выберите папку «Плагины» внутри Jieshuo или 解说 во внутренней памяти. Ярлык «Узнать лимит Gemini» откроет DSH Go RU. Нажмите «Проверить лимит» на открывшемся экране. Данные входа в папку не копируются.',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(quit ? 'Отключить' : 'Выбрать папку'),
            ),
          ],
        ),
      );
    } finally {
      _confirmationOpen = false;
    }
    if (ok != true || !mounted || !ref.read(antigravityVisibleProvider)) return;
    final now = ref.read(antigravityProvider);
    if (now.connected && !now.busy) await _commands.run(action);
  }

  void _quota() {
    if (widget.quotaOnly) setState(() => _quotaRequested = true);
    unawaited(_commands.run('quota'));
  }

  void _retry(AgState state) {
    switch (state.action) {
      case 'disconnect' || 'shortcut':
        unawaited(_confirm(state.action));
      case 'manual':
        unawaited(_commands.manual());
      case 'reconnect' || 'connect':
        unawaited(_commands.run(state.action));
      default:
        unawaited(_commands.run('status'));
    }
  }

  Widget _line(String text, {bool heading = false, bool announce = false, Key? key}) {
    return Semantics(
      key: key,
      container: true,
      header: heading,
      liveRegion: announce,
      child: Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Text(
          text,
          style: heading ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyLarge,
        ),
      ),
    );
  }

  Widget _action(String label, VoidCallback? onTap, {bool primary = false, Key? key}) {
    final button = primary
        ? FilledButton(
            onPressed: onTap,
            child: Text(label, textAlign: TextAlign.center),
          )
        : OutlinedButton(
            onPressed: onTap,
            child: Text(label, textAlign: TextAlign.center),
          );
    return Padding(
      key: key ?? ValueKey(label),
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
        child: button,
      ),
    );
  }

  Widget _card(List<Widget> entries, {Key? key}) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 16),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: entries),
          ),
        ),
      ),
    );
  }

  // The same models/catalog as the chat picker. Do not issue another login
  // request or render CLI errors/IDs in this accessibility tree.
  Widget _models() {
    final catalog = ref.watch(modelCatalogProvider);
    final groups = catalog.value?.groups;
    final rows = <String, String>{};
    final seenLabels = <String>{};
    for (final group in groups ?? const <ProviderGroup>[]) {
      if (group.id != 'google-antigravity-ru' && group.id != 'antigravity') continue;
      for (final model in group.models) {
        if (model.id == 'default' || model.name.trim().isEmpty) continue;
        final name = model.name.trim();
        if (!_safeName(name)) continue;
        const labels = {
          'low': 'низкий',
          'medium': 'средний',
          'high': 'высокий',
          'xhigh': 'очень высокий',
          'max': 'максимальный',
        };
        final levels = model.efforts.map((e) => labels[e.id]).whereType<String>().toSet();
        final detail = levels.isEmpty ? '' : '. Уровни размышления: ${levels.join(', ')}';
        final label = name + detail;
        if (!rows.containsKey(model.id) && seenLabels.add(label)) rows[model.id] = label;
      }
    }
    return _card([
      _line('Модели аккаунта', heading: true),
      if (catalog.isLoading)
        _line('Обновляем список моделей…', announce: true)
      else if (catalog.hasError || rows.isEmpty)
        _line('Список моделей пока недоступен. Проверьте интернет и обновите список.', announce: true)
      else ...[
        for (final row in rows.entries) _line(row.value, key: ValueKey('ag-model-${row.key}')),
        _line('Выберите модель в чате. Доступны вложения и инструменты, разрешённые в этом чате.'),
      ],
      if (!catalog.isLoading) _action('Обновить список моделей', () => ref.invalidate(modelCatalogProvider)),
    ]);
  }

  bool _safeName(String value) =>
      value.length <= 180 &&
      !RegExp(
        r'[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069]|(?:access|refresh|id)[_-]?token|client[_-]?(?:secret|id)|api[_-]?key|authorization|(?:code|state)\s*=|GOCSPX-|AIza[\w-]{16,}|ya29\.|eyJ[\w-]+\.[\w-]+\.[\w-]+|\.apps\.googleusercontent\.com|https?://|Bearer\s|\S+@\S+\.\S+',
        caseSensitive: false,
      ).hasMatch(value);

  List<Widget> _limits(AgState state, {bool reconnect = false}) {
    final now = DateTime.now();
    return [
      if (state.rows.isNotEmpty) ...[
        _line('Результаты проверки лимитов', heading: true, announce: true, key: const ValueKey('ag-quota-result')),
        for (final weekly in [false, true])
          _line(
            state.rows.where((w) => w.weekly == weekly).firstOrNull?.describe(now) ??
                (weekly ? 'Недельный лимит не указан.' : 'Лимит на 5 часов не указан.'),
            key: ValueKey('limit-$weekly'),
          ),
      ],
      if (!reconnect)
        _action(
          state.action == 'quota' && state.failure.isNotEmpty ? 'Повторить проверку лимита' : 'Проверить лимит',
          state.busy ? null : _quota,
          primary: true,
          key: const ValueKey('ag-quota-control'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final visible = ref.watch(antigravityVisibleProvider);
    ref.listen(antigravityVisibleProvider, (before, next) {
      if (!next && !_leaving) {
        _answer.clear();
        _commands.leavePage(quotaOnly: widget.quotaOnly, checkedQuota: _quotaRequested);
      }
    });
    final state = ref.watch(antigravityProvider);
    ref.listen(antigravityProvider, (before, next) {
      if (before?.awaitingCode == true && !next.awaitingCode && !_leaving) _answer.clear();
      if (!next.awaitingCode && next.stage != 'verifying') _holdingCodeField = false;
    });
    final quotaOnly = widget.quotaOnly;
    final shortMode = quotaOnly && (!_quotaRequested || state.action != 'quota');
    final stage = state.stage;
    final connected = state.connected;
    final interrupted =
        const {'connect', 'reconnect', 'manual'}.contains(state.action) &&
        const {'port', 'timeout', 'url'}.contains(state.failure);
    final canRetry = state.failure.isNotEmpty && !state.busy && state.failure != 'auth';
    final retryHere = canRetry && state.action != 'quota';
    final hint = state.message;
    return AppPage.list(
      title: quotaOnly ? 'Лимиты Gemini' : _title,
      children: [
        if (!visible)
          _card([_line('Для Google Antigravity выберите локальный движок DSH Go RU на Android.')])
        else if (quotaOnly)
          _card([
            _line('Google Antigravity на этом устройстве', heading: true),
            if (shortMode)
              _line(
                state.busy
                    ? 'Дождитесь завершения подключения в DSH Go RU.'
                    : 'Проверку выполнит официальный клиент Google. В Jieshuo+ данные не передаются.',
              ),
            if (!shortMode) _line(state.label, announce: true, key: const ValueKey('ag-status')),
            if (!shortMode && hint != null) _line(hint, announce: true),
            if (!shortMode && state.failure == 'auth')
              _line('В настройках откройте «Модели», выберите Google Antigravity и снова подключите аккаунт.'),
            if (shortMode)
              _action(
                'Проверить лимит',
                state.busy ? null : _quota,
                primary: true,
                key: const ValueKey('ag-quota-control'),
              )
            else
              ..._limits(state, reconnect: state.failure == 'auth'),
            if (!shortMode && state.busy && stage != 'cancel') _action('Отмена', _commands.cancel),
          ])
        else ...[
          _card([
            _line('Состояние подключения', heading: true),
            _line(state.label, announce: true, key: const ValueKey('ag-status')),
            if (hint != null) _line(hint, announce: true, key: const ValueKey('ag-result')),
            if (state.browser) ...[
              _line('Войдите в один аккаунт Google. Вернитесь сюда после подтверждения в браузере.'),
              _action('Снова открыть браузер', _commands.reopen),
            ],
            if (state.busy && stage != 'cancel' && stage != 'shortcut') _action('Отмена', _commands.cancel),
            if (!state.busy) ...[
              if (retryHere) _action('Повторить', () => _retry(state), primary: true),
              if (!connected && (!retryHere || state.action == 'status'))
                _action('Подключить Google Antigravity', () => _commands.run('connect'), primary: !retryHere),
              if ((!connected && !(retryHere && state.action == 'status')) ||
                  (state.action == 'disconnect' && state.failure.isNotEmpty))
                _action('Проверить подключение', () => _commands.run('status')),
            ],
          ]),
          if (state.awaitingCode || (_holdingCodeField && stage == 'verifying'))
            _card([
              _line('Вход по коду', heading: true),
              _line('Скопируйте ссылку или код со страницы Google и вставьте в поле. Подходит только текущий вход.'),
              TextField(
                key: const ValueKey('ag-code'),
                controller: _answer,
                readOnly: !state.awaitingCode,
                obscureText: true,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                autofillHints: null,
                keyboardType: TextInputType.visiblePassword,
                inputFormatters: [LengthLimitingTextInputFormatter(8192)],
                textInputAction: TextInputAction.done,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                decoration: const InputDecoration(
                  labelText: 'Вставьте ссылку или код из браузера',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: state.awaitingCode ? (_) => _submit() : null,
              ),
              _action('Вставить из буфера', state.awaitingCode ? _paste : null),
              _action('Авторизоваться', state.awaitingCode ? _submit : null, primary: true),
            ], key: const ValueKey('ag-code-card')),
          if (connected && (!state.busy || state.action == 'quota')) ...[
            _card(_limits(state)),
            _action('Настройки оркестратора', state.busy ? null : () => openAgyOrchestrator(context)),
            _models(),
            _card([
              _line('Доступ с экранным диктором', heading: true),
              _line('Ярлык откроет экран проверки даже после закрытия DSH Go RU. Данные входа останутся в приложении.'),
              _action('Установить ярлык лимитов для Jieshuo+', state.busy ? null : () => _confirm('shortcut')),
            ]),
            _card([
              _line('Управление подключением', heading: true),
              _action('Переподключить аккаунт', state.busy ? null : () => _commands.run('reconnect')),
              _action('Отключить Antigravity', state.busy ? null : () => _confirm('disconnect')),
            ]),
          ],
          if (stage == 'browser' ||
              (!state.busy && (!connected || interrupted) && !(retryHere && state.action == 'manual')))
            _card([
              _line('Если браузер не вернул вас автоматически', heading: true),
              _line('Начните отдельный вход по коду. Скопируйте код из новой вкладки Google и вернитесь сюда.'),
              _action('Войти по коду', _commands.manual),
            ]),
          _card([
            _line('Один аккаунт Google', heading: true),
            _line(
              'При повторном входе выберите тот же аккаунт. Вход и обновление сеанса выполняет официальный клиент Google.',
            ),
            _line(
              connected
                  ? 'В Google передаются сообщения этого чата, вложения и результаты разрешённых действий. Проверьте их перед отправкой.'
                  : 'Приложение подготовит локальный плагин и при необходимости загрузит клиент Google. Если выбрать модель Antigravity, в Google передаются сообщения чата, вложения и результаты разрешённых действий.',
            ),
          ]),
        ],
      ],
    );
  }
}
