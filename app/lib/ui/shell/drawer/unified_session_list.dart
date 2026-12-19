import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/agent_known_state.dart';
import '../../../state/drawer_view_state.dart';
import '../../../state/hosts_state.dart';
import '../../../state/read_list_identity.dart';
import '../../../state/session_list_refresh.dart';
import '../../../state/session_deletion_state.dart';
import '../../../state/sessions_state.dart';
import '../../../state/unified_agent_backends.dart';
import '../../../state/unified_chat_metadata.dart';
import '../../../state/logical_conversation.dart';

import '../../../state/workspaces_state.dart';
import '../../common/empty_view.dart';
import '../../features/feature_format.dart' show formatWhen;
import '../../theme/app_icons.dart';
import '../../workspace/text_prompt.dart';
import '../sessions_drawer.dart' show sessionSelectionColor, sessionTitle;
import 'agent_session_list.dart';
import 'session_tile.dart';

export '../../../state/unified_agent_backends.dart' show unifiedExternalChatEngines;

class UnifiedDrawerRow {
  const UnifiedDrawerRow({
    required this.key,
    required this.title,
    required this.engine,
    required this.at,
    this.pinned = false,
    this.pinnedAt,
    this.running = false,
    this.current = false,
    this.external,
    this.nativeSession,
    this.logicalOrigin,
  });

  final UnifiedChatKey key;
  final String title;
  final String engine;
  // The time reported by the source. Unknown times stay unknown.
  final DateTime? at;
  final bool pinned;
  final DateTime? pinnedAt;
  final bool running;
  final bool current;
  final AgentSessionSummary? external;
  final SessionSummary? nativeSession;
  final UnifiedChatKey? logicalOrigin;
  UnifiedChatKey get identity => logicalOrigin ?? key;
}

List<UnifiedDrawerRow> sortUnifiedDrawerRows(Iterable<UnifiedDrawerRow> rows) => [...rows]
  ..sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    int newestFirst(DateTime? a, DateTime? b) => b == null ? (a == null ? 0 : -1) : (a == null ? 1 : b.compareTo(a));
    if (a.pinned) {
      final pin = newestFirst(a.pinnedAt, b.pinnedAt);
      if (pin != 0) return pin;
    }
    final activity = newestFirst(a.at, b.at);
    if (activity != 0) return activity;
    final hostKind = a.key.host.kind.index.compareTo(b.key.host.kind.index);
    if (hostKind != 0) return hostKind;
    final host = a.key.host.id.compareTo(b.key.host.id);
    if (host != 0) return host;
    final engine = (a.key.agentEngine ?? '').compareTo(b.key.agentEngine ?? '');
    return engine == 0 ? a.key.sessionId.compareTo(b.key.sessionId) : engine;
  });

String unifiedDrawerEngineLabel(String? id) => switch (id) {
  null => appL10n.agentBackendDsh,
  'codex' => 'Codex',
  'acp:agy' => 'Google Antigravity',
  _ => id,
};

/// Opens a same-host row by switching engine first, then the exact saved ID.
/// No await in between: another row tap cannot replace the destination.
bool openDrawerChat(WidgetRef ref, UnifiedChatKey key, {AgentSessionSummary? external}) {
  if (ref.read(activeHostProvider) != key.host) return false;
  final engine = key.agentEngine;
  if (engine == null) {
    final scope = ref.read(drawerScopeProvider);
    if (scope?.sessions.any((s) => s.sessionId == key.sessionId) != true) {
      // A freshly created DSH session can be intentionally absent from the
      // Host's nonblank catalogue until its first send. The owner-scoped
      // logical commit already proved the exact destination and directory.
      final group = visibleLogicalConversations(ref.read(logicalConversationsProvider))
          ?.where((row) => row.current == key)
          .firstOrNull;
      if (group == null || ref.read(readListLiveConnectionProvider) == null) return false;
      final folder = ref.read(selectedWorkspaceProvider)?.path;
      if (folder != null && !sameSwitchDirectory(folder, group.cwd)) return false;
    }
  } else if (external?.id != key.sessionId ||
      ref.read(readListLiveConnectionProvider)?.client.canReachAgentBackends != true) {
    return false;
  }

  if (ref.read(agentBackendChoiceProvider) != engine) {
    unawaited(ref.read(agentBackendChoiceProvider.notifier).select(engine));
  }
  if (ref.read(activeHostProvider) != key.host || ref.read(activeAgentBackendProvider) != engine) return false;

  if (engine == null) {
    ref.read(currentSessionProvider.notifier).select(key.sessionId);
  } else {
    unawaited(ref.read(agentChatProvider.notifier).resume(external!));
  }
  return true;
}

class UnifiedSessionList extends ConsumerStatefulWidget {
  const UnifiedSessionList({super.key, required this.onClose, this.onDshActions});
  final VoidCallback onClose;
  final void Function(SessionSummary session)? onDshActions;

  @override
  ConsumerState<UnifiedSessionList> createState() => _UnifiedSessionListState();
}

class _UnifiedSessionListState extends ConsumerState<UnifiedSessionList> {
  var _shown = false;
  Object? _lastScope;
  Object? _lastFetch;
  Object _scopeToken = Object();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final host = ref.watch(activeHostProvider);
    final identity = ref.watch(readListIdentityProvider);
    final connection = ref.watch(readListLiveConnectionProvider);
    final workspace = ref.watch(selectedWorkspaceProvider);
    final prefs = ref.watch(workspacePrefsProvider);
    final scope = ref.watch(drawerScopeProvider);
    final sessions = ref.watch(sessionsProvider);
    final known = ref.watch(knownAgentsProvider);
    final backend = ref.watch(activeAgentBackendProvider);
    final metadata = ref.watch(unifiedChatMetadataProvider).value ?? const <UnifiedChatKey, UnifiedChatMetadata>{};
    final organization = ref.watch(drawerOrganizationProvider);
    final current = ref.watch(currentSessionProvider);
    final versions = ref.watch(drawerReplyVersionsProvider);
    final visible = TickerMode.valuesOf(context).enabled;
    final shown = visible && ModalRoute.isCurrentOf(context) != false;
    final waitingForWorkspace = !prefs.loaded || (prefs.selected != null && workspace == null);
    final detection = visible ? ref.watch(unifiedAgentBackendsProvider) : null;
    final detected = detection?.asData?.value;
    final activeEngines = <String>{if (backend != null) backend};
    if (detected == null) {
      activeEngines.addAll(known.where((agent) => !agent.signInMissing).map((agent) => agent.id));
    } else {
      activeEngines.addAll(
        detected.backends
            .where((agent) => agent.installed && !agent.stale && !agent.signInMissing)
            .map((agent) => agent.id),
      );
    }
    final engines = waitingForWorkspace ? const <String>[] : unifiedExternalChatEngines;
    final args = <AgentSessionListScope>[for (final id in engines) (backend: id, cwd: workspace?.path)];
    final refreshable = [
      for (final a in args)
        if (activeEngines.contains(a.backend)) a,
    ];
    final interactionScope = (host, identity, workspace?.path);
    final fetchScope = (interactionScope, connection, refreshable.map((a) => a.backend).join(','));
    final fetchChanged = fetchScope != _lastFetch;
    if (interactionScope != _lastScope) _scopeToken = Object();
    final token = _scopeToken;
    final externalStates = {for (final arg in args) arg: ref.watch(agentSessionsProvider(arg))};
    final needsInitialLoad = [
      for (final arg in refreshable)
        if (connection != null &&
            !externalStates[arg]!.loaded &&
            !externalStates[arg]!.refreshing &&
            !externalStates[arg]!.failed)
          arg,
    ];
    if (shown) {
      ref.watch(sessionListRefreshProvider(SessionArchiveFilter.active));
      if (!_shown || fetchChanged || needsInitialLoad.isNotEmpty) {
        final targets = (!_shown || fetchChanged) ? refreshable : needsInitialLoad;
        scheduleMicrotask(() {
          if (!mounted || !_shown || _lastFetch != fetchScope || !identical(_scopeToken, token)) return;
          for (final arg in targets) {
            ref.read(agentSessionsProvider(arg).notifier).refreshIfStale();
          }
        });
      }
    }
    _shown = shown;
    _lastScope = interactionScope;
    _lastFetch = fetchScope;

    // A newly assigned real ID (e.g. after a handoff) or a completed turn
    // changes only that engine's catalogue. Refresh behind existing rows.
    ref.listen(agentChatProvider.select(agentListChatSignal), (was, next) {
      if (!unifiedExternalChatEngines.contains(next.engine) || !agentListChatChanged(was, next)) return;
      final cwd = workspace?.path;
      final notifier = ref.read(agentSessionsProvider((backend: next.engine, cwd: cwd)).notifier);
      if (_shown) {
        notifier.refreshSoon();
      } else {
        notifier.markStale();
      }
      if (cwd != null) ref.read(agentSessionsProvider((backend: next.engine, cwd: null)).notifier).markStale();
    });

    final dsh = scope?.sessions ?? const <SessionSummary>[];
    final seen = <UnifiedChatKey>{};
    final groups =
        visibleLogicalConversations(ref.watch(logicalConversationsProvider)) ?? const <LogicalConversation>[];
    final rawRows = [
      for (final s in versions?.collapse(dsh) ?? dsh)
        UnifiedDrawerRow(
          key: UnifiedChatKey(host, null, s.sessionId),
          title: sessionTitle(s, metadata: metadata[UnifiedChatKey(host, null, s.sessionId)]),
          engine: unifiedDrawerEngineLabel(null),
          at: s.updatedAt.millisecondsSinceEpoch > 0 ? s.updatedAt : null,
          pinned: organization.isPinned(s.sessionId),
          pinnedAt: metadata[UnifiedChatKey(host, null, s.sessionId)]?.pinnedAt,
          running: s.running,
          nativeSession: s,
          current: backend == null && s.sessionId == current,
        ),
      for (final arg in args)
        for (final row in ref.watch(agentSessionRowsByEngineProvider((arg, visible))))
          externalUnifiedDrawerRow(
            host,
            arg.backend!,
            row,
            metadata[UnifiedChatKey(host, arg.backend, row.session.id)],
          ),
    ];
    final aliases = <UnifiedChatKey>{for (final group in groups) ...group.parts};
    final rows = sortUnifiedDrawerRows([
      for (final row in rawRows)
        if (!aliases.contains(row.key)) row,
      for (final group in groups)
        if (group.current.host == host && (workspace == null || sameSwitchDirectory(workspace.path, group.cwd)))
          () {
            final row = rawRows.where((row) => row.key == group.current).firstOrNull;
            final saved = metadata[group.origin];
            final at = DateTime.fromMillisecondsSinceEpoch(group.date), rowAt = row?.at;
            return UnifiedDrawerRow(
              key: group.current,
              logicalOrigin: group.origin,
              title: saved?.titleFor(group.title) ?? group.title,
              engine: unifiedDrawerEngineLabel(group.current.agentEngine),
              at: rowAt == null || rowAt.isBefore(at) ? at : rowAt,
              pinned: saved?.isPinnedOverride ?? group.pinned,
              pinnedAt: saved?.pinnedAt,
              running: row?.running ?? false,
              current:
                  group.current.agentEngine == backend &&
                  group.current.sessionId == (backend == null ? current : ref.read(agentChatProvider).sessionId),
              nativeSession: row?.nativeSession,
              external:
                  row?.external ??
                  (group.current.agentEngine == null
                      ? null
                      : AgentSessionSummary(id: group.current.sessionId, title: group.title, cwd: group.cwd)),
            );
          }(),
    ]).where((row) => seen.add(row.identity)).toList();
    final failed =
        sessions.hasError || detection?.hasError == true || refreshable.any((a) => externalStates[a]!.failed);
    final loading =
        sessions.isLoading ||
        detection?.isLoading == true ||
        waitingForWorkspace ||
        refreshable.any((a) => !externalStates[a]!.loaded && !externalStates[a]!.failed);
    Future<void> refresh() async {
      if (!mounted || _lastFetch != fetchScope || !identical(_scopeToken, token)) return;
      if (detection?.hasError == true) ref.invalidate(unifiedAgentBackendsProvider);
      await Future.wait([
        ref.read(sessionsProvider.notifier).refresh(),
        for (final arg in refreshable) ref.read(agentSessionsProvider(arg).notifier).refresh(),
      ]);
    }

    final children = <Widget>[
      if (rows.any((r) => r.pinned)) Semantics(header: true, child: DrawerEyebrow(l10n.unifiedSessionsPinned)),
      for (final row in rows.where((r) => r.pinned)) _tile(row, identity, token),
      if (rows.any((r) => r.pinned) && rows.any((r) => !r.pinned))
        Semantics(header: true, child: DrawerEyebrow(l10n.unifiedSessionsUnpinned)),
      for (final row in rows.where((r) => !r.pinned)) _tile(row, identity, token),
      if (failed)
        EmptyView(
          compact: true,
          icon: AppIcons.offline,
          title: l10n.unifiedSessionsLoadFailed,
          actionLabel: l10n.commonRetry,
          onAction: () => unawaited(refresh()),
        )
      else if (rows.isEmpty && !loading)
        Padding(padding: const EdgeInsets.all(16), child: Text(l10n.agentBackendHistoryEmpty)),
    ];
    if (children.isEmpty) return const AgentSessionSkeleton();
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.builder(
        key: PageStorageKey(('unified-chats', host, workspace?.path)),
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: children.length,
        findChildIndexCallback: (key) {
          final index = children.indexWhere((widget) => widget.key == key);
          return index < 0 ? null : index;
        },
        itemBuilder: (_, i) => children[i],
      ),
    );
  }

  UnifiedSessionTile _tile(UnifiedDrawerRow row, Object? identity, Object token) {
    final live = ref.read(readListLiveConnectionProvider);
    bool currentScope() =>
        mounted &&
        identical(_scopeToken, token) &&
        ref.read(activeHostProvider) == row.key.host &&
        ref.read(readListIdentityProvider) == identity &&
        // A paired computer has no durable offline account proof.
        (row.key.host.kind != HostKind.computer ||
            (live != null && identical(ref.read(readListLiveConnectionProvider), live)));
    final native = row.logicalOrigin == null ? row.nativeSession : null;
    bool nativeActionsAllowed() {
      if (!currentScope() || live == null || !identical(ref.read(readListLiveConnectionProvider), live)) return false;
      final scope = ref.read(drawerScopeProvider);
      return native != null && scope?.readOnly == false && scope!.sessions.any((s) => s.sessionId == native.sessionId);
    }

    final nativeCallback = widget.onDshActions;
    final actionScope = native == null ? currentScope : nativeActionsAllowed;
    return UnifiedSessionTile(
      key: ValueKey(row.identity),
      actionsEnabled: native == null || nativeActionsAllowed(),
      canOpenActions: actionScope,
      onOpenActions: native == null || nativeCallback == null
          ? null
          : () {
              if (!nativeActionsAllowed()) return;
              final current = ref
                  .read(drawerScopeProvider)!
                  .sessions
                  .firstWhere((s) => s.sessionId == native.sessionId);
              nativeCallback(current);
            },
      row: row,
      onTap: () {
        if (!currentScope()) return;
        if (openDrawerChat(ref, row.key, external: row.external)) {
          widget.onClose();
        } else {
          ScaffoldMessenger.maybeOf(context)
              ?.showSnackBar(SnackBar(content: Text(context.l10n.unifiedSessionsOpenFailed)));
        }
      },
      onAction: (action) {
        if (actionScope()) unawaited(editUnifiedDrawerRow(context, ref, row, action, currentScope: actionScope));
      },
    );
  }
}

UnifiedDrawerRow externalUnifiedDrawerRow(
  HostRef host,
  String backend,
  AgentSessionRow row,
  UnifiedChatMetadata? meta,
) {
  final sourceTitle = row.session.title.trim().isEmpty ? appL10n.commonNewChat : row.session.title;
  return UnifiedDrawerRow(
    key: UnifiedChatKey(host, backend, row.session.id),
    engine: unifiedDrawerEngineLabel(backend),
    title: meta?.titleFor(sourceTitle) ?? sourceTitle,
    at: row.session.updatedAt,
    pinned: meta?.isPinned ?? false,
    pinnedAt: meta?.pinnedAt,
    running: row.running,
    current: row.current,
    external: row.session,
  );
}

enum UnifiedDrawerAction { rename, pin, unpin }

Future<void> editUnifiedDrawerRow(
  BuildContext context,
  WidgetRef ref,
  UnifiedDrawerRow row,
  UnifiedDrawerAction action, {
  required bool Function() currentScope,
}) async {
  final l10n = context.l10n;
  final owner = row.logicalOrigin == null && row.key.agentEngine == null ? captureSessionDeletionOwner(ref) : null;
  try {
    final String? title;
    if (action == UnifiedDrawerAction.rename) {
      title = await showTextPrompt(
        context,
        title: l10n.shellRenameChat,
        initial: row.title,
        hint: l10n.shellChatTitle,
        maxLength: 80,
      );
      if (title == null || title.trim().isEmpty || title.trim() == row.title) return;
    } else {
      title = null;
    }
    if (!context.mounted || !currentScope() || ref.read(activeHostProvider) != row.key.host) return;
    bool stillOwner() => context.mounted && currentScope() && (owner == null || owner.isCurrent(ref));
    if (!stillOwner()) return;
    final notifier = ref.read(unifiedChatMetadataProvider.notifier);
    if (title != null) {
      if (owner != null) {
        await ref.read(sessionsProvider.notifier).rename(row.key.sessionId, title);
        if (!stillOwner()) return;
      }
      await notifier.rename(row.identity, title);
      if (context.mounted) unawaited(SemanticsService.announce(title.trim(), Directionality.of(context)));
    } else {
      final pin = action == UnifiedDrawerAction.pin;
      // A DSH row may stand for several already pinned reply variants.
      final targets = row.logicalOrigin == null && row.key.agentEngine == null && !pin
          ? ref.read(drawerOrganizationProvider).pinTargets(row.key.sessionId).toList()
          : [row.key.sessionId];
      if (owner != null && ref.read(workspacesProvider).ready) {
        final registry = ref.read(workspacesProvider.notifier);
        for (final id in targets) {
          if (!stillOwner()) return;
          await (pin ? registry.pinSession(id) : registry.unpinSession(id));
        }
        if (!stillOwner()) return;
      }
      if (row.logicalOrigin case final origin?) {
        await notifier.setPinned(origin, pin);
      } else {
        await notifier.setPinnedBatch(targets.map((id) => UnifiedChatKey(row.key.host, row.key.agentEngine, id)), pin);
      }
      if (context.mounted) {
        unawaited(
          SemanticsService.announce(pin ? l10n.shellPinned : l10n.shellUnpin, Directionality.of(context)),
        );
      }
    }
  } catch (_) {
    if (!context.mounted || !currentScope()) return;
    final msg = switch (action) {
      UnifiedDrawerAction.rename => l10n.shellRenameFailed,
      UnifiedDrawerAction.pin => l10n.shellPinFailed,
      UnifiedDrawerAction.unpin => l10n.shellUnpinFailed,
    };
    unawaited(SemanticsService.announce(msg, Directionality.of(context)));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  } finally {
    owner?.close();
  }
}

class UnifiedSessionTile extends StatefulWidget {
  const UnifiedSessionTile({
    super.key,
    required this.row,
    required this.onTap,
    required this.onAction,
    this.actionsEnabled = true,
    this.canOpenActions,
    this.onOpenActions,
  });
  final UnifiedDrawerRow row;
  final VoidCallback onTap;
  final ValueChanged<UnifiedDrawerAction> onAction;
  final bool actionsEnabled;
  final bool Function()? canOpenActions;
  final VoidCallback? onOpenActions;

  @override
  State<UnifiedSessionTile> createState() => _UnifiedSessionTileState();
}

class _UnifiedSessionTileState extends State<UnifiedSessionTile> {
  final _menu = GlobalKey<PopupMenuButtonState<UnifiedDrawerAction>>();

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final onTap = widget.onTap;
    final actionLabel = context.l10n.unifiedSessionsMoreActions(row.title);
    void openActions() {
      if (!widget.actionsEnabled || widget.canOpenActions?.call() == false) return;
      final custom = widget.onOpenActions;
      if (custom != null) {
        custom();
      } else {
        _menu.currentState?.showButtonMenu();
      }
    }

    final hold = widget.actionsEnabled ? openActions : null;
    final l10n = context.l10n;
    final detail = [row.engine, if (row.at case final at?) formatWhen(at.toLocal())];
    final label = [
      row.title,
      ...detail,
      if (row.pinned) l10n.shellPinned,
      if (row.running) l10n.shellCurrentlyRunning,
    ].join(l10n.shellSemanticsSeparator);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            selected: row.current,
            label: label,
            onTap: onTap,
            onLongPress: hold,
            excludeSemantics: true,
            child: Material(
              color: row.current ? sessionSelectionColor(context) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                onLongPress: hold,
                onSecondaryTap: hold,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(detail.join(' · '), style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (hold != null)
          Semantics(
            button: true,
            label: actionLabel,
            onTap: hold,
            excludeSemantics: true,
            child: SizedBox.square(
              dimension: 48,
              child: widget.onOpenActions != null
                  ? IconButton(tooltip: actionLabel, icon: const Icon(Icons.more_vert), onPressed: hold)
                  : PopupMenuButton<UnifiedDrawerAction>(
                      key: _menu,
                      tooltip: actionLabel,
                      onSelected: (action) {
                        if (widget.canOpenActions?.call() != false) widget.onAction(action);
                      },
                      itemBuilder: (_) => widget.canOpenActions?.call() == false
                          ? const []
                          : [
                              PopupMenuItem(value: UnifiedDrawerAction.rename, child: Text(l10n.commonRename)),
                              PopupMenuItem(
                                value: row.pinned ? UnifiedDrawerAction.unpin : UnifiedDrawerAction.pin,
                                child: Text(row.pinned ? l10n.shellUnpin : l10n.commonPin),
                              ),
                            ],
                    ),
            ),
          ),
      ],
    );
  }
}
