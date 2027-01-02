import 'dart:async';
import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import 'agent_backend_state.dart';
import 'connection_state.dart' show HostConnection;
import 'drawer_view_state.dart' show normalizeWorkspacePath;
import 'hosts_state.dart';
import 'notify_state.dart' show appForegroundProvider;
import 'read_list_epoch.dart';
import 'read_list_identity.dart';
import 'workspaces_state.dart' show selectedWorkspaceProvider;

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

  static String _catalog(HostRef host, String backend) => '$_prefix.${host.kind.name}.${host.id}.$backend';

  /// A new branch can appear in the all-folders history and in a workspace.
  static void markCatalogStale(HostRef host, String backend) {
    final prefix = '${_catalog(host, backend)}${host.kind == HostKind.ssh ? '@' : '\n'}';
    _askedAt.removeWhere((id, _) => id.startsWith(prefix));
  }

  /// Rows kept of one list, and folders' lists kept of one agent.
  static const _keptRows = 100;
  static const _keptLists = 6;

  /// By [_id]: the lists as last read, and when the Host was last asked for
  /// each (absent: it has changed since, see [markStale]).
  static final _memory = <String, List<AgentSessionSummary>>{};
  static final _askedAt = <String, DateTime>{};
  static final _keepQueue = <String, Future<void>>{};

  /// How long a list is fresh enough for the drawer opening again.
  static const _fresh = Duration(seconds: 10);

  /// The list this build is of (null: there is none to read), and where it
  /// is kept.
  String? _id;
  String? _prefName;
  DshClient? _client;
  String _backend = '';
  bool _isLocal = false;
  bool _recalled = false;
  bool _fromHost = false;
  Future<void>? _asking;
  Map<String, AgentSessionSummary> _upsertsWhileRefreshing = {};
  Timer? _soon;
  KeepAliveLink? _bgKeepAlive;
  int _generation = 0;

  @override
  AgentSessionsState build() {
    final generation = ++_generation;
    final (:host, backend: scopeBackend, :client, :sshTarget) = ref.watch(agentHistoryScopeProvider);
    final backend = scope.backend ?? scopeBackend;
    final identity = host.isLocal ? null : ref.watch(readListIdentityProvider);
    if (!host.isLocal) ref.watch(readListCredentialEpochProvider);
    ref.onDispose(() {
      _soon?.cancel();
      _soon = null;
      _bgKeepAlive?.close();
      _bgKeepAlive = null;
    });
    _asking = null;
    _upsertsWhileRefreshing = {};
    _soon?.cancel();
    _soon = null;
    _bgKeepAlive = null;
    _recalled = false;
    _fromHost = false;
    _client = client?.canReachAgentBackends == true ? client : null;
    _isLocal = host.isLocal && _client != null;
    _backend = backend ?? '';
    if (backend == null || (_client == null && !host.isLocal && identity == null)) {
      _id = null;
      _prefName = null;
      _recalled = true;
      return const AgentSessionsState(loaded: true);
    }
    // Remote account-verified caches are keyed by verified identity so offline
    // reads stay strictly scoped to the matching account; otherwise use the
    // Host/SSH-target catalog key.
    String name;
    if (!host.isLocal && identity != null) {
      name = 'agent_sessions_v2.${host.kind.name}.${host.id}.${identity.digest}.$backend';
    } else {
      name = _catalog(host, backend);
      if (host.kind == HostKind.ssh) name += '@${sshTarget ?? 'unbound'}';
    }
    _prefName = name;
    final id = _id = '$name\n${cwd ?? ''}';
    final kept = _memory[id];
    if (kept != null) {
      _recalled = true;
      return AgentSessionsState(
        sessions: kept,
        loaded: true,
        failed: _client == null,
      );
    }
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
      if (!ref.mounted || generation != _generation) return;
      _recalled = true;
      if (_fromHost) return;
      final localRows = state.sessions;
      if (rows is! Map) {
        if (localRows.isNotEmpty) unawaited(_keep(name, localRows));
        return;
      }
      final recalled = [
        for (final row in rows['rows'] as List)
          AgentSessionSummary.fromJson(row),
      ];
      final sessions = localRows.isEmpty
          ? (recalled..sort(_compareAgentSessions))
          : _mergeAgentSessionLists(recalled, localRows);
      _memory[id] = sessions;
      if (!state.loaded || !_agentSessionsEqual(state.sessions, sessions)) {
        state = AgentSessionsState(
          sessions: sessions,
          loaded: true,
          refreshing: state.refreshing,
          failed: state.failed,
        );
      }
      if (localRows.isNotEmpty && !_agentSessionsEqual(recalled, sessions)) {
        unawaited(_keep(name, sessions));
      }
    } catch (_) {
      if (ref.mounted && generation == _generation) _recalled = true;
      // No preferences here, or an unreadable value: the Host's list will do.
    }
  }

  void _retainBackground() {
    _bgKeepAlive ??= ref.keepAlive();
  }

  void _releaseBackgroundIfIdle() {
    if (_soon != null || _asking != null) return;
    final link = _bgKeepAlive;
    _bgKeepAlive = null;
    link?.close();
  }

  /// Immediately inserts or updates [summary] in memory, state, and cache so
  /// newly created or active chats appear without waiting for the Host.
  void upsert(AgentSessionSummary summary) {
    final id = _id;
    final name = _prefName;
    if (id == null || name == null || summary.id.trim().isEmpty) return;
    if (cwd != null &&
        summary.cwd.isNotEmpty &&
        _normSessionFolder(summary.cwd) != _normSessionFolder(cwd)) {
      return;
    }
    final base = state.loaded
        ? state.sessions
        : (_memory[id] ?? const <AgentSessionSummary>[]);
    final next = _mergeAgentSessionLists(base, [summary]);
    final changed = !state.loaded || !_agentSessionsEqual(base, next);
    if (!changed) return;
    if (_asking != null) _upsertsWhileRefreshing[summary.id] = summary;
    _memory[id] = next;
    state = AgentSessionsState(
      sessions: next,
      loaded: true,
      refreshing: state.refreshing,
      failed: state.failed,
    );
    if (_recalled) {
      unawaited(_keep(name, next));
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
        DateTime.now().difference(at) > _fresh) {
      unawaited(refresh());
    } else if (cwd == null &&
        state.sessions.isNotEmpty &&
        _backend == ref.read(activeAgentBackendProvider) &&
        ref.read(agentHistoryFoldersProvider).counts.isEmpty) {
      _offerFolders(state.sessions);
    }
  }

  void _offerFolders(List<AgentSessionSummary> sessions) {
    final paths = <String, String>{}, counts = <String, int>{};
    for (final row in sessions) {
      final key = normalizeWorkspacePath(row.cwd);
      if (key == null) continue;
      final path = paths.putIfAbsent(key, () => row.cwd);
      counts[path] = (counts[path] ?? 0) + 1;
    }
    ref.read(agentHistoryFoldersProvider.notifier).update(counts);
  }

  /// Warms the cache in the background for a local host without permanently
  /// keeping the autoDispose provider alive after the fetch finishes.
  void warmUp() {
    if (_client == null || !_isLocal || _asking != null) return;
    final at = _askedAt[_id];
    final stale = !state.loaded ||
        state.failed ||
        at == null ||
        DateTime.now().difference(at) > _fresh;
    if (!stale) return;
    _retainBackground();
    unawaited(refresh().whenComplete(_releaseBackgroundIfIdle));
  }

  /// [refresh] in a second (what just happened has reached the agent's
  /// files): a turn ended in front of the list.
  void refreshSoon({bool keepAlive = false}) {
    _soon?.cancel();
    if (keepAlive) _retainBackground();
    _soon = Timer(const Duration(seconds: 1), () {
      _soon = null;
      if (!ref.mounted) return;
      unawaited(refresh().whenComplete(_releaseBackgroundIfIdle));
    });
  }

  /// A turn ended with the list out of sight: it is read when next shown.
  void markStale() => _askedAt.remove(_id);

  Future<void> _ask() async {
    final upserts = _upsertsWhileRefreshing = <String, AgentSessionSummary>{};
    final id = _id;
    final name = _prefName;
    final generation = _generation;
    final client = _client;
    final backend = _backend;
    if (client == null) return;
    if (!state.loaded && !state.refreshing) {
      state = AgentSessionsState(
        sessions: state.sessions,
        loaded: state.loaded,
        refreshing: true,
      );
    }
    final lang = appL10n.localeName.startsWith('zh') ? 'zh' : 'en';
    try {
      final listed = await client.agentBackendSessions(
        backend,
        cwd: cwd,
        lang: lang,
      );
      if (!ref.mounted || generation != _generation) return;
      _fromHost = true;
      final sessions = _mergeAgentSessionLists(listed, upserts.values);
      upserts.clear();
      final unchanged =
          state.loaded &&
          !state.failed &&
          _agentSessionsEqual(state.sessions, sessions);
      if (id != null && name != null) {
        _memory[id] = unchanged ? state.sessions : sessions;
        // Stamp freshness only after this generation successfully lists its rows.
        _askedAt[id] = DateTime.now();
        if (!unchanged) unawaited(_keep(name, sessions));
      }
      if (cwd == null && backend == ref.read(activeAgentBackendProvider)) {
        _offerFolders(sessions);
      }
      if (!unchanged) {
        state = AgentSessionsState(sessions: sessions, loaded: true);
      } else if (state.refreshing) {
        state = AgentSessionsState(sessions: state.sessions, loaded: true);
      }
    } catch (_) {
      if (!ref.mounted || generation != _generation) return;
      upserts.clear();
      _askedAt.remove(id);
      state = AgentSessionsState(
        sessions: state.sessions,
        loaded: state.loaded,
        failed: true,
      );
    }
  }

  /// Prune every cached view on this host only after the backend confirms.
  Future<void> remove(AgentSessionSummary session, {required bool delete}) async {
    final owner = ref;
    final client = _client;
    if (client == null) throw const DshTransportException('not connected');
    final name = _prefName;
    final channel = client.openAgentChannel();
    try {
      final sessionCwd = session.cwd.isEmpty ? null : session.cwd;
      if (delete) {
        await channel.deleteSession(_backend, session.id, cwd: sessionCwd);
      } else {
        await channel.archiveSession(_backend, session.id, cwd: sessionCwd);
      }
    } finally {
      unawaited(channel.dispose());
    }
    if (name == null) return;
    for (final key in _memory.keys.where((key) => key.startsWith('$name\n')).toList()) {
      _askedAt.remove(key);
      if (owner.mounted) _memory[key] = _memory[key]!.where((row) => row.id != session.id).toList();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!owner.mounted) return;
      final stored = prefs.getString(name);
      if (stored != null) {
        final lists = jsonDecode(stored) as Map;
        for (final list in lists.values) {
          (list['rows'] as List).removeWhere((row) => row['id'] == session.id);
        }
        await prefs.setString(name, jsonEncode(lists));
      }
    } catch (_) {
      // Loss of a local cache does not undo the host's change.
    }
  }

  /// Into the preferences, beside this agent's other folders' lists.
  /// Serialized per [name] so concurrent global (`cwd: null`) and folder saves
  /// never overwrite each other; the global list (`''`) is never evicted.
  Future<void> _keep(String name, List<AgentSessionSummary> sessions) {
    final folderKey = cwd ?? '';
    final snapshot = [
      for (final session in sessions.take(_keptRows))
        {
          'id': session.id,
          'title': session.title,
          'cwd': session.cwd,
          'updatedAt':
              ?validAgentUpdatedAt(session.updatedAt)?.millisecondsSinceEpoch,
          'model': ?session.model,
        },
    ];
    final prev = _keepQueue[name] ?? Future<void>.value();
    final next = prev.then<void>((_) {}, onError: (_) {}).then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final stored = prefs.getString(name);
        final lists = <String, Object?>{
          ...?(stored == null
              ? null
              : jsonDecode(stored) as Map<String, Object?>?),
        };
        lists[folderKey] = {
          'at': DateTime.now().millisecondsSinceEpoch,
          'rows': snapshot,
        };
        // Keep the all-folders cache ('') and evict only the oldest folders.
        final folders = lists.keys.where((k) => k.isNotEmpty).toList()
          ..sort(
            (a, b) => ((lists[b] as Map)['at'] as int).compareTo(
              (lists[a] as Map)['at'] as int,
            ),
          );
        folders.skip(_keptLists).forEach(lists.remove);
        await prefs.setString(name, jsonEncode(lists));
      } catch (_) {}
    });
    _keepQueue[name] = next;
    return next.whenComplete(() {
      if (identical(_keepQueue[name], next)) _keepQueue.remove(name);
    });
  }
}

String _normSessionFolder(String? path) =>
    (path ?? '').replaceAll(RegExp(r'[/\\]+$'), '');

int _compareAgentSessions(AgentSessionSummary a, AgentSessionSummary b) =>
    (validAgentUpdatedAt(b.updatedAt) ?? DateTime(0)).compareTo(
      validAgentUpdatedAt(a.updatedAt) ?? DateTime(0),
    );

bool _agentSessionsEqual(
  List<AgentSessionSummary> a,
  List<AgentSessionSummary> b,
) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.id != y.id ||
        x.title != y.title ||
        x.cwd != y.cwd ||
        x.model != y.model ||
        validAgentUpdatedAt(x.updatedAt)?.millisecondsSinceEpoch !=
            validAgentUpdatedAt(y.updatedAt)?.millisecondsSinceEpoch) {
      return false;
    }
  }
  return true;
}

AgentSessionSummary _mergeAgentSession(
  AgentSessionSummary? existing,
  AgentSessionSummary incoming,
) {
  final incomingAt = validAgentUpdatedAt(incoming.updatedAt);
  final existingAt = validAgentUpdatedAt(existing?.updatedAt);
  final mergedAt =
      incomingAt != null &&
          (existingAt == null || !incomingAt.isBefore(existingAt))
      ? incomingAt
      : existingAt;
  return AgentSessionSummary(
    id: incoming.id,
    title: incoming.title.trim().isNotEmpty
        ? incoming.title
        : (existing?.title ?? ''),
    cwd: incoming.cwd.isNotEmpty ? incoming.cwd : (existing?.cwd ?? ''),
    updatedAt: mergedAt,
    model: incoming.model ?? existing?.model,
  );
}

List<AgentSessionSummary> _mergeAgentSessionLists(
  List<AgentSessionSummary> base,
  Iterable<AgentSessionSummary> overlay,
) {
  final out = [...base];
  for (final item in overlay) {
    if (item.id.trim().isEmpty) continue;
    final at = out.indexWhere((s) => s.id == item.id);
    if (at < 0) {
      out.add(item);
    } else {
      out[at] = _mergeAgentSession(out[at], item);
    }
  }
  out.sort(_compareAgentSessions);
  return out;
}

/// Handles a newly created/switched chat or completed turn for [next.engine].
///
/// On a local host, immediately inserts/updates the chat in both the global
/// (`cwd: null`) and current folder caches and schedules a background refresh
/// so opening the drawer never waits on a cold catalogue fetch.
void handleAgentListChatChanged(
  WidgetRef ref,
  AgentListChatSignal? was,
  AgentListChatSignal next, {
  required String? cwd,
  required bool shown,
}) {
  final host = ref.read<HostRef>(activeHostProvider);
  final connection = ref.read<HostConnection?>(agentListConnectionProvider);
  final notifier = ref.read(
    agentSessionsProvider((backend: next.engine, cwd: cwd)).notifier,
  );
  final allNotifier = cwd != null
      ? ref.read(
          agentSessionsProvider((backend: next.engine, cwd: null)).notifier,
        )
      : notifier;
  final isLocal = host.isLocal && connection?.isLocal == true;
  if (isLocal && next.id != null) {
    final view = ref.read<AgentChatView>(agentChatProvider);
    if (view.backendId == next.engine && view.sessionId == next.id) {
      final turnAt = validAgentUpdatedAt(
        view.turns.lastOrNull?.end ?? view.turns.lastOrNull?.start,
      );
      final summary = AgentSessionSummary(
        id: next.id!,
        title: view.title ?? '',
        cwd: view.cwd ?? '',
        updatedAt:
            turnAt ??
            (was != null && was.running && !next.running
                ? DateTime.now()
                : null),
        model: view.model,
      );
      allNotifier.upsert(summary);
      if (cwd != null) notifier.upsert(summary);
    }
    allNotifier.refreshSoon(keepAlive: true);
    if (cwd != null) notifier.refreshSoon(keepAlive: true);
    return;
  }
  if (shown) {
    notifier.refreshSoon();
  } else {
    notifier.markStale();
  }
  if (cwd != null) allNotifier.markStale();
}

/// Background warm-up for Antigravity (`acp:agy`) session lists on a local
/// host right after connection and when returning to the foreground.
final agentSessionsWarmUpProvider = Provider<void>((ref) {
  final host = ref.watch<HostRef>(activeHostProvider);
  final connection = ref.watch<HostConnection?>(agentListConnectionProvider);
  final backend = ref.watch<String?>(activeAgentBackendProvider);
  final cwd = ref.watch<String?>(
    selectedWorkspaceProvider.select((w) => w?.path),
  );
  final foreground = ref.watch<bool>(appForegroundProvider);
  if (!host.isLocal ||
      connection == null ||
      !connection.isLocal ||
      !connection.client.canReachAgentBackends ||
      backend != 'acp:agy' ||
      !foreground) {
    return;
  }
  var active = true;
  ref.onDispose(() => active = false);
  Future.microtask(() {
    if (!active) return;
    ref
        .read(agentSessionsProvider((backend: backend, cwd: null)).notifier)
        .warmUp();
    if (cwd != null) {
      ref
          .read(agentSessionsProvider((backend: backend, cwd: cwd)).notifier)
          .warmUp();
    }
  });
});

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
