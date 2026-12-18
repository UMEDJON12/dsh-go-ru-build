import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_transcript_cache.dart';
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/draft_store.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/models_state.dart';
import 'package:dsh_app/state/logical_conversation.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/read_list_cache.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/unified_agent_backends.dart';
import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/chat/agent/agent_model_sheet.dart';
import 'package:dsh_app/ui/chat/agent/agent_switch_sheet.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/reader_regression_test.dart' show activate, nodes;
import '../chat/support/harness.dart' show FakeChatController, testTheme, testCatalog, usePhoneView;

const _originId = 'original-dsh';
const _originFolder = '/workspace/original';
const _destinationId = 'new-agent';
const _prompt = 'Видимый безопасный запрос';

class _CurrentSession extends CurrentSessionController {
  _CurrentSession(this.initial);
  final String? initial;
  @override
  String? build() => initial;
}

class _Sessions extends SessionsController {
  @override
  Future<List<SessionSummary>> build() async => [
    SessionSummary(
      sessionId: _originId,
      updatedAt: DateTime.utc(2026),
      running: false,
      blank: false,
      agentAvailable: true,
      cwd: _originFolder,
    ),
  ];
  @override
  Future<void> refresh() async {}
}

class _Workspaces extends WorkspacesController {
  @override
  WorkspacesState build() => const WorkspacesState(pinnedSessionIds: [_originId]);
}

class _Host extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
  void move(HostRef host) => state = host;
}

class _EmptyCache extends AgentTranscriptCache {
  @override
  List<AgentEvent>? peek(String host, String key) => null;
  @override
  Future<List<AgentEvent>?> read(String host, String key) async => null;
  @override
  void write(String host, String key, List<AgentEvent> events) {}
  @override
  Future<void> flush() async {}
}

class _NoHttp extends Fake implements HttpClient {}

class _Connection extends DshConnection {
  _Connection(this.fixture) : super(Uri.parse('http://127.0.0.1:9'), httpClient: _NoHttp());
  final _Fixture fixture;
  @override
  Future<WebSocket> connectWebSocket(String path, {Duration? timeout}) async => _Peer(fixture);
}

typedef _CopyRequest = ({
  UnifiedChatKey source,
  UnifiedChatKey target,
  String fallbackTitle,
  bool includePin,
  bool fallbackPinned,
});

/// Storage persistence is exercised by unified_chat_metadata_test.dart. Mock
/// only this interop boundary so successive WidgetTester fake-clock zones
/// cannot retain the real SharedPreferences writer's global queue.
class _Metadata extends UnifiedChatMetadataController {
  _Metadata(this.copies);
  final List<_CopyRequest> copies;
  @override
  Future<Map<UnifiedChatKey, UnifiedChatMetadata>> build() async => const {};

  @override
  Future<void> copyForHandoff(
    UnifiedChatKey source,
    UnifiedChatKey target, {
    required String fallbackTitle,
    required bool includePin,
    bool fallbackPinned = false,
  }) async {
    copies.add((
      source: source,
      target: target,
      fallbackTitle: fallbackTitle,
      includePin: includePin,
      fallbackPinned: fallbackPinned,
    ));
  }
}

class _LogicalStore extends LogicalConversationStore {
  @override
  Future<List<LogicalConversation>> build() async => const [];

  @override
  Future<void> append({
    required ReadListIdentity identity,
    required UnifiedChatKey source,
    required UnifiedChatKey destination,
    required String cwd,
    required String title,
    required String priorContext,
    required bool pinned,
    required List<({bool byUser, String text})> archive,
  }) async {
    state = AsyncData([
      LogicalConversation(
        parts: [source, destination],
        cwd: cwd,
        title: title,
        archive: archive,
        priorContext: priorContext,
        pinned: pinned,
        date: 1,
      ),
    ]);
  }
}

class _Fixture {
  _Fixture({this.agyAuth = 'ok', this.createdAgentId = _destinationId});
  final String agyAuth;
  final String createdAgentId;
  final calls = <Map<String, Object?>>[];
  final live = <String, Map<String, Object?>>{};
  final created = <String?>[];
  final copies = <_CopyRequest>[];
  Completer<void>? holdCreate;

  List<Map<String, Object?>> of(String op) => calls.where((r) => r['op'] == op).toList();

  Map<String, Object?> session(String backend, String id, String cwd) => {
    'key': '$backend/$id',
    'backendId': backend,
    'sessionId': id,
    'cwd': cwd,
    'status': 'idle',
    'title': 'Тест',
    'capabilities': {
      'models': {
        'current': 'fixture-model',
        'options': [
          {'id': 'fixture-model', 'label': 'Модель для теста'},
        ],
      },
      'effort': {
        'current': 'medium',
        'levels': [
          {'id': 'medium', 'label': 'Medium'},
          {'id': 'high', 'label': 'High'},
        ],
      },
    },
    'events': <Object>[
      if (id == 'source-agent') {'type': 'user.message', 'seq': 1, 'id': 'previous', 'text': _prompt},
    ],
  };
}

class _Client extends DshClient {
  _Client(this.fixture) : super(_Connection(fixture));
  final _Fixture fixture;

  @override
  Future<SessionCreated> createSession({
    String? cwd,
    String? workspaceId,
    String? agentPreset,
    String? sessionId,
  }) async {
    fixture.created.add(cwd);
    return const SessionCreated('fresh-dsh', null);
  }
}

class _Peer extends Fake implements WebSocket {
  _Peer(this.fixture);
  final _Fixture fixture;
  final _messages = StreamController<dynamic>();
  bool _closed = false;

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _messages.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Future<dynamic> close([int? code, String? reason]) async {
    if (_closed) return;
    _closed = true;
    unawaited(_messages.close());
  }

  @override
  void add(dynamic data) {
    final row = (jsonDecode(data as String) as Map).cast<String, Object?>();
    fixture.calls.add(row);
    unawaited(_answer(row));
  }

  Future<void> _answer(Map<String, Object?> row) async {
    void reply(Object? result) {
      if (!_closed) _messages.add(jsonEncode({'id': row['id'], 'ok': true, 'result': result}));
    }

    switch (row['op']) {
      case 'auth':
        reply({'backend': row['backend'], 'auth': fixture.agyAuth});
      case 'open':
        final target = row['target'] as Map;
        if (fixture.holdCreate case final hold?) await hold.future;
        final engine = row['backend'] as String;
        final id = target['sessionId'] as String? ?? fixture.createdAgentId;
        final result = fixture.session(engine, id, target['cwd'] as String? ?? '/fixture');
        fixture.live['$engine/$id'] = result;
        reply(result);
      case 'attach':
        final session = fixture.live[row['key']];
        if (session != null) {
          reply(session);
        } else if (!_closed) {
          _messages.add(
            jsonEncode({
              'id': row['id'],
              'ok': false,
              'error': {'code': 'not-live', 'message': 'test fixture'},
            }),
          );
        }
      case 'handoff':
        reply({
          'userMessages': [
            {'text': _prompt},
          ],
        });
      case 'submit':
        reply({'accepted': true});
      case 'close':
        fixture.live.remove(row['key']);
        reply(null);
      default:
        reply(null);
    }
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Fixture fixture, {
  bool existing = true,
  bool external = false,
  bool learned = false,
}) async {
  usePhoneView(tester);
  SharedPreferences.setMockInitialValues({
    if (learned)
      'agent_defaults.local.local.codex': jsonEncode({
        'learned': true,
        'models': [
          {'id': 'fixture-model', 'label': 'Модель для теста'},
        ],
        'model': 'fixture-model',
        'efforts': [
          {'id': 'medium', 'label': 'Medium'},
          {'id': 'high', 'label': 'High'},
        ],
        'effort': 'medium',
      }),
  });
  final scheme = Object();
  final client = _Client(fixture);
  final container = ProviderContainer(
    overrides: [
      activeHostProvider.overrideWith(_Host.new),
      logicalConversationIdentityProvider.overrideWithValue(const ReadListIdentity('test-owner')),
      logicalConversationsProvider.overrideWith(_LogicalStore.new),
      activeConnectionProvider.overrideWithValue(AsyncData(HostConnection(client: client, isLocal: true))),
      modelSelectionScopeProvider.overrideWithValue(scheme),
      currentModelCatalogProvider.overrideWithValue(testCatalog),
      modelListViewProvider.overrideWithValue(
        ReadListView(value: testCatalog, readOnly: false, status: ReadListStatus.current),
      ),
      unifiedAgentBackendsProvider.overrideWith(
        (_) async => const AgentBackendsSnapshot(
          live: [],
          backends: [
            AgentBackendInfo(id: 'codex', label: 'Codex', acp: false, installed: true, auth: 'ok'),
            AgentBackendInfo(id: 'acp:agy', label: 'Antigravity', acp: true, installed: true, auth: 'unknown'),
            AgentBackendInfo(id: 'claude', label: 'Claude', acp: false, installed: true, auth: 'ok'),
          ],
        ),
      ),
      agentNewChatCwdProvider.overrideWithValue('/workspace/current-workspace-not-origin'),
      currentSessionProvider.overrideWith(() => _CurrentSession(existing && !external ? _originId : null)),
      sessionsProvider.overrideWith(_Sessions.new),
      workspacesProvider.overrideWith(_Workspaces.new),
      unifiedChatMetadataProvider.overrideWith(() => _Metadata(fixture.copies)),
      agentTranscriptCacheProvider.overrideWithValue(_EmptyCache()),
      chatProvider.overrideWith2(
        (id) => FakeChatController(
          id,
          ChatState(
            loading: false,
            title: 'Старое имя',
            items: [
              if (id == _originId)
                UserChatItem(seq: 1, time: DateTime.utc(2026), text: _prompt, images: const [], files: const []),
            ],
          ),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (external) {
    fixture.live['codex/source-agent'] = fixture.session('codex', 'source-agent', _originFolder);
    unawaited(container.read(agentBackendChoiceProvider.notifier).select('codex'));
    unawaited(
      container
          .read(agentChatProvider.notifier)
          .resume(const AgentSessionSummary(id: 'source-agent', title: 'Исходный чат', cwd: _originFolder)),
    );
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: testTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: external
                ? const AgentModelChip()
                : ModelChip(selection: testCatalog.defaultSelection, onSelected: (_) {}, allowAgentSwitch: true),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _openPicker(WidgetTester tester) async {
  final button = [...find.byType(ModelChip).evaluate(), ...find.byType(AgentModelChip).evaluate()].single.widget;
  await tester.tap(find.byWidget(button));
  await tester.pumpAndSettle();
  final entry = nodes(tester).singleWhere((node) => node.label == appL10n.agentSwitchTitle);
  activate(entry);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('readiness excludes signed-out, incompatible and unknown agents unless a read-only probe verifies sign-in', () {
    for (final row in [
      const AgentBackendInfo(id: 'acp:agy', label: 'AGY', acp: true, installed: false, auth: 'ok'),
      const AgentBackendInfo(id: 'acp:agy', label: 'AGY', acp: true, installed: true, auth: 'missing'),
      const AgentBackendInfo(id: 'acp:agy', label: 'AGY', acp: true, installed: true, auth: 'ok', stale: true),
      const AgentBackendInfo(
        id: 'acp:agy',
        label: 'AGY',
        acp: true,
        installed: true,
        auth: 'ok',
        installVersion: 'latest',
      ),
      const AgentBackendInfo(id: 'claude', label: 'Claude', acp: false, installed: true, auth: 'ok'),
    ]) {
      expect(readyQuickSwitchAgent(row), isFalse, reason: row.id);
    }
    const unknown = AgentBackendInfo(id: 'acp:agy', label: 'AGY', acp: true, installed: true, auth: 'unknown');
    expect(readyQuickSwitchAgent(unknown), isFalse);
    expect(readyQuickSwitchAgent(unknown, probedAuth: 'ok'), isTrue);
    expect(sameSwitchDirectory('/workspace/project/sub', '/workspace/project/sub/'), isTrue);
    expect(sameSwitchDirectory('/workspace/project', '/workspace/project/sub'), isFalse);
  });

  test('DSH excerpt neither copies model reasoning nor forwards a partial response', () {
    const partial = AssistantChatItem(id: 'tmp', text: 'unsettled', reasoning: 'private', streaming: true);
    const finalAnswer = AssistantChatItem(id: 'end', text: 'visible', reasoning: 'hidden');
    final handoff = quickSwitchExcerpt([partial, finalAnswer]);
    expect(handoff.completed, ['visible']);
  });

  testWidgets('actual model picker filters agents, names the other provider, and cancel leaves the source unchanged', (
    tester,
  ) async {
    final fixture = _Fixture(agyAuth: 'missing');
    final container = await _mount(tester, fixture);
    await _openPicker(tester);
    expect(find.text('Google Antigravity (ACP)'), findsNothing);
    expect(find.text('Claude'), findsNothing);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.agentSwitchDisclosure('Codex')), findsOneWidget);
    expect(nodes(tester).where((node) => node.label == appL10n.agentSwitchDisclosure('Codex')), hasLength(1));
    expect(find.text(appL10n.agentSwitchCopyPin), findsOneWidget);
    expect(fixture.of('open'), isEmpty);
    await tester.tap(find.text(appL10n.commonCancel));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), _originId);
    expect(container.read(draftStoreProvider).drafts, isEmpty);
    expect(fixture.of('open'), isEmpty);
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('confirmed DSH-to-Antigravity opens in the source cwd, requests title and pin copy, never sends', (
    tester,
  ) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture);
    final source = UnifiedChatKey(HostRef.local, null, _originId);
    await _openPicker(tester);
    await tester.tap(find.text('Google Antigravity (ACP)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(appL10n.agentSwitchCopyPin));
    await tester.ensureVisible(find.text(appL10n.agentHandoffStart('Google Antigravity (ACP)')));
    await tester.tap(find.text(appL10n.agentHandoffStart('Google Antigravity (ACP)')));
    await tester.pumpAndSettle();
    expect(fixture.of('open').single['target'], {'kind': 'create', 'cwd': _originFolder});
    expect(fixture.of('open').single['backend'], 'acp:agy');
    expect(container.read(activeAgentBackendProvider), 'acp:agy');
    expect(container.read(agentChatProvider).sessionId, _destinationId);
    expect(container.read(currentSessionProvider), _originId);
    final key = agentSessionDraftKey(HostRef.local, 'acp:agy', 'acp:agy/$_destinationId');
    expect(container.read(draftStoreProvider).drafts[key]?.text, contains(_prompt));
    expect(fixture.copies.single, (
      source: source,
      target: UnifiedChatKey(HostRef.local, 'acp:agy', _destinationId),
      fallbackTitle: 'Старое имя',
      includePin: true,
      fallbackPinned: true,
    ));
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('continuation asks consent with exact history, changes backend and never sends by itself', (
    tester,
  ) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    final cta = find.text(appL10n.logicalHistoryContinue);
    await tester.ensureVisible(cta);
    await tester.tap(cta);
    await tester.pumpAndSettle();
    expect(find.text(appL10n.logicalHistoryDisclosure('Codex')), findsOneWidget);
    expect(fixture.of('open'), isEmpty);
    expect(container.read(logicalConversationsProvider).value ?? [], isEmpty);
    await tester.tap(find.descendant(of: find.byType(FilledButton), matching: cta).last);
    await tester.pumpAndSettle();
    final logical = container.read(logicalConversationsProvider).value!.single;
    expect(logical.current.agentEngine, 'codex');
    expect(logical.current.sessionId, _destinationId);
    expect(logical.origin.sessionId, _originId);
    expect(logical.archive, [(byUser: true, text: _prompt)]);
    expect(logical.cwd, _originFolder);
    expect(logical.pinned, true);
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('cancelling exact-history consent does not open a provider session or change draft', (tester) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture);
    final original = container.read(draftStoreProvider.notifier);
    original.save(_originId, 'existing draft', const []);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    final cta = find.text(appL10n.logicalHistoryContinue);
    await tester.ensureVisible(cta);
    await tester.tap(cta);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text(appL10n.commonCancel)));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), _originId);
    expect(container.read(draftStoreProvider).drafts[_originId]?.text, 'existing draft');
    expect(container.read(logicalConversationsProvider).value, isEmpty);
    expect(fixture.of('open'), isEmpty);
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('a staged file prevents an in-place switch without losing the draft', (tester) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture);
    final file = DraftAttachment(name: 'handwritten.txt', bytes: Uint8List.fromList([65]));
    container.read(draftStoreProvider.notifier).save(_originId, 'keep text', [file]);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    final action = find.text(appL10n.logicalHistoryContinue);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(fixture.of('open'), isEmpty);
    expect(container.read(draftStoreProvider).drafts[_originId]?.attachments.single, same(file));
  });

  testWidgets('a draft edited during staging stays in the original chat', (tester) async {
    final gate = Completer<void>();
    final fixture = _Fixture()..holdCreate = gate;
    final container = await _mount(tester, fixture);
    final drafts = container.read(draftStoreProvider.notifier);
    drafts.save(_originId, 'before', const []);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    final cta = find.text(appL10n.logicalHistoryContinue);
    await tester.ensureVisible(cta);
    await tester.tap(cta);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(FilledButton), matching: cta).last);
    await tester.pump();
    drafts.save(_originId, 'newer local draft', const []);
    gate.complete();
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), _originId);
    expect(container.read(draftStoreProvider).drafts[_originId]?.text, 'newer local draft');
    expect(container.read(logicalConversationsProvider).value, isEmpty);
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('empty DSH picker switches to Codex and offers its real model and effort controls', (tester) async {
    // A create returns a fresh provider ID, never the already remembered
    // Codex session from a preceding test in this same Dart isolate.
    final fixture = _Fixture(createdAgentId: 'fresh-codex-from-empty-dsh');
    final container = await _mount(tester, fixture, existing: false);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    final destinationModel = find.text('Модель для теста');
    // The first modal pops, then a frame callback starts the second modal.
    // Pump for that actual end condition instead of a transient idle frame.
    for (var frame = 0; frame < 25 && destinationModel.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.text(appL10n.viewModelSelect), findsWidgets);
    expect(
      destinationModel,
      findsOneWidget,
      reason: 'Active agent: ${container.read(activeAgentBackendProvider)}; '
          'dispatched operations: ${fixture.calls.map((call) => call['op']).toList()}',
    );
    expect(container.read(activeAgentBackendProvider), 'codex');
    expect(container.read(agentChatProvider).sessionId, fixture.createdAgentId);
    expect(fixture.of('attach').last['key'], 'codex/${fixture.createdAgentId}');
    expect(fixture.of('close'), isEmpty);
    expect(container.read(draftStoreProvider).drafts, isEmpty);
    expect(fixture.of('open').single['target'], {'kind': 'create', 'cwd': '/workspace/current-workspace-not-origin'});
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('a prepared Codex attachment takes over a queued restore of the same ID', (tester) async {
    final fixture = _Fixture(createdAgentId: 'same-codex-id');
    final container = await _mount(tester, fixture, existing: false);
    final id = fixture.createdAgentId;
    const cwd = '/workspace/current-workspace-not-origin';
    fixture.live['codex/$id'] = fixture.session('codex', id, cwd);
    unawaited(container.read(agentBackendChoiceProvider.notifier).select('codex'));
    unawaited(
      container.read(agentChatProvider.notifier).resume(AgentSessionSummary(id: id, title: 'Исходный чат', cwd: cwd)),
    );
    await tester.pumpAndSettle();
    expect(container.read(agentChatProvider).sessionId, id);
    expect(container.read(agentChatProvider).started, isTrue);
    unawaited(container.read(agentBackendChoiceProvider.notifier).select(null));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(fixture.of('open'), isEmpty);
    // Keep only the remembered session, not the learned capabilities: the
    // latter intentionally skips creating a session from an empty chat.
    await (await SharedPreferences.getInstance()).remove('agent_defaults.local.local.codex');

    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), 'codex');
    expect(container.read(agentChatProvider).sessionId, id);
    expect(container.read(agentChatProvider).started, isTrue);
    expect(fixture.of('open').single['target'], {'kind': 'create', 'cwd': cwd});
    expect(fixture.of('attach').last['key'], 'codex/$id');
    expect(fixture.of('close'), isEmpty);
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('known Codex capability catalog does not create a second throwaway session', (tester) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture, existing: false, learned: true);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), 'codex');
    expect(container.read(agentChatProvider).sessionId, isNull);
    expect(find.text('Модель для теста'), findsOneWidget);
    expect(fixture.of('open'), isEmpty);
    expect(fixture.of('submit'), isEmpty);
    await tester.tap(find.text(appL10n.viewModelThinkingHigh));
    await tester.pumpAndSettle();
    final send = container.read(agentChatProvider.notifier).send('явно отправленный тест');
    await tester.pumpAndSettle();
    expect(await send, isTrue);
    expect(fixture.of('open').single['target'], {'kind': 'create', 'cwd': '/workspace/current-workspace-not-origin'});
    expect(fixture.of('effort').single['effort'], 'high');
    expect(container.read(agentChatProvider).effort, 'high');
    expect(
      fixture.calls.indexOf(fixture.of('effort').single),
      lessThan(fixture.calls.indexOf(fixture.of('submit').single)),
    );
  });

  testWidgets('direct agent uses the same confirmed handoff to DSH and leaves context in a new draft', (tester) async {
    final fixture = _Fixture();
    final container = await _mount(tester, fixture, external: true);
    await _openPicker(tester);
    await tester.tap(find.text(appL10n.agentBackendDsh));
    await tester.pumpAndSettle();
    expect(find.text(appL10n.agentSwitchDisclosure('DSH')), findsOneWidget);
    expect(fixture.created, isEmpty);
    expect(fixture.of('handoff').single['key'], 'codex/source-agent');
    await tester.ensureVisible(find.text(appL10n.agentHandoffStart('DSH')));
    await tester.tap(find.text(appL10n.agentHandoffStart('DSH')));
    await tester.pumpAndSettle();
    expect(fixture.created, [_originFolder]);
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(currentSessionProvider), 'fresh-dsh');
    expect(container.read(draftStoreProvider).drafts['fresh-dsh']?.text, contains(_prompt));
    expect(fixture.of('submit'), isEmpty);
  });

  testWidgets('a delayed create cannot continue on a different Host', (tester) async {
    final fixture = _Fixture()..holdCreate = Completer<void>();
    final container = await _mount(tester, fixture, existing: false);
    await _openPicker(tester);
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(fixture.of('open'), hasLength(1));
    (container.read(activeHostProvider.notifier) as _Host).move(const HostRef.ssh('replacement'));
    fixture.holdCreate!.complete();
    await tester.pumpAndSettle();
    expect(container.read(activeAgentBackendProvider), isNull);
    expect(container.read(draftStoreProvider).drafts, isEmpty);
    expect(fixture.of('close').single['key'], 'codex/$_destinationId');
    expect(fixture.of('submit'), isEmpty);
  });
}
