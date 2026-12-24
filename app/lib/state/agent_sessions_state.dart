import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import 'agent_backend_state.dart';
import 'connection_state.dart' show HostConnection;
import 'hosts_state.dart';
import 'read_list_epoch.dart';
import 'read_list_identity.dart';

// A desktop's direct agent transport does not require dsh web. Remote
// connections still need the active host and live credentials to match.
final agentListConnectionProvider = Provider<HostConnection?>((ref) {
  if (ref.watch(activeHostProvider).isThisComputer) {
    return ref.watch(agentBackendsConnectionProvider);
  }
  return ref.watch(readListLiveConnectionProvider);
});

/// An external agent's saved sessions on the active Host, as last read.
@immutable
class AgentSessionsState {
  const AgentSessionsState({
    this.sessions = const [],
    this.loaded = false,
    this.refreshing = false,
    this.failed = false,
  });

  /// Newest first.
  final List<AgentSessionSummary> sessions;

  /// A list is in hand: the Host's, or the one kept from last time.
  final bool loaded;

  /// The Host is being asked.
  final bool refreshing;

  /// The last ask failed (what was in hand stays).
  final bool failed;
}

/// The saved sessions of the chat's agent on the active Host, in one folder
/// (the family's argument; null: every folder).
///
/// What was last read is there at once (kept in memory, and across launches
/// in the preferences). The Host is only asked when whoever shows the list
/// says so: as the drawer opens ([refreshIfStale]), a second after a turn
/// ends in front of it ([refreshSoon]) and on a pull ([refresh]). Never by
/// itself: for an ACP agent, reading its sessions starts it on the Host.
class AgentSessionsController extends Notifier<AgentSessionsState> {
  AgentSessionsController(this.scope);

  final AgentSessionListScope scope;
  String? get cwd => scope.cwd;

  static const _prefix = 'agent_sessions_v1';

  /// Rows kept of one list, and folders' lists kept of one agent.
  static const _keptRows = 100;
  static const _keptLists = 6;

  /// By [_id]: the lists as last read, and when the Host was last asked for
  /// each (absent: it has changed since, see [markStale]).
  static final _memory = <String, List<AgentSessionSummary>>{};
  static final _askedAt = <String, DateTime>{};

  /// How long a list is fresh enough for the drawer opening again.
  static const _fresh = Duration(seconds: 10);

  /// The list this build is of (null: there is none to read), and where it
  /// is kept.
  String? _id;
  String? _prefName;
  DshClient? _client;
  String _backend = '';
  Future<void>? _asking;
  Timer? _soon;
  int _generation = 0;

  @override
  AgentSessionsState build() {
    final generation = ++_generation;
    final connection = ref.watch(agentListConnectionProvider);
    final backend = scope.backend;
    final host = ref.watch(activeHostProvider);
    ref.onDispose(() => _soon?.cancel());
    _asking = null;
    _soon?.cancel();
    _client = connection?.client.canReachAgentBackends == true
        ? connection!.client
        : null;
    _backend = backend ?? '';
    if (backend == null) {
      _id = null;
      return const AgentSessionsState(loaded: true);
    }
    final identity = host.isLocal ? null : ref.watch(readListIdentityProvider);
    if (!host.isLocal) ref.watch(readListCredentialEpochProvider);
    // The old remote keys are not proof of which account supplied their rows.
    // The same device can retain its existing local history cache; remote
    // cache entries are reused only with a matching identity.
    final name = _prefName = host.isLocal
        ? '$_prefix.${host.kind.name}.${host.id}.$backend'
        : identity == null
        ? null
        : 'agent_sessions_v2.${host.kind.name}.${host.id}.${identity.digest}.$backend';
    final id = _id = name == null ? null : '$name\n${cwd ?? ''}';
    final kept = _memory[id];
    if (kept != null)
      return AgentSessionsState(
        sessions: kept,
        loaded: true,
        failed: _client == null,
      );
    if (name != null && id != null)
      unawaited(Future.microtask(() => _recall(id, name, generation)));
    return AgentSessionsState(failed: _client == null);
  }

  /// The list kept from the last launch.
  Future<void> _recall(String id, String name, int generation) async {
    try {
      final stored = (await SharedPreferences.getInstance()).getString(name);
      final rows = stored == null
          ? null
          : (jsonDecode(stored) as Map)[cwd ?? ''];
      if (!ref.mounted ||
          generation != _generation ||
          state.loaded ||
          rows is! Map)
        return;
      final sessions = [
        for (final row in rows['rows'] as List)
          AgentSessionSummary.fromJson(row),
      ];
      _memory[id] = sessions;
      state = AgentSessionsState(
        sessions: sessions,
        loaded: true,
        refreshing: state.refreshing,
        failed: state.failed,
      );
    } catch (_) {
      // No preferences here, or an unreadable value: the Host's list will do.
    }
  }

  /// Asks the Host (one ask at a time).
  Future<void> refresh() {
    final asking = _asking;
    if (asking != null) return asking;
    late final Future<void> mine;
    mine = _ask().whenComplete(() {
      if (identical(_asking, mine)) _asking = null;
    });
    return _asking = mine;
  }

  /// [refresh], unless the Host was asked a moment ago and nothing has
  /// happened since: the list coming into view. Always fetches when nothing is loaded yet.
  void refreshIfStale() {
    if (_client == null) return;
    final at = _askedAt[_id];
    if (!state.loaded ||
        state.failed ||
        at == null ||
        DateTime.now().difference(at) > _fresh)
      unawaited(refresh());
  }

  /// [refresh] in a second (what just happened has reached the agent's
  /// files): a turn ended in front of the list.
  void refreshSoon() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 1), () {
      if (ref.mounted) unawaited(refresh());
    });
  }

  /// A turn ended with the list out of sight: it is read when next shown.
  void markStale() => _askedAt.remove(_id);

  Future<void> _ask() async {
    final id = _id;
    final name = _prefName;
    final generation = _generation;
    final client = _client;
    final backend = _backend;
    if (client == null) return;
    if (!state.refreshing)
      state = AgentSessionsState(
        sessions: state.sessions,
        loaded: state.loaded,
        refreshing: true,
      );
    final lang = appL10n.localeName.startsWith('zh') ? 'zh' : 'en';
    try {
      final listed = await client.agentBackendSessions(
        backend,
        cwd: cwd,
        lang: lang,
      );
      if (!ref.mounted || generation != _generation) return;
      final sessions = [...listed]
        ..sort(
          (a, b) => (validAgentUpdatedAt(b.updatedAt) ?? DateTime(0)).compareTo(
            validAgentUpdatedAt(a.updatedAt) ?? DateTime(0),
          ),
        );
      if (id != null && name != null) {
        _memory[id] = sessions;
        // Stamp freshness only after this generation successfully lists its rows.
        _askedAt[id] = DateTime.now();
        unawaited(_keep(name, sessions));
      }
      state = AgentSessionsState(sessions: sessions, loaded: true);
    } catch (_) {
      if (!ref.mounted || generation != _generation) return;
      _askedAt.remove(id);
      state = AgentSessionsState(
        sessions: state.sessions,
        loaded: state.loaded,
        failed: true,
      );
    }
  }

  /// Into the preferences, beside this agent's other folders' lists.
  Future<void> _keep(String name, List<AgentSessionSummary> sessions) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(name);
      final lists = <String, Object?>{
        ...?(stored == null
            ? null
            : jsonDecode(stored) as Map<String, Object?>?),
      };
      lists[cwd ?? ''] = {
        'at': DateTime.now().millisecondsSinceEpoch,
        'rows': [
          for (final session in sessions.take(_keptRows))
            {
              'id': session.id,
              'title': session.title,
              'cwd': session.cwd,
              'updatedAt': ?validAgentUpdatedAt(session.updatedAt)?.millisecondsSinceEpoch,
              'model': ?session.model,
            },
        ],
      };
      // The folders looked at longest ago go.
      final byAge = lists.keys.toList()
        ..sort(
          (a, b) => ((lists[b] as Map)['at'] as int).compareTo(
            (lists[a] as Map)['at'] as int,
          ),
        );
      byAge.skip(_keptLists).forEach(lists.remove);
      await prefs.setString(name, jsonEncode(lists));
    } catch (_) {}
  }
}

typedef AgentSessionListScope = ({String? backend, String? cwd});

typedef AgentListChatSignal = ({String engine, String? id, bool running});

AgentListChatSignal agentListChatSignal(AgentChatView view) =>
    (engine: view.backendId, id: view.sessionId, running: view.running);

bool agentListChatChanged(
  AgentListChatSignal? before,
  AgentListChatSignal after,
) =>
    before != null &&
    after.id != null &&
    (after.engine != before.engine ||
        after.id != before.id ||
        before.running && !after.running);

final agentSessionsProvider = NotifierProvider.autoDispose
    .family<AgentSessionsController, AgentSessionsState, AgentSessionListScope>(
      AgentSessionsController.new,
    );

DateTime? validAgentUpdatedAt(DateTime? at) => at != null && at.millisecondsSinceEpoch > 0 ? at : null;
