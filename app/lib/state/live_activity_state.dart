// Keeps the live activity (lib/notify/live_activity.dart) fed: the global pet
// state in words, pushed to `dsh/notify` whenever it changes.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dsh_client/dsh_client.dart' show AgentLiveSession;

import '../l10n/l10n.dart';
import '../pets/pet_mood.dart' show PetRun;
import 'agent_live_state.dart';
import 'notification_titles.dart';
import 'unified_chat_metadata.dart';
import '../notify/live_activity.dart';
import '../notify/live_art.dart';
import '../pets/pet_signals.dart';
import '../pets/pet_state.dart';
import 'agent_backend_state.dart';
import 'android_features.dart';
import 'appearance_state.dart';
import 'hosts_state.dart';
import 'locale_state.dart';
import 'notify_state.dart';

export '../notify/live_activity.dart';

/// Titles seen running or focused, so a finished conversation keeps its name.
final _liveTitlesProvider = Provider<Map<PetTarget, String>>((ref) => <PetTarget, String>{});

String _externalEngineLabel(String backendId) => switch (backendId) {
  'codex' => 'Codex',
  'acp:agy' => 'Google Antigravity',
  _ => backendId,
};

final _externalLiveSnapshotProvider = Provider<
  ({
    bool running,
    bool waitingApproval,
    bool waitingQuestion,
    String backendId,
    String? sessionId,
    String? title,
    DateTime? since,
  })
>((ref) {
  final view = ref.watch(
    agentChatProvider.select(
      (v) => (
        running: v.running,
        waitingApproval: v.approvals.isNotEmpty,
        waitingQuestion: v.questions.isNotEmpty,
        backendId: v.backendId,
        sessionId: v.sessionId,
        title: v.title,
        since: v.turns.lastOrNull?.start ?? v.pending?.time,
      ),
    ),
  );
  return view;
});

LiveActivity? _externalLiveActivityOf(
  ({
    bool running,
    bool waitingApproval,
    bool waitingQuestion,
    String backendId,
    String? sessionId,
    String? title,
    DateTime? since,
  }) ext,
  HostRef host,
) {
  final waiting = ext.waitingApproval || ext.waitingQuestion;
  if (!ext.running && !waiting) return null;
  final l10n = appL10n;
  final rawTitle = ext.title?.trim();
  final title = (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : _externalEngineLabel(ext.backendId);
  final target = (ext.sessionId != null && ext.sessionId!.isNotEmpty) ? PetTarget(host, ext.sessionId!) : null;
  if (waiting) {
    final question = ext.waitingQuestion && !ext.waitingApproval;
    return LiveActivity(
      kind: LiveKind.waiting,
      title: title,
      text: question ? l10n.commonWaitingAnswer : l10n.commonWaitingApproval,
      chip: question ? l10n.liveChipQuestion : l10n.liveChipApproval,
      focusChip: question ? l10n.liveFocusChipQuestion : l10n.liveFocusChipApproval,
      publicText: l10n.livePublicWaiting,
      mood: PetStateName.notification,
      since: ext.since,
      target: target,
      backendId: ext.backendId,
      hasActiveRuns: true,
    );
  }
  return LiveActivity(
    kind: LiveKind.running,
    title: title,
    text: l10n.liveWorking,
    chip: l10n.liveChipWorking,
    focusChip: l10n.liveFocusChipWorking,
    publicText: l10n.livePublicRunning,
    mood: PetStateName.working,
    since: ext.since,
    target: target,
    backendId: ext.backendId,
    hasActiveRuns: true,
  );
}

/// What the live activity shows now; null: nothing. Reads the pet's own
/// signals, so it sees exactly what the pet sees, and falls back to the
/// active external agent chat (Codex / Google Antigravity) when running.
final liveActivityProvider = Provider<LiveActivity?>((ref) {
  ref.watch(appLanguageProvider);
  final signals = ref.watch(petSignalsProvider);
  final titles = ref.watch(_liveTitlesProvider);
  learnLiveTitles(titles, signals.runs, focus: signals.focus);
  final prefs = ref.watch(notifyPrefsProvider);
  final dsh = liveActivityOf(
    pet: ref.watch(petStateProvider),
    runs: signals.runs,
    pending: signals.pending,
    focus: signals.focus,
    titles: titles,
    showDone: prefs.done,
    showFailed: prefs.failed,
  );
  final ext = ref.watch(_externalLiveSnapshotProvider);
  final host = ref.watch(activeHostProvider);
  final external = _externalLiveActivityOf(ext, host);
  final primary = dsh != null && (dsh.kind == LiveKind.running || dsh.kind == LiveKind.waiting) ? dsh : external ?? dsh;
  if (ref.watch(operatingSystemProvider) != 'android') return primary;
  final live = ref.watch(agentLiveProvider);
  return taskOverview(
    primary: primary,
    runs: signals.runs,
    remembered: titles,
    host: host,
    current: external,
    sessions: live.isReloading ? const [] : live.value ?? const [],
    names: ref.watch(notificationTitlesProvider),
  );
});

/// What `dsh/notify` is told: off with notifications or the switch, else the
/// activity and the pet whose pictures it uses.
final livePushProvider = Provider<LivePush>((ref) {
  ref.watch(appLanguageProvider);
  final os = ref.watch(operatingSystemProvider);
  final enabled = ref.watch(notifyPrefsProvider.select((p) => p.enabled && p.live));
  final activity = enabled ? ref.watch(liveActivityProvider) : null;
  final ext = enabled ? ref.watch(_externalLiveSnapshotProvider) : null;
  final hasActiveRuns = enabled
      ? (activity?.hasActiveRuns ??
            (ext?.running == true || ref.watch(petSignalsProvider.select((s) => s.runs.isNotEmpty))))
      : false;
  final target = activity?.target;
  final extCanStop =
      ext != null &&
      ext.running &&
      activity?.backendId == ext.backendId &&
      target != null &&
      target.sessionId == ext.sessionId;
  final canStop = os == 'android'
      ? (extCanStop || activity?.backendId == null && ref.watch(petStateProvider.select((s) => s.canStop && target != null && s.target == target)))
      : null;
  final accentArgb = os == 'android' ? ref.watch(accentProvider).seed.toARGB32() : null;
  final locale = AppLocale.current.languageCode;
  return LivePush(
    enabled: enabled,
    packId: ref.watch(petStateProvider.select((s) => s.packId == noPetId ? null : s.packId)),
    activity: activity,
    focusChip: activity?.focusChip,
    requestId: activity?.requestId,
    approveLabel: activity?.approveLabel,
    declineLabel: activity?.declineLabel,
    hasActiveRuns: hasActiveRuns,
    canStop: canStop,
    accentArgb: accentArgb,
    badgeCount: activity?.badgeCount,
    locale: locale,
  );
});

/// What iOS draws besides the [LivePush]: the theme's accent (light, dark),
/// locale, and whether 停止 can work, which is when the floating pet's own stop
/// can ([PetState.canStop]) and the card is about the pet's conversation.
typedef IosLive = ({LivePush push, int tint, int tintDark, bool canStop, String locale});

final iosLiveProvider = Provider<IosLive>((ref) {
  ref.watch(appLanguageProvider);
  final push = ref.watch(livePushProvider);
  final accent = ref.watch(accentProvider);
  final target = push.activity?.target;
  final canStop = ref.watch(petStateProvider.select((s) => s.canStop && target != null && s.target == target));
  return (
    push: push,
    tint: accent.seed.toARGB32(),
    tintDark: accent.seedDark.toARGB32(),
    canStop: canStop,
    locale: AppLocale.current.languageCode,
  );
});

/// Watch it to keep the live activity fed (with the pet overlay's bridge, in
/// both 原生 and 网页 modes). Equal pushes are not sent twice.
final liveActivityBridgeProvider = Provider<void>((ref) {
  final os = ref.read(operatingSystemProvider);
  if (os == 'ios') {
    final sender = _IosLiveSender(ref);
    ref.listen<IosLive>(iosLiveProvider, (previous, next) {
      if (previous != next) sender.send(next);
    }, fireImmediately: true);
    return;
  }
  // Only OH owns an ordinary fallback here. Android keeps its original
  // native live-activity lifecycle and receives no extra disposal message.
  if (os == 'ohos') {
    final channel = ref.read(notifyChannelProvider);
    ref.onDispose(() => unawaited(channel.live(const LivePush(enabled: false))));
  }
  ref.listen<LivePush>(livePushProvider, (previous, next) {
    if (previous == next) return;
    unawaited(ref.read(notifyChannelProvider).live(next));
  }, fireImmediately: true);
});

/// One push at a time, in order: the still for an older state, slow to draw,
/// can't land on a newer one. Each picture crosses the channel once.
class _IosLiveSender {
  _IosLiveSender(this.ref);

  final Ref ref;
  Future<void> _tail = Future.value();
  final _arts = <String, LiveArt>{};
  String? _sent;

  void send(IosLive live) => _tail = _tail.then((_) => _send(live)).catchError((Object _) {});

  Future<void> _send(IosLive live) async {
    if (!ref.mounted) return;
    final push = live.push;
    final activity = push.activity, packId = push.packId;
    final art = push.enabled && activity != null && packId != null ? await _art(packId, activity.mood) : null;
    if (!ref.mounted) return;
    final l10n = appL10n;
    await ref.read(notifyChannelProvider).liveWith(push, {
      'tint': live.tint,
      'tintDark': live.tintDark,
      'canStop': live.canStop,
      'locale': live.locale,
      'hasActiveRuns': push.hasActiveRuns ?? activity?.hasActiveRuns ?? false,
      'requestId': ?activity?.requestId,
      'approveLabel': ?activity?.approveLabel,
      'declineLabel': ?activity?.declineLabel,
      'badgeCount': ?activity?.badgeCount,
      'labels': {'stop': l10n.liveStop, 'stale': l10n.liveStale},
      // Null says so: native keeps extras a push leaves out, so the last pet's
      // picture would otherwise stay on a pet that has none.
      'artKey': art?.key,
      'artPixel': art?.pixelArt ?? false,
      if (art != null && art.key != _sent) 'art': art.png,
    });
    if (art != null) _sent = art.key;
  }

  Future<LiveArt?> _art(String packId, PetStateName mood) async {
    try {
      final pack = await ref.read(petPackProvider(packId).future);
      // The pack object, not its id: a pet brought again under the same id is new.
      final key = '${identityHashCode(pack)}/${mood.name}';
      if (_arts[key] case final art?) return art;
      final art = await liveArtOf(pack, mood, ref.read(petAssetBundleProvider));
      if (art == null) return null;
      if (_arts.length >= 16) _arts.remove(_arts.keys.first);
      return _arts[key] = art;
    } on Object {
      return null;
    }
  }
}

/// What the phone offers; re-read with `ref.invalidate` when the app comes back.
final liveSystemStatusProvider = FutureProvider<LiveSystemStatus>(
  (ref) => ref.watch(notifyChannelProvider).liveStatus(fresh: true),
);

/// Count each running session once, but group subagents and handoffs by visible chat.
LiveActivity? taskOverview({
  required LiveActivity? primary,
  required List<PetRun> runs,
  required Map<PetTarget, String> remembered,
  required HostRef host,
  required LiveActivity? current,
  required List<AgentLiveSession> sessions,
  required NotificationTitles names,
}) {
  final l10n = appL10n;
  final tasks = <UnifiedChatKey>{};
  final rows = <UnifiedChatKey, String>{};
  final waiting = <UnifiedChatKey>{};
  void add(UnifiedChatKey task, UnifiedChatKey chat, String? title, {bool needsReply = false}) {
    tasks.add(task);
    final origin = names.origin(chat);
    final name = names.taskTitle(chat, title, fallback: rows[origin]);
    rows[origin] = name.replaceAll(RegExp(r'[\r\n]+'), ' ');
    if (needsReply) waiting.add(origin);
  }

  for (final run in runs) {
    final root = PetTarget(run.host, run.root);
    add(UnifiedChatKey(run.host, null, run.sessionId), UnifiedChatKey(run.host, null, run.root),
        remembered[root] ?? run.title);
  }
  LiveActivity? background;
  for (final session in sessions) {
    if (session.status != 'running' && session.status != 'requires-action') continue;
    final key = UnifiedChatKey(host, session.backendId, session.sessionId);
    final pending = session.status == 'requires-action';
    add(key, key, session.title, needsReply: pending);
    background ??= _externalLiveActivityOf((
      running: !pending, waitingApproval: pending, waitingQuestion: false,
      backendId: session.backendId, sessionId: session.sessionId, title: session.title,
      since: session.startedAt ?? session.lastActive,
    ), host);
  }
  if (current?.target case final target?) {
    final key = UnifiedChatKey(target.host, current!.backendId, target.sessionId);
    add(key, key, current.title == _externalEngineLabel(current.backendId!) ? null : current.title,
        needsReply: current.kind == LiveKind.waiting);
  }
  final active = primary?.kind == LiveKind.running || primary?.kind == LiveKind.waiting;
  final base = active ? primary : background ?? primary;
  if (base == null || base.target == null) return base;
  final key = UnifiedChatKey(base.target!.host, base.backendId, base.target!.sessionId);
  final origin = names.origin(key);
  if (base.kind == LiveKind.waiting && !rows.containsKey(origin)) add(key, key, base.title, needsReply: true);
  if (rows.isEmpty || !rows.containsKey(origin)) return base;
  final summary = l10n.liveTaskSummary(tasks.length, rows.length);
  final lines = [
    for (final id in [origin, ...rows.keys.where((k) => k != origin)])
      if (waiting.contains(id)) '${rows[id]} — ${id == origin ? base.text : l10n.livePublicWaiting}'
      else rows[id]!,
  ];
  return LiveActivity(
    kind: base.kind,
    title: rows[origin]!,
    text: [summary, if (rows.length > 1) ...lines else base.text].join('\n'),
    chip: base.chip, publicText: base.publicText, mood: base.mood, since: base.since,
    target: base.target, backendId: base.backendId, eventId: base.eventId, focusChip: base.focusChip,
    requestId: base.requestId, approveLabel: base.approveLabel, declineLabel: base.declineLabel,
    hasActiveRuns: true, badgeCount: rows.length - 1,
  );
}
