import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/notify/notify_channel.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/custom_mcp_state.dart';
import 'package:dsh_app/state/mcp_host_servers_state.dart';
import 'package:dsh_app/state/notify_state.dart' show notifyChannelProvider;
import 'package:dsh_app/ui/plugins/mcp/mcp_server_advanced_page.dart';
import 'package:dsh_app/ui/plugins/mcp/mcp_server_form_page.dart';
import 'package:dsh_app/ui/plugins/connector_accounts.dart';
import 'package:dsh_app/ui/plugins/mcp/mcp_host_server_form_page.dart';
import 'package:dsh_app/ui/plugins/mcp/mcp_import_sheet.dart';
import 'package:dsh_app/ui/settings/notification_settings.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../notify/support.dart' show FakeNotifyChannel;
import '../shell/golden_harness.dart';

class _HyperOs extends FakeNotifyChannel {
  _HyperOs() : super(system: const NotifySystemStatus(attention: false));

  int openedLive = 0;

  @override
  Future<LiveSystemStatus> liveStatus({bool fresh = false}) async =>
      const LiveSystemStatus(native: true, settings: true, focusNeedsEnable: true, vendor: 'xiaomi', sdk: 36);

  @override
  Future<bool> openLiveSettings() async {
    openedLive++;
    return true;
  }
}

class _TestNotificationPending extends FakeNotifyChannel {
  final result = Completer<bool>();
  int requested = 0;

  @override
  Future<bool> tryShow(NotifyPost post, {bool Function()? stillCurrent}) {
    requested++;
    return result.future;
  }
}

class _ImportPreview extends CustomMcpActions {
  _ImportPreview(super.ref);

  @override
  Future<List<McpImportSource>> scan() async => const [
    McpImportSource(
      kind: McpImportSourceKind.codex,
      path: 'config.toml',
      state: 'read',
      servers: [
        McpImportItem(id: 'one', digest: 'd1', name: 'Первая запись', disabled: false),
        McpImportItem(
          id: 'two',
          digest: 'd2',
          name: 'Вторая запись',
          disabled: false,
          blocked: McpImportBlock(kind: 'transport', detail: 'sse'),
        ),
      ],
    ),
  ];
}

void main() {
  final ru = lookupL10n(const Locale('ru'));
  const server = CustomMcpServer(id: 'docs', name: 'Docs', inherited: false, state: 'active');

  setUp(() {
    AppLocale.use(const Locale('ru'));
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  void tallSurface(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1800);
    addTearDown(tester.view.reset);
  }

  PluginConfigEntryDetail row({bool writable = true}) => PluginConfigEntryDetail(
    entryId: 'docs',
    revision: 'r1',
    schema: SchemaNode.fromJson({'type': 'object'}),
    value: const {'startupTimeoutMs': 30000, 'oauth': <String, Object?>{}},
    writable: writable,
  );

  Future<void> pumpAdvanced(
    WidgetTester tester, {
    bool writable = true,
    void Function(List<SettingsOp>)? onWrite,
  }) async {
    tallSurface(tester);
    final McpServerRowApi api = (
      read: (_) async => row(writable: writable),
      write: (_, _, ops) async {
        onWrite?.call(ops);
        return row(writable: writable);
      },
    );
    await tester.pumpWidget(
      goldenApp(
        home: const McpServerAdvancedPage(server: server),
        brightness: Brightness.light,
        overrides: [mcpServerRowApiProvider.overrideWithValue(api)],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Advanced MCP announces each Russian field once, in its visual order', (tester) async {
    await pumpAdvanced(tester);
    final fields = [
      ru.mcpTimeoutToolCall,
      ru.mcpTimeoutStartup,
      ru.mcpTimeoutClose,
      ru.mcpReconnectAttempts,
      ru.mcpReconnectFirst,
      ru.mcpReconnectLongest,
      ru.mcpOAuthRequestTimeout,
      ru.mcpOAuthWait,
    ];
    final nodes = tester.semantics.simulatedAccessibilityTraversal().where((n) => n.flagsCollection.isTextField);
    expect([
      for (final node in nodes)
        for (final label in fields)
          if (node.label.contains(label)) label,
    ], fields);
    final startup = nodes.singleWhere((n) => n.label.contains(ru.mcpTimeoutStartup));
    expect(startup.value, '30');
    expect(ru.mcpTimeoutStartup, matches(RegExp('[А-Яа-я]')));
  });

  testWidgets('read-only MCP options expose state but cannot be activated', (tester) async {
    await pumpAdvanced(tester, writable: false);
    final eager = find.semantics.byLabel(ru.mcpToolLoadingEager).evaluate().single;
    final onDemand = find.semantics.byLabel(ru.mcpToolLoadingOnDemand).evaluate().single;
    expect(eager.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(eager.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
    expect(onDemand.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(find.bySemanticsLabel(ru.mcpAdvancedReadOnly), findsOneWidget);
  });

  testWidgets('MCP validation is announced and decimal comma saves seconds correctly', (tester) async {
    List<SettingsOp>? written;
    await pumpAdvanced(tester, onWrite: (ops) => written = ops);
    final field = find.widgetWithText(TextField, ru.mcpTimeoutToolCall);
    final save = find.byKey(const ValueKey('mcp-advanced-save'));
    await tester.enterText(field, '0');
    await tester.tap(save);
    await tester.pumpAndSettle();
    final error = find.semantics.byLabel(ru.mcpPositiveSeconds).evaluate().single;
    expect(error.flagsCollection.isLiveRegion, isTrue);
    expect(written, isNull);

    await tester.enterText(field, '1,5');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(written?.single.toJson(), {
      'op': 'set',
      'path': ['toolCallTimeoutMs'],
      'value': 1500,
    });
  });

  test('Russian HyperOS island statuses fit six characters without clipping', () {
    final chips = [
      ru.liveFocusChipThinking,
      ru.liveFocusChipWorking,
      ru.liveFocusChipJuggling,
      ru.liveFocusChipSweeping,
      ru.liveFocusChipApproval,
      ru.liveFocusChipQuestion,
      ru.liveFocusChipDone,
      ru.liveFocusChipFailed,
    ];
    expect(chips.toSet(), hasLength(chips.length));
    for (final chip in chips) {
      expect(chip, matches(RegExp(r'^[А-Яа-яЁё]{2,6}$')));
    }
  });

  testWidgets('Russian HyperOS guidance precedes its own actionable shortcut and switch', (tester) async {
    tallSurface(tester);
    final channel = _HyperOs();
    await tester.pumpWidget(
      goldenApp(
        home: const NotificationSettingsPage(),
        brightness: Brightness.light,
        overrides: [
          operatingSystemProvider.overrideWithValue('android'),
          notifyChannelProvider.overrideWithValue(channel),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final actionLabel = '${ru.accessOpenSettings}: ${ru.liveSettingsTitle}';
    final order = tester.semantics.simulatedAccessibilityTraversal().toList();
    final warning = order.indexWhere((n) => n.label.contains(ru.liveFocusBlockedTitle));
    final shortcut = order.singleWhere((n) => n.label == actionLabel);
    final toggle = order.singleWhere(
      (n) => n.label.contains(ru.liveSettingsSwitch) && n.flagsCollection.isToggled.toBoolOrNull() != null,
    );
    expect(warning, greaterThanOrEqualTo(0));
    expect(order.indexOf(shortcut), greaterThan(warning));
    expect(order.indexOf(toggle), greaterThan(order.indexOf(shortcut)));
    expect(toggle.flagsCollection.isToggled.toBoolOrNull(), isTrue);
    expect(toggle.flagsCollection.isEnabled.toBoolOrNull(), isTrue);
    expect(shortcut.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(find.semantics.byLabel(actionLabel));
    await tester.pumpAndSettle();
    expect(channel.openedLive, 1);
    expect(channel.openedSettings, isEmpty);
  });
  testWidgets('Custom MCP fields, numbered header actions and token reveal have distinct Russian names', (
    tester,
  ) async {
    tallSurface(tester);
    await tester.pumpWidget(goldenApp(home: const McpServerFormPage(), brightness: Brightness.light));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.mcpAuthToken));
    await tester.tap(find.text(ru.mcpHeaderAdd));
    await tester.pumpAndSettle();

    final order = tester.semantics.simulatedAccessibilityTraversal().toList();
    SemanticsNode field(String label) =>
        order.singleWhere((n) => n.label.contains(label) && n.flagsCollection.isTextField);
    final token = field(ru.mcpToken);
    final headerName = field(ru.mcpIndexedName(ru.mcpHeaders, 1));
    final headerValue = field(ru.mcpIndexedValue(ru.mcpHeaders, 1));
    expect(token.flagsCollection.isObscured, isTrue);
    expect(order.indexOf(headerName), lessThan(order.indexOf(headerValue)));
    SemanticsNode named(String label) => order.singleWhere((n) => n.label == label);
    final delete = named(ru.mcpIndexedDelete(ru.mcpHeaders, 1));
    expect(delete.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final secret = named(ru.mcpIndexedSecret(ru.mcpHeaders, 1));
    expect(secret.flagsCollection.isToggled.toBoolOrNull(), isFalse);

    final revealLabel = '${ru.engineFieldShow}: ${ru.mcpToken}';
    expect(named(revealLabel).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final reveal = find.semantics.byLabel(revealLabel);
    tester.semantics.tap(reveal);
    await tester.pumpAndSettle();
    final visibleToken = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
      (n) => n.flagsCollection.isTextField && n.label.contains(ru.mcpToken),
    );
    expect(visibleToken.flagsCollection.isObscured, isFalse);
    expect(find.semantics.byLabel('${ru.commonHide}: ${ru.mcpToken}').evaluate(), hasLength(1));
    expect(secret.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final secretLabel = ru.mcpIndexedSecret(ru.mcpHeaders, 1);
    tester.semantics.tap(find.semantics.byLabel(secretLabel));
    await tester.pumpAndSettle();
    final nodes = tester.semantics.simulatedAccessibilityTraversal();
    expect(nodes.singleWhere((n) => n.label == secretLabel).flagsCollection.isToggled.toBoolOrNull(), isTrue);
    expect(
      nodes
          .singleWhere((n) => n.flagsCollection.isTextField && n.label.contains(ru.mcpIndexedValue(ru.mcpHeaders, 1)))
          .flagsCollection
          .isObscured,
      isTrue,
    );
  });

  testWidgets('Read-only host MCP form does not offer fake edit or mode actions', (tester) async {
    tallSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const McpHostServerFormPage(),
        brightness: Brightness.light,
        overrides: [mcpHostWritableProvider.overrideWithValue(false)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(ru.mcpAdvancedReadOnly), findsOneWidget);
    final label = find.semantics.byLabel(ru.mcpTransportHttp).evaluate().single;
    expect(label.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
    expect(label.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    final field = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
      (n) => n.flagsCollection.isTextField && n.label.contains(ru.commonName),
    );
    expect(field.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
  });

  testWidgets('MCP import exposes one named checkbox per preview and announces a blocked reason', (tester) async {
    tallSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        home: const Scaffold(body: SafeArea(child: McpImportSheet())),
        brightness: Brightness.light,
        overrides: [customMcpActionsProvider.overrideWith(_ImportPreview.new)],
      ),
    );
    await tester.pumpAndSettle();
    final first = find.semantics.byLabel('Первая запись');
    final blocked = find.semantics.byLabel('Вторая запись\n${ru.mcpBlockedTransport('sse')}');
    expect(first.evaluate().single.flagsCollection.isChecked, CheckedState.isTrue);
    expect(blocked.evaluate().single.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
    expect(blocked.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    tester.semantics.tap(first);
    await tester.pumpAndSettle();
    expect(first.evaluate().single.flagsCollection.isChecked, CheckedState.isFalse);
    expect(find.text(ru.mcpImportAction(0)), findsOneWidget);
  });

  testWidgets('Test notification has one action and is disabled with Russian status during send', (tester) async {
    tallSurface(tester);
    final channel = _TestNotificationPending();
    await tester.pumpWidget(
      goldenApp(
        home: const NotificationSettingsPage(),
        brightness: Brightness.light,
        overrides: [
          operatingSystemProvider.overrideWithValue('android'),
          notifyChannelProvider.overrideWithValue(channel),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final send = find.semantics.byLabel(ru.pluginsSendTestNotification);
    expect(send.evaluate().single.flagsCollection.isButton, isTrue);
    tester.semantics.tap(send);
    await tester.pump();
    final sending = find.semantics.byLabel(ru.pluginsTestNotificationSending).evaluate().single;
    expect(sending.flagsCollection.isLiveRegion, isTrue);
    expect(sending.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
    expect(sending.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(channel.requested, 1);
    channel.result.complete(true);
    await tester.pumpAndSettle();
    expect(send.evaluate().single.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(find.text(ru.pluginsTestNotificationSent), findsOneWidget);
  });
  testWidgets('Connector status does not repeat and missing or unsupported actions are not focus stops', (
    tester,
  ) async {
    tallSurface(tester);
    const account = ConnectorAccount(
      key: 'test',
      copy: {
        'title': {'ru': 'Моё подключение'},
      },
      display: {
        'badge': 'Not connected',
        'detail': 'Not connected',
        'buttons': [
          {
            'label': ' ',
            'command': {'operation': 'valid'},
          },
          {
            'label': 'Пустая команда',
            'command': {'operation': ''},
          },
          {
            'label': 'Нет страницы',
            'command': {'kind': 'open'},
          },
          {
            'label': 'Connect',
            'command': {'operation': 'connect'},
          },
        ],
      },
    );
    await tester.pumpWidget(
      goldenApp(
        home: const Scaffold(body: ConnectorAccountTile(account: account)),
        brightness: Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    final header = find.semantics.byLabel('Моё подключение, Не подключено').evaluate().single;
    expect(header.flagsCollection.isHeader, isTrue);
    expect(find.semantics.byLabel('Не подключено').evaluate(), isEmpty);
    expect(find.text('Пустая команда'), findsNothing);
    expect(find.text('Нет страницы'), findsNothing);
    final connect = find.semantics.byLabel('Подключить, Моё подключение').evaluate().single;
    expect(connect.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  });
}
