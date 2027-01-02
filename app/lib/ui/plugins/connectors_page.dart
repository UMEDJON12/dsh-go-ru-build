// 连接器与 MCP (DSH 0.3): the official connectors (installed, switched and
// signed in here, official_connectors.dart), other accounts (connector_accounts
// .dart), and the MCP servers the Host runs with how each is doing. Custom
// servers (the profile's own rows) are added, edited, switched, removed and
// imported here; servers in the Host's own settings (where tool loading,
// timeouts, reconnecting and OAuth options are set) likewise.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/connection_state.dart' show activeConnectionProvider;
import '../../state/custom_mcp_state.dart';
import '../../state/mcp_host_servers_state.dart';
import '../../state/plugins_state.dart' show installedPluginsProvider;
import '../common/active_transition.dart';
import '../common/brief_notice.dart';
import '../common/empty_view.dart';
import '../common/fade_in.dart';
import '../common/list_page_row.dart';
import '../common/status_chip.dart';
import '../shell/page_frame.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'connector_accounts.dart';
import 'mcp/custom_mcp_errors.dart';
import 'mcp/mcp_host_server_form_page.dart';
import 'mcp/mcp_import_sheet.dart';
import 'mcp/mcp_json_import.dart';
import 'mcp/mcp_probe.dart';
import 'mcp/mcp_server_form_page.dart';
import 'official_connectors.dart';
import 'plugin_detail_sheet.dart';

export 'connector_accounts.dart' show connectorAccountsProvider, connectorDisplayText;

/// MCP servers the Host manages, live; null when it does not say.
final mcpServersProvider = StreamProvider.autoDispose<List<McpManagedServer>?>((ref) {
  final client = ref.watch(activeConnectionProvider.select((c) => c.value?.client));
  return client == null ? Stream.value(null) : client.watchMcpServers();
}, retry: (_, _) => null);

/// The plugins page's way in, on a link that carries either list. It opens
/// no stream itself: the lists load when the page does.
class ConnectorsEntry extends ConsumerWidget {
  const ConnectorsEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final client = ref.watch(activeConnectionProvider.select((c) => c.value?.client));
    if (client == null ||
        !(client.supportsEndpoint('connectorAccounts/watch') || client.supportsEndpoint('mcpManager/watch'))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListPageCard(
        children: [
          ListPageRow(
            icon: AppIcons.plugin,
            title: l10n.connectorsTitle,
            subtitle: l10n.connectorsEntrySubtitle,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConnectorsPage())),
          ),
        ],
      ),
    );
  }
}

class ConnectorsPage extends ConsumerStatefulWidget {
  const ConnectorsPage({super.key});

  @override
  ConsumerState<ConnectorsPage> createState() => _ConnectorsPageState();
}

class _ConnectorsPageState extends ConsumerState<ConnectorsPage> {
  /// Servers being restarted, probed or switched here.
  final _busy = <String>{};

  /// Switching the Connectors bundle on before a first change.
  bool _enabling = false;

  DshClient? get _client => ref.read(activeConnectionProvider).value?.client;

  /// An account's 「打开」: its plugin's sheet.
  void _openPlugin(ConnectorAccount account) {
    final bundle = ref.read(installedPluginsProvider).value?.where((b) => b.name == account.packageName).firstOrNull;
    if (bundle != null) unawaited(showBundleSheet(context, bundle));
  }

  Future<void> _restart(String name) async {
    final client = _client;
    if (client == null) return;
    setState(() => _busy.add(name));
    await restartMcpServer(context, client, name);
    if (mounted) setState(() => _busy.remove(name));
  }

  Future<void> _probe(String name) async {
    final client = _client;
    if (client == null) return;
    setState(() => _busy.add(name));
    await probeMcpServer(context, client, name);
    if (mounted) setState(() => _busy.remove(name));
  }

  /// The custom server list, with the Connectors bundle switched on first
  /// when it is off; null (said in a notice) when that didn't work.
  Future<CustomMcpServerList?> _ensure() async {
    if (_enabling) return null;
    setState(() => _enabling = true);
    try {
      return await ref.read(customMcpActionsProvider).ensure();
    } catch (error) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showBriefNotice(customMcpErrorText(context.l10n, error));
      return null;
    } finally {
      if (mounted) setState(() => _enabling = false);
    }
  }

  Future<void> _add() async {
    if (await _ensure() == null || !mounted) return;
    await openMcpServerForm(context);
  }

  Future<void> _importJson() async {
    final draft = await showMcpJsonImport(context);
    if (draft == null || !mounted) return;
    await openMcpServerForm(context, initialDraft: draft);
  }

  Future<void> _import() async {
    if (await _ensure() == null || !mounted) return;
    await showMcpImportSheet(context);
  }

  /// A running server's row, opened before the custom list was there.
  Future<void> _editRunning(McpManagedServer server) async {
    final list = await _ensure();
    if (list == null || !mounted) return;
    final row = list.servers.where((row) => row.name == server.name).firstOrNull;
    if (row?.raw == null) {
      ScaffoldMessenger.maybeOf(context)?.showBriefNotice(context.l10n.mcpNotEditable);
      return;
    }
    await openMcpServerForm(context, existing: row);
  }

  Future<void> _switchHost(McpHostServer server, bool on) async {
    Feel.tick();
    setState(() => _busy.add(server.name));
    final refused = await ref.read(mcpHostActionsProvider).setEnabled(server.name, on);
    if (!mounted) return;
    setState(() => _busy.remove(server.name));
    if (refused != null) ScaffoldMessenger.maybeOf(context)?.showBriefNotice(refused);
  }

  Future<void> _switch(CustomMcpServer server, bool on) async {
    Feel.toggle(on);
    setState(() => _busy.add(server.name));
    try {
      await ref.read(customMcpActionsProvider).setEnabled(server.id, on);
    } catch (error) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.showBriefNotice(customMcpErrorText(context.l10n, error));
    } finally {
      if (mounted) setState(() => _busy.remove(server.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final accounts = ref.watch(connectorAccountsProvider);
    final servers = ref.watch(mcpServersProvider);
    final custom = ref.watch(customMcpServersProvider).value;
    final manageable = ref.watch(customMcpManageableProvider);
    final hosted = ref.watch(mcpHostServersProvider);
    final hostWritable = ref.watch(mcpHostWritableProvider);
    final official = ref.watch(connectorsBundleProvider).value != null;
    final accountList = accounts.value ?? const <ConnectorAccount>[];
    final serverList = servers.value ?? const <McpManagedServer>[];
    final rows = custom != null && custom.available ? custom.servers : const <CustomMcpServer>[];
    final running = {for (final server in serverList) server.name: server};
    final hostedList = hosted ?? const <McpHostServer>[];
    // Servers a connector registers have no row of their own.
    final others = [
      for (final server in serverList)
        if (!rows.any((row) => row.name == server.name) && !hostedList.any((h) => h.name == server.name)) server,
    ];
    final empty = accountList.isEmpty && serverList.isEmpty && rows.isEmpty && hostedList.isEmpty;
    return AppPage.list(
      title: l10n.connectorsTitle,
      subtitle: Text(l10n.connectorsHint),
      children: [
        if (empty && (accounts.hasError || servers.hasError))
          EmptyView(
            icon: AppIcons.plugin,
            title: l10n.connectorsFailed,
            actionLabel: l10n.commonRetry,
            onAction: () {
              if (accounts.hasError) ref.invalidate(connectorAccountsProvider);
              if (servers.hasError) ref.invalidate(mcpServersProvider);
            },
          )
        else if (empty && (accounts.isLoading || servers.isLoading))
          Padding(
            padding: const EdgeInsets.all(48),
            child: Center(
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: l10n.pluginsLoading),
              ),
            ),
          )
        else if (accounts.value == null && servers.value == null && !manageable)
          EmptyView(
            icon: AppIcons.plugin,
            title: _client == null ? l10n.commonEngineUnreachable : l10n.remoteWorkspaceErrUnsupported,
          )
        else if (empty && !manageable && !official)
          EmptyView(icon: AppIcons.plugin, title: l10n.connectorsEmpty, message: l10n.connectorsEmptyHint)
        else ...[
          // An official connector's account is on its own row and page.
          ConnectorAccountSection(
            title: l10n.connectorsAccounts,
            where: (account) => !isOfficialConnectorPackage(account.packageName),
            gap: 24,
            onOpen: _openPlugin,
          ),
          if (rows.isNotEmpty || others.isNotEmpty || manageable || hostedList.isNotEmpty || hostWritable) ...[
            ListPageCard(
              title: l10n.connectorsServers,
              children: [
                ...FadeInList.wrap([
                  for (final row in rows)
                    _CustomServerRow(
                      server: row,
                      running: running[row.name],
                      busy: _busy.contains(row.name),
                      onSwitch: (on) => _switch(row, on),
                      onOpen: () => openMcpServerForm(context, existing: row),
                    ),
                  for (final server in hostedList)
                    _HostServerRow(
                      server: server,
                      running: running[server.name],
                      busy: _busy.contains(server.name),
                      onSwitch: hostWritable ? (on) => _switchHost(server, on) : null,
                      onOpen: () => openMcpHostServerForm(context, existing: server),
                    ),
                  for (final server in others)
                    _ServerRow(
                      server: server,
                      busy: _busy.contains(server.name),
                      onRestart: () => _restart(server.name),
                      onProbe: () => _probe(server.name),
                      // Before the custom list is there, any running server may be one.
                      onEdit: manageable && custom == null ? () => _editRunning(server) : null,
                    ),
                ]),
                if (manageable) ...[
                  ListPageRow(
                    icon: AppIcons.add,
                    title: l10n.mcpAddTitle,
                    trailing: _enabling ? const _Spinner() : null,
                    onTap: _enabling ? null : _add,
                  ),
                  ListPageRow(icon: AppIcons.code, title: l10n.mcpJsonImport, onTap: _enabling ? null : _importJson),
                  ListPageRow(icon: AppIcons.download, title: l10n.mcpImport, onTap: _enabling ? null : _import),
                ],
                if (hosted != null && hostWritable)
                  ListPageRow(
                    icon: AppIcons.configure,
                    title: l10n.mcpHostAdd,
                    subtitle: l10n.mcpHostAddHint,
                    onTap: () => openMcpHostServerForm(context),
                  ),
              ],
            ),
            const SizedBox(height: 24),
          ],
          const OfficialConnectorsCard(),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 16,
    child: CircularProgressIndicator(strokeWidth: 1.8, semanticsLabel: context.l10n.pluginsLoading),
  );
}

/// A running server's state in words, with the Host's own words for what
/// went wrong (its reason codes are not for people).
String _runningText(L10n l10n, McpManagedServer server) {
  final state = server.status.state;
  final fields = server.status.fields;
  final problem = [
    fields['lastError'],
    server.authorization?.lastError,
  ].whereType<String>().where((s) => s.isNotEmpty).firstOrNull;
  final tools = fields['toolCount'] is num ? (fields['toolCount'] as num).toInt() : null;
  final label = switch (state) {
    'connected' => tools == null ? l10n.connectorsStateConnected : l10n.connectorsStateTools(tools),
    'connecting' || 'reconnecting' => l10n.connectorsStateConnecting,
    'waiting-authorization' => l10n.connectorsStateAuthorize,
    'waiting-credentials' => l10n.connectorsStateCredentials,
    'failed' => l10n.connectorsStateFailed,
    'disabled' || 'closed' || 'stopped' => l10n.connectorsStateStopped,
    'idle' => AppLocale.inline('未连接', 'Not connected', 'Не подключено'),
    'starting' => l10n.connectorsStateConnecting,
    'stopping' => l10n.commonStopping,
    'removed' => l10n.connectorsRemoved,
    _ => AppLocale.isRussian ? 'Состояние не определено' : state,
  };
  return [
    label,
    if (!server.configured) l10n.connectorsRemoved,
    if (problem != null) connectorDisplayText(problem),
  ].join(' · ');
}

StatusTone _runningTone(McpManagedServer server) => switch (server.status.state) {
  'connected' => StatusTone.ok,
  'connecting' || 'reconnecting' => StatusTone.busy,
  'failed' => StatusTone.error,
  'waiting-authorization' || 'waiting-credentials' => StatusTone.warn,
  _ => StatusTone.idle,
};

Widget _dot(StatusTone tone) => SizedBox.square(
  dimension: 20,
  child: Center(child: AnimatedStatusDot(tone: tone)),
);

Widget _rowSpinner(String label) => Padding(
  key: const ValueKey('busy'),
  padding: const EdgeInsets.all(12),
  child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 1.8, semanticsLabel: label)),
);

/// A running server no row of the profile holds (a connector's), or any
/// running server before the custom list is there: a status dot, its state
/// in words with any reason, and test / restart (/ edit) behind a menu.
class _ServerRow extends StatelessWidget {
  const _ServerRow({
    required this.server,
    required this.busy,
    required this.onRestart,
    required this.onProbe,
    this.onEdit,
  });

  final McpManagedServer server;
  final bool busy;
  final VoidCallback onRestart;
  final VoidCallback onProbe;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dsh = DshColors.of(context);
    final tone = _runningTone(server);
    return ListPageRow(
      leading: _dot(tone),
      title: server.name,
      subtitle: _runningText(l10n, server),
      subtitleColor: tone == StatusTone.error || tone == StatusTone.warn ? dsh.warning : null,
      subtitleMaxLines: 2,
      trailing: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.quick),
        layoutBuilder: ActiveTransition.stack,
        child: busy
            ? _rowSpinner('${l10n.pluginsLoading}: ${server.name}')
            : _ServerActions(
                key: const ValueKey('menu'),
                label: AppLocale.isRussian ? '${l10n.connectorsActions}, ${server.name}' : l10n.connectorsActions,
                onProbe: onProbe,
                onRestart: onRestart,
                onEdit: onEdit,
              ),
      ),
    );
  }
}

/// PopupMenuButton owns a separate semantics boundary internally. Expose the
/// named action on the fixed-size parent and reuse the same anchored menu
/// for Android accessibility clicks, touch and keyboard input.
class _ServerActions extends StatefulWidget {
  const _ServerActions({super.key, required this.label, required this.onProbe, required this.onRestart, this.onEdit});
  final String label;
  final VoidCallback onProbe, onRestart;
  final VoidCallback? onEdit;
  @override
  State<_ServerActions> createState() => _ServerActionsState();
}

class _ServerActionsState extends State<_ServerActions> {
  final _menu = GlobalKey<PopupMenuButtonState<VoidCallback>>();
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      container: true,
      label: widget.label,
      button: true,
      excludeSemantics: true,
      onTap: () => _menu.currentState?.showButtonMenu(),
      child: SizedBox.square(
        dimension: 48,
        child: PopupMenuButton<VoidCallback>(
          key: _menu,
          tooltip: widget.label,
          icon: Icon(AppIcons.more, size: 18, color: DshColors.of(context).textTertiary),
          onSelected: (run) => run(),
          itemBuilder: (_) => [
            PopupMenuItem(value: widget.onProbe, child: Text(l10n.connectorsProbe)),
            PopupMenuItem(value: widget.onRestart, child: Text(l10n.connectorsRestart)),
            if (widget.onEdit case final edit?) PopupMenuItem(value: edit, child: Text(l10n.commonEdit)),
          ],
        ),
      ),
    );
  }
}

/// A row of the profile: its state (how it runs while it is on), what it
/// reaches, and its switch. Opens its page unless the form can't read it.
class _CustomServerRow extends StatelessWidget {
  const _CustomServerRow({
    required this.server,
    required this.running,
    required this.busy,
    required this.onSwitch,
    required this.onOpen,
  });

  final CustomMcpServer server;
  final McpManagedServer? running;
  final bool busy;
  final ValueChanged<bool> onSwitch;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dsh = DshColors.of(context);
    final raw = server.raw;
    final running = this.running;
    final (tone, state) = switch (server.state) {
      'off' => (StatusTone.idle, l10n.mcpOff),
      'failed' => (StatusTone.error, [l10n.connectorsStateFailed, ?server.error].join(' · ')),
      _ when running != null => (_runningTone(running), _runningText(l10n, running)),
      _ => (StatusTone.busy, l10n.connectorsStateConnecting),
    };
    final target = switch (raw) {
      null => l10n.mcpUnrecognized,
      {'transport': 'stdio', 'command': final String command} => command,
      {'url': final String url} => Uri.tryParse(url)?.host ?? url,
      _ => null,
    };
    return ListPageRow(
      leading: _dot(tone),
      title: server.name,
      subtitle: [state, if (target != null && target.trim().isNotEmpty) target].join(' · '),
      subtitleColor: tone == StatusTone.error || tone == StatusTone.warn ? dsh.warning : null,
      subtitleMaxLines: 2,
      onTap: raw == null ? null : onOpen,
      trailing: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.quick),
        layoutBuilder: ActiveTransition.stack,
        child: busy
            ? _rowSpinner('${l10n.pluginsLoading}: ${server.name}')
            : _ServerSwitch(
                label: '${l10n.commonEnable}: ${server.name}',
                value: server.state != 'off',
                onChanged: raw == null ? null : onSwitch,
              ),
      ),
    );
  }
}

/// A server in the Host's settings: its state while it is on, what it
/// reaches, and its switch. Opens its page (with the options only these have).
class _HostServerRow extends StatelessWidget {
  const _HostServerRow({
    required this.server,
    required this.running,
    required this.busy,
    required this.onSwitch,
    required this.onOpen,
  });

  final McpHostServer server;
  final McpManagedServer? running;
  final bool busy;
  final ValueChanged<bool>? onSwitch;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final dsh = DshColors.of(context);
    final running = this.running;
    final (tone, state) = switch (running) {
      _ when !server.enabled => (StatusTone.idle, l10n.mcpOff),
      final running? => (_runningTone(running), _runningText(l10n, running)),
      null => (StatusTone.busy, l10n.connectorsStateConnecting),
    };
    final target = switch (server.entry) {
      {'transport': 'stdio', 'command': final String command} => command,
      {'url': final String url} => Uri.tryParse(url)?.host ?? url,
      _ => null,
    };
    return ListPageRow(
      key: ValueKey('mcp-host-${server.name}'),
      leading: _dot(tone),
      title: server.name,
      subtitle: [state, if (target != null && target.trim().isNotEmpty) target].join(' · '),
      subtitleColor: tone == StatusTone.error || tone == StatusTone.warn ? dsh.warning : null,
      subtitleMaxLines: 2,
      onTap: onOpen,
      trailing: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.quick),
        layoutBuilder: ActiveTransition.stack,
        child: busy
            ? _rowSpinner('${l10n.pluginsLoading}: ${server.name}')
            : _ServerSwitch(label: '${l10n.commonEnable}: ${server.name}', value: server.enabled, onChanged: onSwitch),
      ),
    );
  }
}

/// Keep the server detail link and its independent switch separate in the accessibility tree.
class _ServerSwitch extends StatelessWidget {
  const _ServerSwitch({required this.label, required this.value, this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    excludeSemantics: true,
    label: label,
    toggled: value,
    enabled: onChanged != null,
    onTap: onChanged == null ? null : () => onChanged!(!value),
    child: Switch.adaptive(key: const ValueKey('switch'), value: value, onChanged: onChanged),
  );
}
