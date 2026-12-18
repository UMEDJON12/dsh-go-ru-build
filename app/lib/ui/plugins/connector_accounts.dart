// A connector's account (飞书, Notion, a custom server's OAuth grant ...) as the
// Host lays it out: its status, detail, failure and buttons, all in the Host's
// own words. Shown wherever the account belongs: the connectors page, the
// plugin's sheet, the custom server's page. Signing in works in each, and the
// sign-in page opens in the browser only for an operation this App started.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:url_launcher/url_launcher.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/connection_state.dart' show activeConnectionProvider;
import '../common/app_dialog.dart';
import '../common/brief_notice.dart';
import '../common/fade_in.dart';
import '../common/list_page_row.dart';
import '../common/status_chip.dart';
import '../theme/theme.dart';

/// Connector accounts, live; null when the Host has none to offer.
final connectorAccountsProvider = StreamProvider.autoDispose<List<ConnectorAccount>?>((ref) {
  final client = ref.watch(activeConnectionProvider.select((c) => c.value?.client));
  return client == null ? Stream.value(null) : client.watchConnectorAccounts();
});

/// The account DSH keeps an MCP server's OAuth grant under.
String mcpAccountKey(String server) => 'mcp:$server';

/// Prefer a connector's exact Russian copy, including regional variants.
/// Old hosts sending just the shipped Chinese/English MCP phrases get RU
/// fallbacks; third-party text, account names and operation IDs stay intact.
String connectorDisplayText(Object? json) {
  final localized = json is LocalizedText ? json : LocalizedText.fromJson(json);
  if (localized == null) return '';
  final value = localized.resolve(AppLocale.current.toLanguageTag());
  if (!AppLocale.isRussian || localized.values.keys.any((k) => k.toLowerCase().split(RegExp('[-_]')).first == 'ru')) {
    return value;
  }
  return switch (value.trim()) {
    'Checking connection' || '正在检查连接' => 'Проверка подключения',
    'Not connected' || '未连接' => 'Не подключено',
    'Waiting for you to confirm in the browser' || '等待你在浏览器中确认' => 'Подтвердите вход в браузере',
    'Connecting' || '正在连接' => 'Подключение',
    'Connected' || '已连接' => 'Подключено',
    'Reconnection needed' || '需要重新连接' => 'Требуется повторное подключение',
    'Cannot connect right now' || '暂时无法连接' => 'Сейчас не удаётся подключиться',
    'The authorization has expired. Connect again.' || '授权已过期，请重新连接。' => 'Срок авторизации истёк. Подключитесь снова.',
    'The authorization no longer matches the current settings. Connect again.' ||
    '授权与当前设置不再匹配，请重新连接。' => 'Данные авторизации не подходят для текущих настроек. Подключитесь снова.',
    'The existing authorization is kept. Try again later.' ||
    '已保留现有授权，可以稍后重试。' => 'Данные авторизации сохранены. Повторите попытку позже.',
    'Authorization must be completed in a browser on the computer running DSH.' ||
    '授权需要在运行 DSH 的这台电脑上的浏览器中完成。' => 'Завершите вход в браузере на компьютере, где запущен DSH.',
    'Authorization was not completed. Try again.' || '授权未完成，请重试' => 'Не удалось завершить вход. Повторите попытку.',
    'Connect' || '连接' => 'Подключить',
    'Disconnect' || '断开连接' => 'Отключить',
    'Connect again' || 'Reconnect' || '重新连接' => 'Подключиться снова',
    'Open authorization page' || '打开授权页面' => 'Открыть страницу входа',
    'Sign in' || '登录' => 'Войти',
    'Sign out' || '退出登录' => 'Выйти',
    'Authorize again' || '重新授权' => 'Пройти авторизацию снова',
    'Retry' || '重试' => 'Повторить',
    'Cancel' || '取消' => 'Отмена',
    'Unavailable' || '不可用' => 'Недоступно',
    'Connection failed' || '连接失败' => 'Не удалось подключиться',
    'Request timed out' || '请求超时' => 'Время ожидания ответа истекло',
    _ => value,
  };
}

String _text(Object? json) => connectorDisplayText(json);

/// Operations this App started, by account key. Each one's sign-in page opens
/// once, whichever page started it, and the watch outlives that page until
/// the operation ends.
final connectorAccountOpsProvider = NotifierProvider.autoDispose<ConnectorAccountOps, Map<String, String>>(
  ConnectorAccountOps.new,
);

class ConnectorAccountOps extends Notifier<Map<String, String>> {
  final _opened = <String>{};
  final _seen = <String>{};
  KeepAliveLink? _hold;

  /// Starts not answered yet: they hold the watch too.
  int _starting = 0;

  void _release() {
    if (state.isNotEmpty || _starting > 0) return;
    _hold?.close();
    _hold = null;
  }

  @override
  Map<String, String> build() {
    ref.listen(connectorAccountsProvider, (_, next) => _handOff(next.value));
    ref.onDispose(() => _hold = null);
    return const {};
  }

  void _handOff(List<ConnectorAccount>? accounts) {
    if (accounts == null) return;
    final running = {...state};
    for (final MapEntry(:key, value: id) in state.entries) {
      final account = accounts.where((a) => a.key == key).firstOrNull;
      if (account != null && account.operationId == id) {
        _seen.add(id);
        final uri = Uri.tryParse(account.authorizationUrl ?? '');
        if (uri != null && uri.hasScheme && _opened.add(id)) {
          unawaited(launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false));
        }
      } else if (account == null || account.resultId == id || _seen.contains(id)) {
        // Ended: reported done, or no longer reported after it was.
        running.remove(key);
      }
    }
    if (running.length != state.length) state = running;
    _release();
  }

  /// Starts [operation] on [account]; false (said in a notice) when refused.
  Future<bool> start(ConnectorAccount account, String operation, {ScaffoldMessengerState? messenger}) async {
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null) return false;
    // Watching until the operation ends, whatever page closes meanwhile.
    _hold ??= ref.keepAlive();
    _starting++;
    try {
      final id = await client.startConnectorAccountOperation(account.key, operation);
      _starting--;
      if (ref.mounted) {
        state = {...state, account.key: id};
        // Its sign-in page may already be in the last snapshot.
        _handOff(ref.read(connectorAccountsProvider).value);
      }
      return true;
    } on DshRemoteException catch (e) {
      _starting--;
      messenger?.showBriefNotice(e.message.isEmpty ? appL10n.connectorsFailed : connectorDisplayText(e.message));
    } catch (_) {
      _starting--;
      messenger?.showBriefNotice(appL10n.connectorsFailed);
    }
    if (ref.mounted) _release();
    return false;
  }

  Future<void> cancel(ConnectorAccount account, {ScaffoldMessengerState? messenger}) async {
    final id = account.operationId;
    final client = ref.read(activeConnectionProvider).value?.client;
    if (id == null || client == null) return;
    try {
      await client.cancelConnectorAccountOperation(account.key, id);
    } catch (_) {
      messenger?.showBriefNotice(appL10n.connectorsFailed);
    }
  }
}

/// The card of the accounts [where] picks, titled [title]; nothing when there
/// are none. [onOpen] answers an account's 「打开」 (its plugin's page); without
/// it that button is left out.
class ConnectorAccountSection extends ConsumerWidget {
  const ConnectorAccountSection({
    super.key,
    required this.where,
    this.title,
    this.hint = false,
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 0),
    this.gap = 0,
    this.onOpen,
  });

  final bool Function(ConnectorAccount account) where;
  final String? title;

  /// Show each account's line on where it is shared or authorized.
  final bool hint;
  final EdgeInsetsGeometry margin;

  /// Space under the card.
  final double gap;
  final void Function(ConnectorAccount account)? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Kept alive with the section: it opens the sign-in page.
    ref.watch(connectorAccountOpsProvider);
    final accounts = [...?ref.watch(connectorAccountsProvider).value?.where(where)];
    if (accounts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: ListPageCard(
        title: title,
        margin: margin,
        children: FadeInList.wrap([
          for (final account in accounts)
            ConnectorAccountTile(
              key: ValueKey('account-${account.key}'),
              account: account,
              hint: hint,
              onOpen: onOpen == null ? null : () => onOpen!(account),
            ),
        ]),
      ),
    );
  }
}

StatusTone connectorAccountTone(String phase) => switch (phase) {
  'connected' => StatusTone.ok,
  'connecting' || 'checking' || 'authorizing' || 'waiting-browser' => StatusTone.busy,
  'unavailable' || 'failed' => StatusTone.warn,
  _ => StatusTone.idle,
};

/// The account's status in the Host's words: its tag, else its status line.
String connectorAccountStatus(ConnectorAccount account) => _text(account.display['badge'] ?? account.display['status']);

/// One account: title and status, its detail, failure and notes, and its
/// buttons in their order (with 取消 for a sign-in this App started).
class ConnectorAccountTile extends ConsumerWidget {
  const ConnectorAccountTile({super.key, required this.account, this.hint = false, this.onOpen});

  final ConnectorAccount account;
  final bool hint;
  final VoidCallback? onOpen;

  Future<void> _press(BuildContext context, WidgetRef ref, Map<String, Object?> button) async {
    final command = button['command'];
    if (command is! Map) return;
    final ops = ref.read(connectorAccountOpsProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    switch (command['kind']) {
      case 'open':
        onOpen?.call();
        return;
      case 'cancel':
        Feel.tick();
        await ops.cancel(account, messenger: messenger);
        return;
    }
    final operation = command['operation'];
    if (operation is! String || operation.trim().isEmpty) return;
    final confirm = button['confirm'];
    if (confirm is Map) {
      if (!context.mounted) return;
      final title = _text(confirm['title']);
      final body = _text(confirm['body']);
      final label = _text(confirm['label']);
      final action = _text(button['label']);
      final ok = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title.trim().isEmpty ? action : title),
          content: body.trim().isEmpty ? null : Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(context.l10n.commonCancel)),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(label.trim().isEmpty ? action : label),
            ),
          ],
        ),
      );
      // The tile may be gone (its plugin switched off elsewhere).
      if (ok != true || !context.mounted) return;
    }
    Feel.tick();
    await ops.start(account, operation, messenger: messenger);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final display = account.display;
    final phase = display['phase'] is String ? display['phase'] as String : 'checking';
    final mine =
        account.operationId != null &&
        ref.watch(connectorAccountOpsProvider.select((ops) => ops[account.key])) == account.operationId;
    final status = connectorAccountStatus(account).trim();
    final copyTitle = _text(account.copy['title']);
    final title = copyTitle.isEmpty ? account.key : copyTitle;
    final line = hint ? _text(account.copy['hint']) : '';
    final detail = _text(display['detail']);
    final failure = display['failure'] is Map ? _text((display['failure'] as Map)['text']) : '';
    final notice = _text(account.resultNotice);
    bool usable(Map<String, Object?> button) {
      final command = button['command'];
      if (command is! Map || _text(button['label']).trim().isEmpty) return false;
      return switch (command) {
        {'kind': 'open'} => onOpen != null,
        {'kind': 'cancel'} => account.operationId?.isNotEmpty == true,
        {'operation': final String operation} => operation.trim().isNotEmpty,
        _ => false,
      };
    }

    final buttons = [
      for (final b in display['buttons'] is List ? display['buttons'] as List : const [])
        if (b is Map && usable(b.cast<String, Object?>())) b.cast<String, Object?>(),
    ];
    final notes = [
      for (final n in display['notes'] is List ? display['notes'] as List : const [])
        if (n is Map) n.cast<String, Object?>(),
    ];
    final small = theme.textTheme.bodySmall!;
    Widget subLine(String text, Color color) => Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(text, style: small.copyWith(color: color, height: 1.45)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            header: true,
            excludeSemantics: true,
            label: [title, if (status.isNotEmpty) status].join(', '),
            child: Row(
              children: [
                Expanded(child: Text(title, style: theme.textTheme.bodyLarge)),
                if (status.isNotEmpty)
                  Flexible(
                    child: StatusChip(tone: connectorAccountTone(phase), label: status),
                  ),
              ],
            ),
          ),
          if (line.trim().isNotEmpty && line != status) subLine(line, dsh.textTertiary),
          if (detail.trim().isNotEmpty && detail != line && detail != status) subLine(detail, dsh.textTertiary),
          if (failure.trim().isNotEmpty && failure != detail && failure != status)
            Semantics(liveRegion: true, child: subLine(failure, dsh.warning)),
          if (notice.trim().isNotEmpty && notice != detail && notice != failure && notice != status)
            Semantics(liveRegion: true, child: subLine(notice, dsh.success)),
          for (final note in notes)
            if ((_text(note['text']), note['button']) case (final text, final rawButton))
              if (text.trim().isNotEmpty || (rawButton is Map && usable(rawButton.cast<String, Object?>())))
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      if (text.trim().isNotEmpty)
                        Expanded(
                          child: Text(text, style: small.copyWith(color: dsh.textTertiary, height: 1.45)),
                        ),
                      if (rawButton is Map && usable(rawButton.cast<String, Object?>()))
                        _button(context, ref, rawButton.cast<String, Object?>(), title),
                    ],
                  ),
                ),
          if (buttons.isNotEmpty || mine)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final button in buttons) _button(context, ref, button, title),
                  if (mine && phase != 'connected' && !buttons.any((b) => (b['command'] as Map?)?['kind'] == 'cancel'))
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () => unawaited(
                        ref
                            .read(connectorAccountOpsProvider.notifier)
                            .cancel(account, messenger: ScaffoldMessenger.maybeOf(context)),
                      ),
                      child: Text(l10n.commonCancel, semanticsLabel: '${l10n.commonCancel}, $title'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _button(BuildContext context, WidgetRef ref, Map<String, Object?> button, String title) {
    const padding = EdgeInsets.symmetric(horizontal: 14);
    void press() => unawaited(_press(context, ref, button));
    final action = _text(button['label']);
    final label = Text(action, semanticsLabel: '$action, $title');
    return switch (button['variant']) {
      'primary' => FilledButton.tonal(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
        ),
        onPressed: press,
        child: label,
      ),
      'ghost' => TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
        ),
        onPressed: press,
        child: label,
      ),
      _ => OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
        ),
        onPressed: press,
        child: label,
      ),
    };
  }
}

/// After [packageName]'s plugin is switched on: its account's own prompt to
/// connect, when the account settles disconnected. 连接 starts the account's
/// connect operation, else [onOpen] (the plugin's page). Says nothing when the
/// plugin has no account or it is already connected; stops waiting for one at
/// [until] (the page that asked going away).
Future<void> offerConnectorActivation(
  BuildContext context,
  String packageName, {
  VoidCallback? onOpen,
  Future<void>? until,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  // The sign-in page opens from here, even when no account is on screen.
  final ops = container.listen(connectorAccountOpsProvider, (_, _) {});
  try {
    final account = await _settled(container, packageName, until);
    final copy = account?.copy['activation'];
    if (account == null || account.display['phase'] != 'disconnected' || copy is! Map || !context.mounted) return;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_text(copy['title'])),
        content: Text(_text(copy['body'])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(dialog.l10n.commonLater)),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_text(copy['connect']))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final connect = account.display['connect'];
    if (connect is Map && connect['operation'] is String) {
      Feel.tick();
      await container
          .read(connectorAccountOpsProvider.notifier)
          .start(account, connect['operation'] as String, messenger: ScaffoldMessenger.maybeOf(context));
    } else {
      onOpen?.call();
    }
  } finally {
    ops.close();
  }
}

/// [packageName]'s account once it is past checking; null if it doesn't show
/// up settled in a while, or by [until].
Future<ConnectorAccount?> _settled(ProviderContainer container, String packageName, Future<void>? until) {
  final done = Completer<ConnectorAccount?>();
  until?.whenComplete(() {
    if (!done.isCompleted) done.complete(null);
  });
  final sub = container.listen(connectorAccountsProvider, (_, next) {
    final account = next.value?.where((a) => a.packageName == packageName).firstOrNull;
    final phase = account?.display['phase'];
    if (account != null && phase != 'checking' && phase != 'connecting' && !done.isCompleted) done.complete(account);
  }, fireImmediately: true);
  return done.future.timeout(const Duration(seconds: 20), onTimeout: () => null).whenComplete(sub.close);
}
