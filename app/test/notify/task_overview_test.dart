import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/pets/pet_mood.dart';
import 'package:dsh_app/pets/pet_overlay_bridge.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/live_activity_state.dart';
import 'package:dsh_app/state/logical_conversation.dart';
import 'package:dsh_app/state/notification_titles.dart';
import 'package:dsh_app/state/notify_state.dart';
import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const host = HostRef.local;
  const dsh = UnifiedChatKey(host, null, 'one');
  const codex = UnifiedChatKey(host, 'codex', 'one');
  final names = NotificationTitles({
    dsh: UnifiedChatMetadata(customTitle: 'Перевод'),
    codex: UnifiedChatMetadata(customTitle: 'Проверка'),
  }, []);
  const external = AgentLiveSession(
    key: 'codex/one', backendId: 'codex', sessionId: 'one', cwd: '/', status: 'running',
  );

  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('completion uses the displayed name even with an empty transcript or another engine selected', () {
    expect(names.title(dsh, untitledSession), 'Перевод');
    expect(names.title(codex, null), 'Проверка');
    expect(names.title(const UnifiedChatKey(HostRef.ssh('other'), 'codex', 'one'), null), untitledSession);
    expect(names.title(const UnifiedChatKey(host, null, 'two'), '', fallback: 'Список'), 'Список');
    final switched = NotificationTitles(names.metadata, [
      LogicalConversation(parts: const [dsh, codex], cwd: '/', title: 'Old', archive: const [],
          priorContext: '', pinned: false, date: 1),
    ]);
    expect(switched.title(codex, 'Current engine title'), 'Перевод');
  });

  test('one task per running session, one row per root, no duplicate current engine', () {
    const current = LiveActivity(kind: LiveKind.running, title: 'Codex', text: 'Работает', chip: 'В работе',
        publicText: 'В работе', mood: PetStateName.working, target: PetTarget(host, 'one'), backendId: 'codex');
    final summary = taskOverview(
      primary: current, current: current, host: host, sessions: const [external], names: names,
      runs: const [PetRun(host, 'one'), PetRun(host, 'child', root: 'one', subagent: true)], remembered: {},
    )!;
    expect(summary.text, 'Задач — 3, чатов — 2\nПроверка\nПеревод');
    expect(summary.title, 'Проверка');
    expect(summary.publicText, 'В работе');
    expect(summary.badgeCount, 1);
    expect(summary.backendId, 'codex');
  });

  test('active Codex and Antigravity share no titles even for identical session IDs', () {
    const agy = UnifiedChatKey(host, 'acp:agy', 'one');
    const listed = NotificationTitles({}, [], listed: {codex: 'Расписание', agy: 'Перевод статьи'});
    const second = AgentLiveSession(
      key: 'acp:agy/one', backendId: 'acp:agy', sessionId: 'one', cwd: '/', status: 'running', title: ' ',
    );
    LiveActivity overview(List<AgentLiveSession> sessions, NotificationTitles titles) => taskOverview(
      primary: null, current: null, host: host, sessions: sessions, names: titles, runs: const [], remembered: {},
    )!;
    for (final session in [external, second]) {
      final single = overview([session], listed);
      expect(single.title, session == external ? 'Расписание' : 'Перевод статьи');
      expect(single.text, isNot(contains(appL10n.commonUntitledChat)));
    }
    final both = overview([external, second], listed);
    expect(both.text, 'Задач — 2, чатов — 2\nРасписание\nПеревод статьи');
    expect(both.publicText, isNot(contains('Расписание')));
    final unnamed = overview([second, external], const NotificationTitles({}, []));
    expect(unnamed.title, startsWith('Чат Google Antigravity №'));
    expect(unnamed.text, contains('Чат Codex №'));
    expect(unnamed.text, isNot(contains(appL10n.commonUntitledChat)));
    expect(listed.taskTitle(codex, untitledSession), 'Расписание');
    expect(listed.taskTitle(dsh, null), startsWith('Чат '));
  });

  test('external work wakes a selected Android pet without hijacking DSH controls', () {
    const pet = PetState(packId: 'deepy-whale', foreground: false, quiet: true, fade: false);
    const native = PetState(packId: 'whale-girl', active: true, target: PetTarget(host, 'one'));
    for (final backend in ['codex', 'acp:agy']) {
      for (final kind in [LiveKind.running, LiveKind.waiting]) {
        final live = LiveActivity(kind: kind, title: 'Проверка', text: 'Идёт работа', chip: 'Работа',
            publicText: 'Работа', mood: PetStateName.working, target: const PetTarget(host, 'one'), backendId: backend);
        final active = outsidePetState(pet, live);
        expect(active.toMap()['active'], isTrue);
        expect(active.foreground, isFalse);
        expect(active.packId, 'deepy-whale');
        expect(active.quiet, isTrue);
        expect(active.fade, isFalse);
        expect(active.state, kind == LiveKind.waiting ? PetStateName.notification : PetStateName.working);
        expect(active.canStop, isFalse);
        expect(active.target, isNull);
        expect(outsidePetState(native, live), same(native));
        expect(outsidePetState(const PetState(), live).packId, noPetId);
      }
    }
    expect(outsidePetState(pet, null), same(pet));
  });

  test('leaving the active chat preserves its live target until it finishes', () {
    LiveActivity? overview(List<AgentLiveSession> sessions) => taskOverview(
      primary: null, current: null, host: host, sessions: sessions, names: names, runs: const [], remembered: {},
    );
    final background = overview(const [external])!;
    expect(background.title, 'Проверка');
    expect(background.target, const PetTarget(host, 'one'));
    expect(background.backendId, 'codex');
    expect(overview(const []), isNull);
  });
}
