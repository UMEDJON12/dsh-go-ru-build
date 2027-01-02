import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_settings_state.dart';
import 'package:dsh_app/state/agent_transcript_cache.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/agent/agent_model_sheet.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:dsh_client/src/hive/node.dart'; // Real feed, with an isolated synthetic Host.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/reader_regression_test.dart' show activate, nodes;
import '../chat/support/harness.dart' show testTheme, usePhoneView;

const _model = 'gemini-4-hydrogen';
const _levels = ['low', 'medium', 'high', 'xhigh'];

class _MemoryCache extends AgentTranscriptCache {
  final Map<(String, String), List<AgentEvent>> rows = {};
  @override
  void write(String host, String key, List<AgentEvent> events) => rows[(host, key)] = List.of(events);
  @override
  List<AgentEvent>? peek(String host, String key) => rows[(host, key)];
  @override
  Future<List<AgentEvent>?> read(String host, String key) async => peek(host, key);
  @override
  Future<void> flush() async {}
}

class _NoHttp extends Fake implements HttpClient {}

class _Connection extends DshConnection {
  _Connection(this.socket) : super(Uri.parse('http://127.0.0.1:9'), httpClient: _NoHttp());
  final _HostSocket socket;

  @override
  Future<WebSocket> connectWebSocket(String path, {Duration? timeout}) async => socket;
}

/// Only the wire peer is a fixture. The UI, Riverpod state, route lifetime,
/// preferences, AgentChannel, request ids, decoding and session rules are real.
class _TestHost extends ActiveHostController {
  _TestHost(this.host);
  final HostRef host;
  @override
  HostRef build() => host;
}

class _HostSocket extends Fake implements WebSocket {
  _HostSocket({required this.backend, this.live = false, this.linked = false});

  // Production remembers the last chat per host through notifier rebuilds.
  // Use a unique host per test, rather than leaking between its fixtures.
  static var _next = 0;
  final hostRef = HostRef.ssh('effort-fixture-${_next++}');
  String get hostScope => 'ssh.${hostRef.id}';
  final String backend;
  final bool linked;
  final _node = HiveNode('effort-test-host');
  HiveLink? _feedLink;
  bool _seeded = false;
  bool live;
  bool reject = false;
  bool closeOnce = false;
  Completer<void>? delaySet;
  Completer<void>? delayModel;
  bool allowModelSwitch = false;
  String currentModel = _model;
  List<String> levels = _levels;
  String? recordedEffort = 'medium';
  final calls = <Map<String, Object?>>[];
  final protocolErrors = <String>[];
  final _replies = StreamController<dynamic>();
  String get key => '$backend/saved';

  List<Map<String, Object?>> of(String op) => [
    for (final row in calls)
      if (row['op'] == op) row,
  ];

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _replies.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  Future<dynamic> close([int? code, String? reason]) {
    _feedLink?.down();
    return _replies.close();
  }

  @override
  void add(dynamic data) {
    final decoded = jsonDecode(data as String);
    if (decoded is List<Object?>) {
      if (_feedLink case final link?) {
        link.receive(decoded);
      } else {
        protocolErrors.add('feed frame without a negotiated link');
      }
      return;
    }
    final request = (decoded as Map).cast<String, Object?>();
    calls.add(request);
    unawaited(_replyTo(request));
  }

  List<AgentEvent> get history => [
    {'type': 'session.ready', 'sessionId': 'saved', 'cwd': '/workspace', 'model': _model},
    {'type': 'session.title', 'title': 'Старый тестовый чат'},
    {'type': 'effort.changed', 'effort': recordedEffort},
  ];

  Map<String, Object?> get attachment => {
    'key': key,
    'sessionId': 'saved',
    'backendId': backend,
    'cwd': '/workspace',
    'capabilities': {
      'models': {
        'current': currentModel,
        'options': [
          {'id': _model, 'label': 'Gemini 4 Hydrogen'},
          if (delayModel != null || allowModelSwitch) {'id': 'fixture-alternative', 'label': 'Вторая тестовая модель'},
        ],
      },
      'effort': levels.isEmpty
          ? null
          : {
              'current': recordedEffort,
              'levels': [
                for (final level in levels) {'id': level, 'label': level},
              ],
            },
    },
    'events': history,
  };

  Future<void> _replyTo(Map<String, Object?> request) async {
    void frame(Map<String, Object?> json) => _replies.add(jsonEncode(json));
    void ok([Object? data]) => frame({'id': request['id'], 'ok': true, 'result': data});
    void fail(String code, String message) => frame({
      'id': request['id'],
      'ok': false,
      'error': {'code': code, 'message': message},
    });

    Map<String, Object?> attached() {
      if (request['feed'] != true) return attachment;
      if (_feedLink == null) protocolErrors.add('attachment requested a feed without a link');
      final feed = _node.feed('s/$key');
      if (!_seeded) {
        for (final event in history) {
          feed.append(event);
        }
        _seeded = true;
      }
      return (Map<String, Object?>.of(attachment)..remove('events'))..['feed'] = '${_node.id}/s/$key';
    }

    switch (request['op']) {
      case 'link':
        final client = request['node'];
        if (client is! String || client.isEmpty) {
          protocolErrors.add('invalid link node');
          fail('invalid', 'invalid link node');
          return;
        }
        if (!linked) {
          fail('unknown-op', 'Older Host has no Hive feed');
          return;
        }
        ok({'v': 1, 'node': _node.id});
        _feedLink = _node.link(client, (payload) => _replies.add(jsonEncode(payload)));
      case 'attach':
        if (request['key'] != key) {
          protocolErrors.add('wrong conversation key');
          fail('invalid', 'wrong conversation key');
          return;
        }
        live ? ok(attached()) : fail('not-live', 'fixture: stopped');
      case 'open':
        final target = request['target'] as Map;
        if (target['kind'] != 'resume' ||
            target['sessionId'] != 'saved' ||
            target['cwd'] != '/workspace' ||
            request['backend'] != backend) {
          protocolErrors.add('scope mismatch or unexpected new chat');
          fail('invalid', 'scope mismatch or unexpected new chat');
          return;
        }
        live = true;
        ok(attached());
      case 'effort':
        if (request['key'] != key) {
          protocolErrors.add('wrong conversation key');
          fail('invalid', 'wrong conversation key');
          return;
        }
        if (delaySet case final delay?) await delay.future;
        if (closeOnce) {
          closeOnce = false;
          live = false;
          fail('not-live', 'fixture: reaped between attachment and choice');
          return;
        }
        if (!live) {
          protocolErrors.add('effort written without a live session');
          fail('not-live', 'session is stopped');
          return;
        }
        if (reject) {
          fail('invalid', 'PRIVATE_FIXTURE_DETAIL');
        } else {
          recordedEffort = request['effort'] as String?;
          final event = {'type': 'effort.changed', 'effort': recordedEffort};
          if (_feedLink != null) {
            _node.feed('s/$key').append(event);
          } else {
            frame({
              'op': 'events',
              'key': key,
              'events': [event],
            });
          }
          ok({});
        }
      case 'model':
        final nextModel = request['model'] as String?;
        final allowed = nextModel == 'fixture-alternative' || (allowModelSwitch && nextModel == _model);
        if (request['key'] != key || !allowed || (delayModel == null && !allowModelSwitch)) {
          protocolErrors.add('wrong model destination');
          fail('invalid', 'wrong model destination');
          return;
        }
        if (delayModel case final delay?) {
          await delay.future;
          ok({'kind': 'switched'});
          return;
        }
        currentModel = nextModel!;
        if (currentModel == 'fixture-alternative') {
          levels = const [];
          recordedEffort = null;
          ok({'kind': 'switched', 'effort': null});
        } else {
          levels = _levels;
          recordedEffort = 'medium';
          ok({
            'kind': 'switched',
            'effort': {
              'current': recordedEffort,
              'levels': [
                for (final level in levels) {'id': level, 'label': level},
              ],
            },
          });
        }
      case 'preview':
        ok({'events': history});
      case 'submit':
        ok({'accepted': true});
      case 'detach':
        ok({});
      default:
        fail('unexpected', 'unexpected synthetic operation');
        protocolErrors.add('unexpected operation ${request['op']}');
    }
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _HostSocket host, {
  bool saved = true,
  bool composer = false,
  Provider<bool>? ready,
}) async {
  final backend = host.backend;
  SharedPreferences.setMockInitialValues({
    'agent_defaults.${host.hostScope}.$backend': jsonEncode({
      'model': _model,
      'effort': 'high',
      'learned': true,
      'models': [
        {'id': _model, 'label': 'Gemini 4 Hydrogen'},
        if (host.allowModelSwitch) {'id': 'fixture-alternative', 'label': 'Вторая тестовая модель'},
      ],
      'efforts': [
        for (final level in _levels) {'id': level, 'label': level},
      ],
    }),
    if (saved)
      'agent_session.${host.hostScope}.$backend': jsonEncode({
        'sessionId': 'saved',
        'cwd': '/workspace',
        'title': 'Старый тестовый чат',
      }),
  });
  final cache = _MemoryCache();
  if (saved) {
    cache.write(host.hostScope, host.key, host.history);
    await cache.flush();
  }
  final connection = _Connection(host);
  final container = ProviderContainer(
    overrides: [
      activeAgentBackendProvider.overrideWithValue(backend),
      if (ready != null)
        agentBackendsConnectionProvider.overrideWith(
          (ref) => ref.watch(ready) ? ref.watch(activeConnectionProvider).value : null,
        ),
      activeHostProvider.overrideWith(() => _TestHost(host.hostRef)),
      activeConnectionProvider.overrideWithValue(
        AsyncData(HostConnection(client: DshClient(connection), isLocal: false, kind: HostKind.ssh, hostId: host.hostRef.id)),
      ),
      agentTranscriptCacheProvider.overrideWithValue(cache),
      agentBackendsProvider.overrideWith(
        (_) async => AgentBackendsSnapshot.fromJson({
          'backends': [
            {'id': backend, 'label': 'Antigravity', 'installed': true},
          ],
        }),
      ),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await cache.flush();
    connection.close();
    expect(host.protocolErrors, isEmpty);
  });
  usePhoneView(tester);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: testTheme(Brightness.light),
        locale: AppLocale.ru,
        localizationsDelegates: [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: const [AppLocale.ru],
        home: Scaffold(body: Center(child: composer ? const AgentComposerModelPill() : const AgentModelChip())),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _show(WidgetTester tester) async {
  final model = nodes(tester).firstWhere((n) => n.label.contains('Gemini 4 Hydrogen'));
  activate(model);
  await tester.pumpAndSettle();
  expect(find.text(appL10n.viewModelSelect), findsOneWidget);
}

Future<void> _pick(WidgetTester tester, String russianLevel) async {
  final label = appL10n.viewModelEffortLabel(russianLevel);
  expect(nodes(tester).where((n) => n.label == label), hasLength(1));
  activate(nodes(tester).singleWhere((n) => n.label == label));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Future<void> _defaultStill(_HostSocket host, String value) async =>
    expect((await readAgentChatDefaults(host.hostRef, host.backend)).effort, value);

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('live tap before connection attaches the latest target once and keeps its model accessible', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true);
    var connected = false;
    final ready = Provider<bool>((ref) => connected);
    final c = await _mount(tester, host, saved: false, ready: ready);
    final controller = c.read(agentChatProvider.notifier);
    controller.openFromNotification('superseded');
    controller.openFromNotification('saved');
    expect(host.calls, isEmpty);
    connected = true;
    c.invalidate(ready);
    await tester.pumpAndSettle();
    expect(c.read(agentChatProvider).session?.key, host.key);
    expect(nodes(tester).any((n) => n.label.contains('Gemini 4 Hydrogen')), isTrue);
    controller.openFromNotification('saved');
    await tester.pumpAndSettle();
    expect(host.of('attach'), hasLength(1));
    expect(host.of('open'), isEmpty);
  });

  testWidgets('suspended Antigravity: chooser stages the pick without waking and applies it on send', (
    tester,
  ) async {
    final host = _HostSocket(backend: 'acp:agy');
    final c = await _mount(tester, host);
    expect(c.read(agentChatProvider).asleep, isTrue);
    expect(c.read(agentChatControlsProvider).view.effort, 'medium');
    expect(host.of('open'), isEmpty, reason: 'Reading history must not wake a session');
    await _show(tester);
    expect(find.text(appL10n.commonDefault), findsNothing);
    await _pick(tester, 'Низкий');
    expect(host.of('open'), isEmpty, reason: '#3852: picking effort on an asleep chat must not wake it early');
    expect(c.read(agentChatProvider).asleep, isTrue);
    expect(c.read(agentChatProvider).sessionId, 'saved');
    expect(c.read(agentChatProvider).effort, 'low');
    expect(nodes(tester).any((n) => n.label.contains('Низкий')), isTrue);
    expect(find.text(appL10n.viewModelSelect), findsNothing);
    await _defaultStill(host, 'high');
    // Waking via send applies the staged level before submit without touching defaults.
    expect(await c.read(agentChatProvider.notifier).send('Привет'), isTrue);
    await tester.pumpAndSettle();
    expect(host.of('open'), hasLength(1));
    expect(host.of('effort').single['effort'], 'low');
    expect(host.recordedEffort, 'low');
    expect(c.read(agentChatProvider).effort, 'low');
    await _defaultStill(host, 'high');
  });

  testWidgets('the same saved-chat level UI also works with the actual 2.1 Hive feed protocol', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', linked: true);
    final c = await _mount(tester, host);
    expect(c.read(agentChatProvider).asleep, isTrue);
    expect(host.of('open'), isEmpty);
    await _show(tester);
    await _pick(tester, 'Низкий');
    expect(host.of('open'), isEmpty);
    expect(c.read(agentChatProvider).effort, 'low');
    expect(await c.read(agentChatProvider.notifier).send('Привет'), isTrue);
    await tester.pumpAndSettle();
    expect(host.of('link'), hasLength(1));
    expect(host.of('open').single['feed'], isTrue);
    expect(host.of('effort').single['key'], host.key);
    expect(c.read(agentChatProvider).effort, 'low');
    expect(host.recordedEffort, 'low');
    await _defaultStill(host, 'high');
  });

  testWidgets('new Antigravity chat: composer choice writes only the default, with no start or request', (
    tester,
  ) async {
    final host = _HostSocket(backend: 'acp:agy');
    final c = await _mount(tester, host, saved: false, composer: true);
    await _show(tester);
    expect(find.text(appL10n.commonDefault), findsOneWidget);
    await _pick(tester, 'Низкий');
    expect(host.of('open'), isEmpty);
    expect(host.of('effort'), isEmpty);
    expect(c.read(agentChatProvider).sessionId, isNull);
    await _defaultStill(host, 'low');
  });

  testWidgets('active Antigravity: no re-open, rejects safely and lets the same chooser retry', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..reject = true;
    final c = await _mount(tester, host);
    await _show(tester);
    await _pick(tester, 'Низкий');
    expect(host.of('open'), isEmpty);
    expect(c.read(agentChatProvider).effort, 'medium');
    expect(find.text(appL10n.agentEffortNotSaved), findsOneWidget);
    expect(find.textContaining('PRIVATE_FIXTURE_DETAIL'), findsNothing);
    host.reject = false;
    await _pick(tester, 'Высокий');
    expect(host.of('effort').map((r) => r['effort']), ['low', 'high']);
    expect(host.recordedEffort, 'high');
    expect(c.read(agentChatProvider).effort, 'high');
    await _defaultStill(host, 'high');
  });

  testWidgets('the reawakened agent can refuse an old cached level without a wire write or an invented selection', (
    tester,
  ) async {
    final host = _HostSocket(backend: 'acp:agy')..levels = ['medium'];
    final c = await _mount(tester, host);
    await _show(tester);
    await _pick(tester, 'Низкий');
    expect(host.of('open'), isEmpty);
    expect(await c.read(agentChatProvider.notifier).send('Привет'), isTrue);
    await tester.pumpAndSettle();
    expect(host.of('open'), hasLength(1));
    expect(host.of('effort'), isEmpty);
    expect(c.read(agentChatProvider).effort, 'medium');
    await _defaultStill(host, 'high');
  });

  testWidgets('idle process reaped just before write: reattach or resume exactly once for the same key', (
    tester,
  ) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..closeOnce = true;
    final c = await _mount(tester, host);
    await _show(tester);
    await _pick(tester, 'Сверхвысокий');
    expect(host.of('open'), hasLength(1));
    expect(host.of('effort').map((m) => (m['key'], m['effort'])), [(host.key, 'xhigh'), (host.key, 'xhigh')]);
    expect(c.read(agentChatProvider).sessionId, 'saved');
    expect(c.read(agentChatProvider).effort, 'xhigh');
  });

  testWidgets('a late result never changes the next chat or closes its route', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..delaySet = Completer<void>();
    final c = await _mount(tester, host);
    await _show(tester);
    await _pick(tester, 'Низкий');
    expect(host.of('effort'), hasLength(1));
    await c.read(agentChatProvider.notifier).newChat();
    host.delaySet!.complete();
    await tester.pumpAndSettle();
    expect(c.read(agentChatProvider).sessionId, isNull);
    expect(c.read(agentChatControlsProvider).view.effort, 'high');
    expect(find.text(appL10n.agentEffortReopenSheet), findsOneWidget);
    expect(find.text(appL10n.viewModelSelect), findsOneWidget);
  });

  testWidgets('a late model acknowledgement cannot change another conversation', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..delayModel = Completer<void>();
    final c = await _mount(tester, host);
    await _show(tester);
    activate(nodes(tester).singleWhere((n) => n.label.contains('Вторая тестовая модель')));
    await tester.pumpAndSettle();
    expect(host.of('model').single['key'], host.key);
    await c.read(agentChatProvider.notifier).newChat();
    host.delayModel!.complete();
    await tester.pumpAndSettle();
    expect(host.protocolErrors, isEmpty);
    expect(c.read(agentChatProvider).sessionId, isNull);
    expect(c.read(agentChatProvider).model, isNull);
    expect(c.read(agentChatControlsProvider).view.model, isNot('fixture-alternative'));
  });

  testWidgets('a native external agent keeps the backend-default reset', (tester) async {
    final host = _HostSocket(backend: 'codex', live: true);
    final c = await _mount(tester, host);
    await _show(tester);
    await _pick(tester, appL10n.commonDefault);
    expect(host.of('effort').single['effort'], isNull);
    expect(c.read(agentChatProvider).effort, isNull);
    expect(host.of('open'), isEmpty);
  });

  testWidgets('asleep Antigravity: picking a model stages it off new-chat defaults and applies on send', (
    tester,
  ) async {
    final host = _HostSocket(backend: 'acp:agy')..allowModelSwitch = true;
    final c = await _mount(tester, host);
    expect(c.read(agentChatProvider).asleep, isTrue);
    await _show(tester);
    activate(nodes(tester).singleWhere((n) => n.label.contains('Вторая тестовая модель')));
    await tester.pumpAndSettle();
    expect(host.of('open'), isEmpty);
    expect(c.read(agentChatProvider).model, 'fixture-alternative');
    expect(await c.read(agentChatProvider.notifier).send('Привет'), isTrue);
    await tester.pumpAndSettle();
    expect(host.of('open'), hasLength(1));
    expect(host.of('model').single['key'], host.key);
    expect(host.of('model').single['model'], 'fixture-alternative');
    expect(c.read(agentChatProvider).model, 'fixture-alternative');
    expect((await readAgentChatDefaults(host.hostRef, host.backend)).model, _model);
    expect((await readAgentChatDefaults(host.hostRef, host.backend)).efforts.map((e) => e.id), _levels);
  });

  testWidgets('live Antigravity: switching models updates efforts without wiping cached defaults', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..allowModelSwitch = true;
    final c = await _mount(tester, host);
    await _show(tester);
    activate(nodes(tester).singleWhere((n) => n.label.contains('Вторая тестовая модель')));
    await tester.pumpAndSettle();
    expect(c.read(agentChatProvider).capabilities.efforts, isEmpty);
    expect(find.text(appL10n.agentEffortModelUnsupported), findsOneWidget);
    expect((await readAgentChatDefaults(host.hostRef, host.backend)).efforts.map((e) => e.id), _levels);

    activate(nodes(tester).singleWhere((n) => n.label.contains('Gemini 4 Hydrogen')));
    await tester.pumpAndSettle();
    expect(c.read(agentChatProvider).capabilities.efforts.map((e) => e.id), _levels);
    expect(find.text(appL10n.agentEffortModelUnsupported), findsNothing);
    expect(nodes(tester).where((n) => n.label == appL10n.viewModelEffortLabel('Средний')), hasLength(1));

    await c.read(agentChatProvider.notifier).newChat();
    await tester.pumpAndSettle();
    expect(c.read(agentChatControlsProvider).view.capabilities.efforts.map((e) => e.id), _levels);
  });

  testWidgets('per-model effort cache keeps each Antigravity model levels separate in new chats', (tester) async {
    final host = _HostSocket(backend: 'acp:agy', live: true)..allowModelSwitch = true;
    final c = await _mount(tester, host);
    await _show(tester);
    // Switch to a model with no thinking levels: its empty list is learned for
    // that model without wiping the first model's cached levels.
    activate(nodes(tester).singleWhere((n) => n.label.contains('Вторая тестовая модель')));
    await tester.pumpAndSettle();
    expect(c.read(agentChatProvider).capabilities.efforts, isEmpty);
    expect(c.read(agentChatProvider).effort, isNull);
    final stored = await readAgentChatDefaults(host.hostRef, host.backend);
    expect(stored.effortsForModel(_model).map((e) => e.id), _levels);
    expect(stored.effortsForModel('fixture-alternative'), isEmpty);

    // Open a new chat and toggle between both models: each model shows its own
    // real thinking-level options.
    await c.read(agentChatProvider.notifier).newChat();
    await tester.pumpAndSettle();
    await pickAgentModelFromTest(c, 'fixture-alternative');
    await tester.pumpAndSettle();
    expect(c.read(agentChatControlsProvider).view.capabilities.efforts, isEmpty);
    await pickAgentModelFromTest(c, _model);
    await tester.pumpAndSettle();
    expect(c.read(agentChatControlsProvider).view.capabilities.efforts.map((e) => e.id), _levels);
  });
}

Future<void> pickAgentModelFromTest(ProviderContainer c, String model) =>
    c.read(agentChatDefaultsProvider('acp:agy').notifier).pick(model: model);
