import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_app/state/unified_drawer_filter.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/shell/drawer/unified_session_list.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../support/unified_drawer_metadata.dart';
import '../shell/golden_harness.dart';
import '../state/read_list_refresh_test.dart' show SwitchConnection, switchConnectionProvider;
import '../workspace/support.dart';

const _ssh = HostRef.ssh('example');
const _relay = HostRef.relay('example');
const _dsh = UnifiedChatKey(HostRef.local, null, 'same');
const _codex = UnifiedChatKey(HostRef.local, 'codex', 'same');
const _agy = UnifiedChatKey(HostRef.local, 'acp:agy', 'same');
final _at = DateTime(2026, 12, 17, 11);

class _Carrier extends FakeWorkspaceHost {
  _Carrier(this.name) {
    seedSession('same', 'DSH $name', _at);
    pinned = ['same'];
  }

  final String name;
  final requests = <String>[];
  final addedSessions = <String, List<Map<String, Object?>>>{};
  Completer<void>? holdCodex;
  bool failAgy = false;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    if (endpoint != agentBackendsCallEndpoint) return super.call(endpoint, args, timeout: timeout);
    final request = args['request']! as Map<String, Object?>;
    if (request['op'] == 'list') {
      return RpcOk({
        'ok': true,
        'result': {
          'backends': [
            {'id': 'codex', 'label': 'Codex', 'installed': true},
            {'id': 'acp:agy', 'label': 'Google Antigravity', 'installed': true, 'acp': true},
          ],
          'live': [],
        },
      });
    }
    if (request['op'] == 'sessions') {
      final engine = request['backend']! as String;
      requests.add(engine);
      if (engine == 'codex') await holdCodex?.future;
      if (engine == 'acp:agy' && failAgy) {
        return const RpcOk({
          'ok': false,
          'error': {'code': 'fixture-not-ready'},
        });
      }
      return RpcOk({
        'ok': true,
        'result': {
          'sessions': [
            {
              'id': 'same',
              'title': engine == 'codex' ? 'Codex $name' : 'Antigravity $name',
              'cwd': '/root/workspace',
              'updatedAt': _at.add(Duration(hours: engine == 'codex' ? 2 : 1)).millisecondsSinceEpoch,
            },
            ...?addedSessions[engine],
          ],
        },
      });
    }
    throw StateError('Unexpected synthetic agent operation: ${request['op']}');
  }
}

class _FailedFilterStore extends InMemorySharedPreferencesStore {
  _FailedFilterStore() : super.empty();

  @override
  Future<bool> setValue(String type, String key, Object value) =>
      key.contains('unified_drawer_all') ? Future.value(false) : super.setValue(type, key, value);
}

class _FixtureIdentity extends Notifier<ReadListIdentity?> {
  @override
  ReadListIdentity? build() => null;
  void set(ReadListIdentity identity) => state = identity;
}

final _fixtureIdentity = NotifierProvider<_FixtureIdentity, ReadListIdentity?>(_FixtureIdentity.new);

class _Agent extends AgentChatController {
  final List<(HostRef, String, String, String)> opened;
  _Agent(this.opened);
  final newEngines = <String>[];

  @override
  Future<void> newChat() async {
    newEngines.add(state.backendId);
    state = AgentChatView(backendId: state.backendId);
  }

  void exposeNewSession(String id, String title) {
    state = AgentChatView(backendId: state.backendId, saved: (sessionId: id, cwd: '/root/workspace', title: title));
  }

  @override
  AgentChatView build() => AgentChatView(backendId: ref.watch(activeAgentBackendProvider) ?? '');

  @override
  Future<void> resume(AgentSessionSummary summary, {bool prepared = false, bool attachOnly = false}) async {
    opened.add((ref.read(activeHostProvider), state.backendId, summary.id, summary.title));
    state = AgentChatView(
      backendId: state.backendId,
      saved: (sessionId: summary.id, cwd: summary.cwd, title: summary.title),
    );
  }
}

Future<HostConnection> _connect(_Carrier carrier, HostRef host) async {
  final client = DshClient.withCarrier(carrier);
  addTearDown(client.close);
  return HostConnection(client: client, kind: host.kind, hostId: host.id, isLocal: host.isLocal);
}

Iterable<SemanticsNode> _nodes(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal();
SemanticsNode _node(WidgetTester tester, bool Function(String) matches) =>
    _nodes(tester).singleWhere((node) => matches(node.label));
void _activate(SemanticsNode node) {
  expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue, reason: node.label);
  node.owner!.performAction(node.id, ui.SemanticsAction.tap);
}

List<String> _rendered(WidgetTester tester) =>
    tester.widgetList<UnifiedSessionTile>(find.byType(UnifiedSessionTile)).map((tile) => tile.row.title).toList();

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Carrier carrier,
  HostConnection connection,
  List<(HostRef, String, String, String)> opened,
) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(
      brightness: Brightness.light,
      overrides: [
        ...workspaceOverrides(carrier, current: 'same', prefs: const WorkspacePrefs(loaded: true)).skip(1),
        switchConnectionProvider.overrideWith(() => SwitchConnection(connection)),
        activeConnectionProvider.overrideWith((ref) => ref.watch(switchConnectionProvider)),
        agentChatProvider.overrideWith(() => _Agent(opened)),
        unifiedChatMetadataWriteQueueProvider.overrideWithValue(UnifiedChatMetadataWriteQueue()),
        readListIdentityProvider.overrideWith((ref) => ref.watch(_fixtureIdentity)),
      ],
      home: Scaffold(
        body: SessionsDrawer(onClose: () {}, onOpen: (_) {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(SessionsDrawer)));
}

void main() {
  setUp(mockUnifiedDrawerMetadata);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('rapid selections persist last intent and are isolated by host kind and ID', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(unifiedDrawerFilterProvider.future);
    final host = container.read(activeHostProvider.notifier);
    final filter = container.read(unifiedDrawerFilterProvider.notifier);
    final writes = [filter.select(true), filter.select(false)];
    host.select(_ssh);
    await container.read(unifiedDrawerFilterProvider.future);
    writes.add(filter.select(true));
    host.select(_relay);
    await container.read(unifiedDrawerFilterProvider.future);
    expect(container.read(unifiedDrawerFilterProvider).value, isFalse);
    await Future.wait(writes);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('unified_drawer_all.local.local'), isFalse);
    expect(prefs.getBool('unified_drawer_all.ssh.example'), isTrue);
    expect(prefs.getBool('unified_drawer_all.relay.example'), isNull);
    expect(container.read(unifiedDrawerFilterProvider).value, isFalse);
  });

  test('failed preference write visibly propagates and keeps the last confirmed filter', () async {
    final previous = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _FailedFilterStore();
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(unifiedDrawerFilterProvider.future);
    final filter = container.read(unifiedDrawerFilterProvider.notifier);
    final failed = filter.select(true);
    expect(container.read(unifiedDrawerFilterProvider).value, isTrue);
    await expectLater(failed, throwsStateError);
    expect(container.read(unifiedDrawerFilterProvider).value, isFalse);
  });

  test('sort uses pin time then honest activity, with deterministic same-ID and same-time ties', () {
    UnifiedDrawerRow row(UnifiedChatKey key, {bool pin = false, int? pinTime, int? activity}) => UnifiedDrawerRow(
      key: key,
      title: 'same',
      engine: unifiedDrawerEngineLabel(key.agentEngine),
      at: activity == null ? null : _at.add(Duration(seconds: activity)),
      pinned: pin,
      pinnedAt: pinTime == null ? null : _at.add(Duration(seconds: pinTime)),
    );

    final ssh = UnifiedChatKey(_ssh, null, 'same');
    final relay = UnifiedChatKey(_relay, null, 'same');
    final rows = [
      row(_dsh, pin: true, pinTime: 1, activity: 999),
      row(_agy, pin: true, pinTime: 2),
      row(ssh, activity: 6),
      row(relay, activity: 6),
      row(_codex),
    ];
    expect(sortUnifiedDrawerRows(rows).map((r) => r.key), [_agy, _dsh, ssh, relay, _codex]);
    expect(sortUnifiedDrawerRows(rows.reversed).map((r) => r.key), [_agy, _dsh, ssh, relay, _codex]);
  });

  testWidgets('All preserves active chat, separates three equal IDs, speaks engine and routes each exact row', (
    tester,
  ) async {
    final carrier = _Carrier('телефон');
    final opened = <(HostRef, String, String, String)>[];
    final container = await _mount(tester, carrier, await _connect(carrier, HostRef.local), opened);

    // The global All node is distinct from the ordinary DSH status filter.
    _activate(_node(tester, (label) => label == appL10n.unifiedSessionsHistory));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), 'same');
    expect(opened, isEmpty);
    expect(carrier.requests.toSet(), {'codex', 'acp:agy'});
    expect(_rendered(tester), ['DSH телефон', 'Codex телефон', 'Antigravity телефон']);

    final labels = _nodes(tester).map((node) => node.label).toList();
    expect(
      labels.indexOf(appL10n.unifiedSessionsPinned),
      lessThan(labels.indexWhere((s) => s.startsWith('DSH телефон,'))),
    );
    for (final (title, engine) in [
      ('DSH телефон', 'DSH'),
      ('Codex телефон', 'Codex'),
      ('Antigravity телефон', 'Google Antigravity'),
    ]) {
      final row = _node(tester, (label) => label.startsWith('$title,'));
      expect(row.label, contains(engine));
      expect(row.label, contains(RegExp(r'\d')));
      expect(row.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
      expect(labels.where((label) => label == appL10n.unifiedSessionsMoreActions(title)), hasLength(1));
      expect(labels.where((label) => label == title), isEmpty);
    }

    for (final (title, key, engine) in [('Codex телефон', _codex, 'codex'), ('Antigravity телефон', _agy, 'acp:agy')]) {
      _activate(_node(tester, (label) => label == appL10n.unifiedSessionsMoreActions(title)));
      await tester.pumpAndSettle();
      _activate(_node(tester, (label) => label == appL10n.commonPin));
      await tester.pumpAndSettle();
      expect(container.read(unifiedChatMetadataProvider).value?[key]?.isPinned, isTrue);
      _activate(_node(tester, (label) => label.startsWith('$title,')));
      await tester.pumpAndSettle();
      expect(container.read(activeAgentBackendProvider), engine);
      expect(opened.last, (HostRef.local, engine, 'same', title));
      expect(container.read(unifiedDrawerFilterProvider).value, isTrue);

      _activate(_node(tester, (label) => label == appL10n.unifiedSessionsMoreActions(title)));
      await tester.pumpAndSettle();
      _activate(_node(tester, (label) => label == appL10n.commonRename));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '$title: новое имя');
      await tester.tap(find.text(appL10n.commonSave));
      await tester.pumpAndSettle();
      expect(container.read(unifiedChatMetadataProvider).value?[key]?.customTitle, '$title: новое имя');
      _activate(_node(tester, (label) => label == appL10n.unifiedSessionsMoreActions('$title: новое имя')));
      await tester.pumpAndSettle();
      _activate(_node(tester, (label) => label == appL10n.shellUnpin));
      await tester.pumpAndSettle();
      expect(container.read(unifiedChatMetadataProvider).value?[key]?.isPinned, isFalse);
    }
    _activate(_node(tester, (label) => label.startsWith('DSH телефон,')));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), 'same');
    expect(container.read(unifiedChatMetadataProvider).value?[_dsh]?.isPinned, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('actual phone sidebar shares its rows and long-press actions in DSH, Codex, Antigravity and All', (
    tester,
  ) async {
    final carrier = _Carrier('телефон');
    final opened = <(HostRef, String, String, String)>[];
    final container = await _mount(tester, carrier, await _connect(carrier, HostRef.local), opened);
    const dsh = 'DSH телефон';
    const codex = 'Codex телефон';
    const agy = 'Antigravity телефон';
    final all = appL10n.unifiedSessionsHistory;
    final labels = ['DSH', 'Codex', 'Google Antigravity', all];
    Future<void> category(String label) async {
      final node = _node(tester, (s) => s == label);
      if (node.getSemanticsData().hasAction(ui.SemanticsAction.tap)) {
        _activate(node);
        await tester.pumpAndSettle();
      }
    }

    Future<void> button(String title) async {
      _activate(_node(tester, (s) => s == appL10n.unifiedSessionsMoreActions(title)));
      await tester.pumpAndSettle();
    }

    Future<void> rename(String title) async {
      _activate(_node(tester, (s) => s == appL10n.commonRename));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), title);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, title);
      await tester.tap(find.text(appL10n.commonSave));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }

    void sameRows(Iterable<String> titles) {
      expect(_rendered(tester), unorderedEquals(titles));
      final keys = tester
          .widgetList<UnifiedSessionTile>(find.byType(UnifiedSessionTile))
          .map((w) => w.row.key)
          .toList();
      expect(keys.toSet(), hasLength(keys.length));
    }

    final initialRequests = carrier.requests.length;
    for (final label in labels) {
      await category(label);
      sameRows([dsh, codex, agy]);
      expect(container.read(activeAgentBackendProvider), isNull);
      expect(container.read(currentSessionProvider), 'same');
    }
    // Category changes don't initiate a new list read or change a conversation.
    expect(carrier.requests.length, initialRequests);
    expect(opened, isEmpty);

    await category('DSH');
    await button(dsh);
    expect(find.text(appL10n.commonShare), findsOneWidget);
    expect(find.text(appL10n.shellMultiSelect), findsOneWidget);
    expect(find.text(appL10n.shellArchive), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    _activate(_node(tester, (s) => s == appL10n.shellChatList));
    await tester.pumpAndSettle();
    _activate(_node(tester, (s) => s == appL10n.unifiedSessionsOrganizer));
    await tester.pumpAndSettle();
    expect(_rendered(tester), isEmpty, reason: 'organizer is distinct from a history category');
    expect(find.text(dsh), findsOneWidget);
    _activate(_node(tester, (s) => s == appL10n.unifiedSessionsReturn));
    await tester.pumpAndSettle();
    sameRows([dsh, codex, agy]);

    await category('Codex');
    expect(container.read(drawerEngineCategoryProvider)[HostRef.local]?.backend, 'codex');
    await tester.longPress(find.text(codex));
    await tester.pumpAndSettle();
    await rename('Codex renamed');
    await tester.pump();
    expect(container.read(unifiedChatMetadataProvider).value?[_codex]?.customTitle, 'Codex renamed');

    await category('Google Antigravity');
    final agyRow = _node(tester, (s) => s.startsWith('$agy,'));
    expect(agyRow.getSemanticsData().hasAction(ui.SemanticsAction.longPress), isTrue);
    agyRow.owner!.performAction(agyRow.id, ui.SemanticsAction.longPress);
    await tester.pumpAndSettle();
    await rename('Antigravity renamed');

    await button('Codex renamed');
    _activate(_node(tester, (s) => s == appL10n.commonPin));
    await tester.pumpAndSettle();
    expect(container.read(unifiedChatMetadataProvider).value?[_codex]?.isPinned, isTrue);

    for (final label in labels) {
      await category(label);
      sameRows([dsh, 'Codex renamed', 'Antigravity renamed']);
      expect(_rendered(tester).take(2), unorderedEquals([dsh, 'Codex renamed']));
      expect(container.read(activeAgentBackendProvider), isNull);
      expect(_nodes(tester).where((n) => n.label == appL10n.unifiedSessionsMoreActions('Codex renamed')), hasLength(1));
    }
    await category('DSH');
    await button('Codex renamed');
    _activate(_node(tester, (s) => s == appL10n.shellUnpin));
    await tester.pumpAndSettle();
    await tester.pump();
    expect(container.read(unifiedChatMetadataProvider).value?[_codex]?.isPinned, isFalse);

    // Open the real ACP identity from the Codex category. Equal IDs do not alias.
    await category('Codex');
    _activate(_node(tester, (s) => s.startsWith('Antigravity renamed,')));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), 'acp:agy');
    expect(opened.last, (HostRef.local, 'acp:agy', 'same', agy));
    await category('DSH');
    expect(container.read(activeAgentBackendProvider), 'acp:agy');

    // Tapping the explicit New Chat uses the chosen ready category, not a
    // hidden switch when the user was only browsing. A real ID refreshes it.
    await category('Codex');
    expect(container.read(activeAgentBackendProvider), 'acp:agy');
    _activate(_node(tester, (s) => s == appL10n.commonNewChat));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), 'codex');
    final agent = container.read(agentChatProvider.notifier) as _Agent;
    expect(agent.newEngines, ['codex']);
    carrier.addedSessions['codex'] = [
      {
        'id': 'created',
        'title': 'Новый Codex',
        'cwd': '/root/workspace',
        'updatedAt': _at.add(const Duration(days: 1)).millisecondsSinceEpoch,
      },
      // Duplicate in the catalogue must not introduce another accessibility node.
      {
        'id': 'created',
        'title': 'Новый Codex',
        'cwd': '/root/workspace',
        'updatedAt': _at.add(const Duration(days: 1)).millisecondsSinceEpoch,
      },
    ];
    agent.exposeNewSession('created', 'Новый Codex');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    for (final label in labels) {
      await category(label);
      sameRows([dsh, 'Codex renamed', 'Antigravity renamed', 'Новый Codex']);
      expect(container.read(activeAgentBackendProvider), 'codex');
    }
    await category('Google Antigravity');
    _activate(_node(tester, (s) => s.startsWith('$dsh,')));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), 'same');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('paired computer opens its exact Codex chat and has no offline fallback', (tester) async {
    const computer = HostRef.computer('fixture-pair-key-hash');
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: computer.encode()});
    final carrier = _Carrier('ПК');
    final opened = <(HostRef, String, String, String)>[];
    final container = await _mount(tester, carrier, await _connect(carrier, computer), opened);
    _activate(_node(tester, (label) => label == appL10n.unifiedSessionsHistory));
    await tester.pumpAndSettle();
    _activate(_node(tester, (label) => label.startsWith('Codex ПК,')));
    await tester.pumpAndSettle();
    expect(opened, [(computer, 'codex', 'same', 'Codex ПК')]);
    expect(container.read(readListIdentityProvider), isNull);
    container.read(switchConnectionProvider.notifier).set(null);
    await tester.pumpAndSettle();
    expect(_rendered(tester), isNot(contains('Codex ПК')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Retry reloads the missing engine without dropping available rows', (tester) async {
    const host = HostRef.ssh('retry');
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: host.encode()});
    final carrier = _Carrier('retry')..failAgy = true;
    await _mount(tester, carrier, await _connect(carrier, host), []);
    _activate(_node(tester, (label) => label == appL10n.unifiedSessionsHistory));
    await tester.pumpAndSettle();
    expect(_rendered(tester), contains('Codex retry'));
    expect(find.text(appL10n.unifiedSessionsLoadFailed), findsOneWidget);
    expect(carrier.requests.where((engine) => engine == 'acp:agy'), hasLength(1));

    carrier.failAgy = false;
    await tester.tap(find.text(appL10n.commonRetry).last);
    await tester.pumpAndSettle();
    expect(carrier.requests.where((engine) => engine == 'acp:agy'), hasLength(2));
    expect(_rendered(tester), contains('Antigravity retry'));
    expect(find.text(appL10n.unifiedSessionsLoadFailed), findsNothing);
  });

  testWidgets('offline remote cache is available only for a matching verified account', (tester) async {
    const host = HostRef.ssh('cache-proof');
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: host.encode()});
    final carrier = _Carrier('cache-proof');
    final container = await _mount(tester, carrier, await _connect(carrier, host), []);
    final identity = container.read(_fixtureIdentity.notifier)..set(ReadListIdentity.of(['fake-account-A']));
    _activate(_node(tester, (label) => label == appL10n.unifiedSessionsHistory));
    await tester.pumpAndSettle();
    expect(_rendered(tester), contains('Antigravity cache-proof'));

    container.read(switchConnectionProvider.notifier).set(null);
    await tester.pumpAndSettle();
    expect(_rendered(tester), contains('Antigravity cache-proof'));

    identity.set(ReadListIdentity.of(['fake-account-B']));
    await tester.pumpAndSettle();
    expect(_rendered(tester), isNot(contains('Antigravity cache-proof')));
  });

  testWidgets('same SSH and relay IDs are independent, late previous host list does not enter offline view', (
    tester,
  ) async {
    const source = HostRef.ssh('held-source');
    SharedPreferences.setMockInitialValues({ActiveHostController.prefsKey: source.encode()});
    final carrier = _Carrier('A')..holdCodex = Completer<void>();
    addTearDown(() {
      if (!carrier.holdCodex!.isCompleted) carrier.holdCodex!.complete();
    });
    final opened = <(HostRef, String, String, String)>[];
    final container = await _mount(tester, carrier, await _connect(carrier, source), opened);
    await tester.tap(find.text(appL10n.stateDrawerAll).first);
    await tester.pumpAndSettle();
    expect(carrier.requests, contains('codex'));
    expect(_rendered(tester), contains('Antigravity A'));

    // Keep the previous client in the connection slot as can happen during a
    // host transition. The live-connection provider rejects that client.
    container.read(activeHostProvider.notifier).select(_ssh);
    await tester.pumpAndSettle();
    expect(container.read(unifiedDrawerFilterProvider).value, isFalse);
    await container.read(unifiedDrawerFilterProvider.notifier).select(true);
    await tester.pumpAndSettle();
    carrier.holdCodex!.complete();
    await tester.pumpAndSettle();
    expect(_rendered(tester), isNot(contains('Codex A')));
    expect(_rendered(tester), isNot(contains('Antigravity A')));
    expect(opened, isEmpty);

    container.read(activeHostProvider.notifier).select(_relay);
    await tester.pumpAndSettle();
    expect(container.read(unifiedDrawerFilterProvider).value, isFalse);
    container.read(activeHostProvider.notifier).select(_ssh);
    await tester.pumpAndSettle();
    expect(container.read(unifiedDrawerFilterProvider).value, isTrue);
    expect(tester.takeException(), isNull);
  });
}
