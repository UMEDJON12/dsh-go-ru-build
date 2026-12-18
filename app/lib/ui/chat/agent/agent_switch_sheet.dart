import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../diagnostics/secret_mask.dart';
import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/chat_state.dart';
import '../../../state/agent_settings_state.dart';
import '../../../state/read_list_identity.dart';
import '../../../state/logical_conversation.dart';
import '../../../state/unified_agent_backends.dart';
import '../../../state/draft_store.dart';
import '../../../state/hosts_state.dart';
import '../../../state/models_state.dart';
import '../../../state/sessions_state.dart';
import '../../../state/unified_chat_metadata.dart';
import '../../../state/workspaces_state.dart';
import '../../common/app_sheet.dart';
import '../../common/sheet_title_bar.dart';
import 'agent_handoff_sheet.dart' show agentHandoffText;
import 'agent_logical_history.dart';
import 'agent_mark.dart';

export '../../../state/logical_conversation.dart' show sameSwitchDirectory;

typedef AgentSwitchTarget = ({String? engine, String label});
typedef AgentSwitchResult = ({
  HostRef host,
  String? engine,
  String? sessionId,
  String label,
  bool configure,
  bool metadataSaved,
});

bool quickSwitchCandidate(AgentBackendInfo agent) =>
    unifiedExternalChatEngines.contains(agent.id) &&
    agent.installed &&
    !agent.stale &&
    agent.installVersion == null &&
    !agent.signInMissing;

bool readyQuickSwitchAgent(AgentBackendInfo agent, {String? probedAuth}) =>
    quickSwitchCandidate(agent) && (agent.apiKey != null || (probedAuth ?? agent.auth) == 'ok');

/// Some ACP adapters only report installation, not sign-in, in discovery.
/// A read-only check uses the same status endpoint as the login settings. It
/// never starts the login flow or loads a conversation.
final quickSwitchReadyBackendsProvider = FutureProvider.autoDispose<List<AgentBackendInfo>>((ref) async {
  final connection = ref.watch(readListLiveConnectionProvider);
  final backends = ref.watch(unifiedAgentBackendsProvider);
  if (backends.isLoading || backends.hasError) return const [];
  final client = connection?.client;
  final agents = backends.value?.backends.where(quickSwitchCandidate).toList() ?? const <AgentBackendInfo>[];
  if (client == null || !client.canReachAgentBackends) return const [];
  final needsProbe = agents.where((agent) => !readyQuickSwitchAgent(agent)).toList();
  if (needsProbe.isEmpty) return agents;
  final channel = client.openAgentChannel();
  try {
    final checked = await Future.wait(
      needsProbe.map((agent) async {
        try {
          final auth = await channel.backendAuthStatus(agent.id);
          return readyQuickSwitchAgent(agent, probedAuth: auth.auth) ? agent : null;
        } catch (_) {
          return null;
        }
      }),
    );
    return [
      for (final agent in agents)
        if (readyQuickSwitchAgent(agent) || checked.contains(agent)) agent,
    ];
  } finally {
    await channel.dispose();
  }
});

List<AgentSwitchTarget> quickSwitchTargets(
  L10n l10n, {
  required String? source,
  required bool dshReady,
  required Iterable<AgentBackendInfo> backends,
}) => [
  if (source != null && dshReady) (engine: null, label: l10n.agentBackendDsh),
  for (final engine in unifiedExternalChatEngines)
    if (engine != source && backends.any((agent) => agent.id == engine))
      (engine: engine, label: engine == 'codex' ? 'Codex' : 'Google Antigravity (ACP)'),
];

/// Reuse the handoff preview format; never include hidden thoughts or
/// attachments from a local transcript. The visible selection enters a draft
/// only and is only sent with the ordinary Send action in the destination.
AgentHandoff quickSwitchExcerpt(List<ChatItem> items) => AgentHandoff(
  userMessages: items
      .whereType<UserChatItem>()
      .map((item) => item.text)
      .where((text) => text.trim().isNotEmpty)
      .toList(),
  completed: items
      .whereType<AssistantChatItem>()
      .where((item) => !item.streaming && !item.interrupted && item.text.trim().isNotEmpty)
      .map((item) => item.text)
      .toList()
      .reversed
      .take(4)
      .toList()
      .reversed
      .toList(),
);

Future<AgentSwitchResult?> showQuickAgentSwitch(BuildContext context) => showAppSheet<AgentSwitchResult>(
  context,
  dismissal: SheetDismissal.button,
  isScrollControlled: true,
  builder: (_) => const _AgentSwitchSheet(),
);

class _AgentSwitchSheet extends ConsumerStatefulWidget {
  const _AgentSwitchSheet();

  @override
  ConsumerState<_AgentSwitchSheet> createState() => _AgentSwitchSheetState();
}

class _AgentSwitchSheetState extends ConsumerState<_AgentSwitchSheet> {
  late final _host = ref.read(activeHostProvider);
  late final _scope = ref.read(modelSelectionScopeProvider);
  late final _engine = ref.read(activeAgentBackendProvider);
  late final _agentConversation = _engine == null ? null : ref.read(agentChatProvider).conversation;
  late final _id = _engine == null ? ref.read(currentSessionProvider) : ref.read(agentChatProvider).sessionId;
  late final _workspace = ref.read(agentNewChatCwdProvider);
  late final _dshSelectionRevision = ref.read(currentSessionProvider.notifier).selectionRevision;
  AgentSwitchTarget? _target;
  Future<String>? _preview;
  var _includePin = false;
  var _busy = false;
  var _failed = false;

  bool get _current =>
      mounted &&
      _host == ref.read(activeHostProvider) &&
      identical(_scope, ref.read(modelSelectionScopeProvider)) &&
      _engine == ref.read(activeAgentBackendProvider) &&
      (_engine == null
          ? _id == ref.read(currentSessionProvider) &&
                _dshSelectionRevision == ref.read(currentSessionProvider.notifier).selectionRevision
          : _agentConversation == ref.read(agentChatProvider).conversation &&
                _id == ref.read(agentChatProvider).sessionId);

  bool get _safeToLeave {
    if (!_current) return false;
    if (_engine == null) {
      final id = _id;
      if (id == null) return true;
      final chat = ref.read(chatProvider(id));
      return !chat.loading && chat.controlReady && !chat.running && chat.pending.isEmpty;
    }
    final chat = ref.read(agentChatProvider);
    return !chat.loading && !chat.opening && !chat.running && chat.pending == null;
  }

  // A chat with an existing ID is only empty if its loaded history confirms
  // there are no turns or unread earlier pages. Never infer this from a
  // temporary blank UI while the chat reconnects.
  bool get _empty {
    final key = _sourceKey;
    if (key != null &&
        (visibleLogicalConversations(ref.read(logicalConversationsProvider))?.any((group) => group.current == key) ??
            false)) {
      return false;
    }
    if (_engine == null) {
      final id = _id;
      if (id == null) return true;
      final chat = ref.read(chatProvider(id));
      final row = ref.read(sessionsProvider).value?.where((entry) => entry.sessionId == id).firstOrNull;
      return chat.items.isEmpty && chat.turns.isEmpty && !chat.hasMoreHistory && row?.blank != false;
    }
    final chat = ref.read(agentChatProvider);
    return _id == null || (chat.started && chat.items.isEmpty && chat.turns.isEmpty);
  }

  UnifiedChatKey? get _sourceKey => _id == null ? null : UnifiedChatKey(_host, _engine, _id);

  String _name(L10n l10n) => switch (_engine) {
    null => l10n.agentBackendDsh,
    'codex' => 'Codex',
    'acp:agy' => 'Google Antigravity (ACP)',
    final id =>
      ref.read(unifiedAgentBackendsProvider).value?.backends.where((b) => b.id == id).firstOrNull?.label ?? id,
  };

  Future<String> _readPreview(L10n l10n) async {
    final source = _name(l10n);
    final view = _engine == null ? null : ref.read(agentChatProvider);
    final items = view?.items ?? ref.read(chatProvider(_id!)).items;
    final excerpt = view?.started == true
        ? await ref.read(agentChatProvider.notifier).handoff()
        : quickSwitchExcerpt(items);
    if (!_current) throw StateError('source changed');
    if (excerpt.goal == null &&
        excerpt.userMessages.isEmpty &&
        excerpt.completed.isEmpty &&
        excerpt.todo.isEmpty &&
        excerpt.changedFiles.isEmpty &&
        excerpt.checks.isEmpty) {
      throw StateError('no handoff context available');
    }
    return maskSecrets(agentHandoffText(l10n, excerpt, source));
  }

  void _pick(L10n l10n, AgentSwitchTarget target) {
    if (!_safeToLeave || _busy) return;
    setState(() {
      _target = target;
      _failed = false;
      _includePin = false;
      _preview = _empty ? null : _readPreview(l10n);
    });
    if (_preview == null) unawaited(_switch(l10n, target, null));
  }

  ChatDraft? _draftOf(UnifiedChatKey source) {
    final agent = source.agentEngine;
    return ref.read(draftStoreProvider).drafts[agent == null
        ? source.sessionId
        : agentSessionDraftKey(source.host, agent, '$agent/${source.sessionId}')];
  }

  void _draftFilesNotice(L10n l10n) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l10n.logicalHistoryDraftFiles)));
  }

  Future<void> _continueHere(L10n l10n, AgentSwitchTarget target) async {
    if (_busy || !_safeToLeave || _sourceKey == null) return;
    final source = _sourceKey!;
    if (_engine == 'acp:agy' && ref.read(agentChatProvider).asleep) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l10n.logicalHistoryWakeSource)));
      return;
    }
    if (_draftOf(source)?.attachments.isNotEmpty == true) {
      _draftFilesNotice(l10n);
      return;
    }
    setState(() => _busy = true);
    final identity = ref.read(logicalConversationIdentityProvider);
    final connection = ref.read(readListLiveConnectionProvider);
    try {
      if (identity == null || connection == null) throw const FormatException();
      final groups = await ref.read(logicalConversationsProvider.future);
      if (!_safeToLeave || identity != ref.read(logicalConversationIdentityProvider)) throw const FormatException();
      final previous = groups.where((group) => group.current == source).firstOrNull;
      List<ChatItem>? dshItems;
      int? agentRevision;
      bool historyStillCurrent() => _engine == null
          ? identical(ref.read(chatProvider(source.sessionId)).items, dshItems)
          : ref.read(agentChatProvider).revision == agentRevision;
      List<LogicalMessage> latest;
      if (_engine == null) {
        final chat = ref.read(chatProvider(source.sessionId).notifier);
        for (var pages = 0; pages < 32 && ref.read(chatProvider(source.sessionId)).hasMoreHistory; pages++) {
          await chat.loadOlder();
          if (!_safeToLeave) throw const FormatException();
        }
        final view = ref.read(chatProvider(source.sessionId));
        if (view.hasMoreHistory) throw const FormatException();
        dshItems = view.items;
        latest = visibleLogicalHistory(view.items);
      } else {
        final channel = connection.client.openAgentChannel();
        try {
          if (_engine == 'acp:agy') {
            if (!_safeToLeave) throw const FormatException();
            final view = ref.read(agentChatProvider);
            final key = view.session?.key;
            if (key == null) throw const FormatException();
            agentRevision = view.revision;
            latest = await channel.logicalHistory(key);
          } else {
            agentRevision = ref.read(agentChatProvider).revision;
            final recent = await channel.preview(
              _engine!,
              source.sessionId,
              cwd: ref.read(agentChatProvider).cwd,
              limit: 1000,
            );
            if (recent == null || recent.hasEarlier) throw const FormatException();
            final timeline = AgentTranscript()..apply(recent.events);
            latest = visibleLogicalHistory(timeline.items);
          }
        } finally {
          await channel.dispose();
        }
        // The host's saved replay must include what the person just saw.
        // Never switch from a shorter disk snapshot after a recent answer.
        final shown = visibleLogicalHistory(ref.read(agentChatProvider).items);
        final offset = latest.length - shown.length;
        if (offset < 0 || !shown.indexed.every((row) => latest[offset + row.$1] == row.$2)) {
          throw const FormatException();
        }
      }
      if (!_safeToLeave || !historyStillCurrent() || identity != ref.read(logicalConversationIdentityProvider)) {
        throw const FormatException();
      }
      if (previous != null) {
        final oldContext = previous.priorContext;
        latest = [
          for (final entry in latest)
            if (!entry.byUser || !entry.text.startsWith(oldContext))
              entry
            else if (entry.text.length > oldContext.length)
              (byUser: true, text: entry.text.substring(oldContext.length).trimLeft()),
        ];
      }
      final archive = <LogicalMessage>[...?previous?.archive, ...latest];
      if (archive.isEmpty) throw const FormatException();
      final text = logicalHandoffContext(l10n, archive);
      final confirmation = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(l10n.logicalHistoryContinue),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.logicalHistoryDisclosure(target.label)),
              const SizedBox(height: 8),
              SelectableText(text),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(l10n.commonCancel)),
            FilledButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(l10n.logicalHistoryContinue)),
          ],
        ),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (confirmation != true || !_safeToLeave || identity != ref.read(logicalConversationIdentityProvider)) return;
      if (!historyStillCurrent()) throw const FormatException();
      await _switch(
        l10n,
        target,
        text,
        archive: archive,
        identity: identity,
        priorContext: previous?.priorContext,
        historyStillCurrent: historyStillCurrent,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l10n.logicalHistoryUnavailable)));
      }
    }
  }

  Future<void> _switch(
    L10n l10n,
    AgentSwitchTarget target,
    String? text, {
    List<LogicalMessage>? archive,
    ReadListIdentity? identity,
    String? priorContext,
    bool Function()? historyStillCurrent,
  }) async {
    if (_busy || !_safeToLeave || (text == null && !_empty)) return;
    final connection = ref.read(readListLiveConnectionProvider);
    if (connection == null) return;
    final source = _sourceKey;
    final ids = ref.read(sessionsProvider).value;
    final dshSession = ids?.where((row) => row.sessionId == _id).firstOrNull;
    final oldChat = _engine == null ? null : ref.read(agentChatProvider);
    final sourceHeader = _engine == null && _id != null ? ref.read(chatProvider(_id).notifier).header : null;
    final knownCwd = oldChat?.cwd ?? sourceHeader?.cwd ?? dshSession?.cwd;
    final cwd = knownCwd?.trim().isNotEmpty == true ? knownCwd : (text == null ? _workspace : null);
    final title =
        oldChat?.transcript.title ??
        oldChat?.saved?.title ??
        oldChat?.session?.title ??
        (source?.agentEngine == null && _id != null ? ref.read(chatProvider(_id)).title : null) ??
        dshSession?.title ??
        l10n.agentSwitchUntitled;
    final includePin = archive != null || _includePin;
    final fallbackPinned = _engine == null && ref.read(workspacesProvider).pinnedSessionIds.contains(_id);
    final originalDraft = archive == null || source == null ? null : _draftOf(source);
    if (originalDraft?.attachments.isNotEmpty == true) {
      _draftFilesNotice(l10n);
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
    });
    final route = ModalRoute.of(context);
    var opened = false;
    AgentChannel? stagedChannel;
    String? stagedKey;
    String? draftedKey, stagedDestination;
    ChatDraft? stagedDraft, replacedDraft;
    var engineWasSelected = false;
    try {
      if (text != null && (source == null || cwd == null)) throw StateError('missing source directory');
      bool connectionCurrent() =>
          mounted &&
          route?.isCurrent == true &&
          _host == ref.read(activeHostProvider) &&
          identical(_scope, ref.read(modelSelectionScopeProvider)) &&
          identical(connection, ref.read(readListLiveConnectionProvider));
      void checkSource() {
        if (!connectionCurrent() ||
            !_safeToLeave ||
            (text == null && !_empty) ||
            (archive != null && source != null && !identical(_draftOf(source), originalDraft)) ||
            (historyStillCurrent != null && !historyStillCurrent())) {
          throw StateError('source changed');
        }
      }

      checkSource();
      final snapshot = ref.read(quickSwitchReadyBackendsProvider);
      final canUseDsh = ref.read(currentModelCatalogProvider)?.routableProviders.isNotEmpty == true;
      if (!quickSwitchTargets(
        l10n,
        source: _engine,
        dshReady: canUseDsh,
        backends: snapshot.isLoading || snapshot.hasError ? const [] : snapshot.value ?? const [],
      ).any((option) => option.engine == target.engine)) {
        throw StateError('destination unavailable');
      }
      final engine = target.engine;
      final defaults = engine == null ? null : await readAgentChatDefaults(_host, engine);
      checkSource();
      String? id;
      AgentSessionSummary? staged;
      if (engine == null) {
        // An empty screen stays empty (DSH can pick model and effort without
        // starting a session). A confirmed continuation gets its own real ID.
        if (text != null) {
          id = (await createSessionInWorkspace(connection.client, null, cwd: cwd, checkCurrent: checkSource)).sessionId;
        }
      } else if (text != null || defaults?.learned != true) {
        checkSource();
        // The destination exists and reports its model/effort options before
        // leaving the source. Nothing from the source is a create argument.
        final channel = stagedChannel = connection.client.openAgentChannel();
        final attachment = await channel.create(engine, cwd: cwd, lang: l10n.localeName.startsWith('zh') ? 'zh' : 'en');
        id = attachment.session.sessionId;
        stagedKey = attachment.session.key;
        checkSource();
        if (cwd != null && !sameSwitchDirectory(attachment.session.cwd, cwd)) {
          throw StateError('destination directory changed');
        }
        staged = AgentSessionSummary(
          id: id,
          title: attachment.session.title ?? l10n.agentSwitchUntitled,
          cwd: attachment.session.cwd,
        );
      }
      checkSource();
      if (id != null && id.isEmpty) throw StateError('destination has no ID');
      stagedDestination = id;
      if (text != null && id != null) {
        final key = engine == null ? id : agentSessionDraftKey(_host, engine, stagedKey);
        replacedDraft = ref.read(draftStoreProvider).drafts[key];
        if (archive != null && replacedDraft != null) {
          throw StateError('destination already has a draft');
        }
        draftedKey = key;
        var existing = originalDraft?.text;
        if (priorContext != null && existing?.startsWith(priorContext) == true) {
          existing = existing!.substring(priorContext.length).trimLeft();
        }
        ref
            .read(draftStoreProvider.notifier)
            .save(key, existing != null && existing.isNotEmpty ? '$text\n\n$existing' : text, const []);
        stagedDraft = ref.read(draftStoreProvider).drafts[key];
      }

      // A late cold-start DSH restore must not pull the user back into DSH
      // after the deliberate switch from its still-empty composer.
      if (engine != null && _engine == null && _id == null) {
        ref.read(currentSessionProvider.notifier).select(null);
      }
      final selection = ref.read(agentBackendChoiceProvider.notifier).select(engine);
      engineWasSelected = true;
      if (engine == null) {
        ref.read(currentSessionProvider.notifier).select(id);
        if (id != null) unawaited(ref.read(sessionsProvider.notifier).refresh());
      } else {
        if (staged == null) {
          await ref.read(agentChatProvider.notifier).newChatInDirectory(cwd);
        } else {
          final controller = ref.read(agentChatProvider.notifier);
          await controller.resume(staged, prepared: true);
          if (connectionCurrent() && defaults != null) {
            await controller.applyNewSessionDefaults(staged.id, defaults);
          }
        }
        if (!connectionCurrent() ||
            ref.read(activeAgentBackendProvider) != engine ||
            ref.read(agentChatProvider).sessionId != id ||
            (staged != null && !ref.read(agentChatProvider).started)) {
          throw StateError('destination did not attach');
        }
      }
      await selection;
      if (archive != null && source != null && id != null && identity != null) {
        if (!connectionCurrent() || identity != ref.read(logicalConversationIdentityProvider)) {
          throw const FormatException();
        }
        final metadata = ref.read(unifiedChatMetadataProvider).value?[source];
        await ref
            .read(logicalConversationsProvider.notifier)
            .append(
              identity: identity,
              source: source,
              destination: UnifiedChatKey(_host, engine, id),
              cwd: cwd!,
              title: metadata?.titleFor(title) ?? title,
              pinned: metadata?.isPinnedOverride ?? fallbackPinned,
              archive: archive,
              priorContext: text!,
            );
      }
      var metadataSaved = true;
      if (archive == null && source != null && text != null && id != null && connectionCurrent()) {
        try {
          await ref
              .read(unifiedChatMetadataProvider.notifier)
              .copyForHandoff(
                source,
                UnifiedChatKey(_host, engine, id),
                fallbackTitle: title,
                includePin: includePin,
                fallbackPinned: fallbackPinned,
              );
        } catch (_) {
          metadataSaved = false;
        }
      }
      // Once attached, a later route/Host change does not turn success into
      // a failure notice in a stale preview. It simply retires that preview.
      opened = true;
      if (mounted && route?.isCurrent == true) {
        Navigator.of(context).pop(
          connectionCurrent()
              ? (
                  host: _host,
                  engine: engine,
                  sessionId: id,
                  label: target.label,
                  configure: text == null,
                  metadataSaved: metadataSaved,
                )
              : null,
        );
      }
    } catch (_) {
      // If our own destination failed to attach, return to the source. Never
      // override a later Host/engine change made by the user.
      final stillOurSwitch =
          mounted &&
          route?.isCurrent == true &&
          _host == ref.read(activeHostProvider) &&
          identical(_scope, ref.read(modelSelectionScopeProvider)) &&
          identical(connection, ref.read(readListLiveConnectionProvider));
      final onStagedDestination = stillOurSwitch &&
          ref.read(activeAgentBackendProvider) == target.engine &&
          stagedDestination == (target.engine == null
            ? ref.read(currentSessionProvider)
            : ref.read(agentChatProvider).sessionId);
      if (onStagedDestination && engineWasSelected && archive != null &&
          identity == ref.read(logicalConversationIdentityProvider) && source != null) {
        final restoring = ref.read(agentBackendChoiceProvider.notifier).select(_engine);
        if (_engine == null) {
          ref.read(currentSessionProvider.notifier).select(source.sessionId);
        } else {
          unawaited(
            ref
                .read(agentChatProvider.notifier)
                .resume(AgentSessionSummary(id: source.sessionId, title: title, cwd: cwd ?? '')),
          );
        }
        unawaited(restoring.catchError((_) {}));
        engineWasSelected = false;
      }
      if (stillOurSwitch &&
          engineWasSelected &&
          target.engine != null &&
          ref.read(activeAgentBackendProvider) == target.engine &&
          !ref.read(agentChatProvider).started) {
        unawaited(ref.read(agentBackendChoiceProvider.notifier).select(_engine));
        engineWasSelected = false;
      }
      if (mounted && draftedKey != null && stagedDraft != null &&
          identical(ref.read(draftStoreProvider).drafts[draftedKey], stagedDraft)) {
        final store = ref.read(draftStoreProvider.notifier);
        final replaced = replacedDraft;
        if (replaced == null) {
          store.clear(draftedKey);
        } else {
          store.save(draftedKey, replaced.text, replaced.attachments);
        }
      }
    } finally {
      if (stagedChannel != null) {
        if (!engineWasSelected && stagedKey != null) {
          unawaited(stagedChannel.close(stagedKey).catchError((_) {}).whenComplete(stagedChannel.dispose));
        } else {
          unawaited(stagedChannel.dispose());
        }
      }
      if (mounted && !opened)
        setState(() {
          _busy = false;
          _failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final currentEngine = ref.watch(activeAgentBackendProvider);
    final snapshot = ref.watch(quickSwitchReadyBackendsProvider);
    final discovery = ref.watch(unifiedAgentBackendsProvider);
    final dshReady = ref.watch(currentModelCatalogProvider)?.routableProviders.isNotEmpty == true;
    ref.watch(logicalConversationsProvider);
    if (currentEngine == null) {
      if (ref.watch(currentSessionProvider) case final id?) ref.watch(chatProvider(id));
    } else {
      ref.watch(agentChatProvider);
    }
    final options = quickSwitchTargets(
      l10n,
      source: _engine,
      dshReady: dshReady,
      backends: snapshot.isLoading || snapshot.hasError ? const [] : snapshot.value ?? const [],
    );
    final target = _target;
    final preview = _preview;
    final fallbackPinned = _engine == null && ref.watch(workspacesProvider).pinnedSessionIds.contains(_id);
    final pinned = ref.watch(unifiedChatMetadataProvider).value?[_sourceKey]?.isPinnedOverride ?? fallbackPinned;
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_busy)
                SheetTitleBar(
                  target == null || preview == null ? l10n.agentSwitchTitle : l10n.agentHandoffTo(target.label),
                  maxLines: null,
                ),
              if (_busy)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(liveRegion: true, child: Text(l10n.statePreparing)),
                ),
              if (_failed)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Semantics(liveRegion: true, child: Text(l10n.agentSwitchFailed)),
                ),
              if (target == null || preview == null) ...[
                if (!_busy && !_safeToLeave && !_failed)
                  Padding(padding: const EdgeInsets.all(16), child: Text(l10n.agentSwitchWait)),
                if (!_busy && (discovery.isLoading || snapshot.isLoading))
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(liveRegion: true, child: Text(l10n.agentLoginChecking)),
                  )
                else if (options.isEmpty && !_busy)
                  Padding(padding: const EdgeInsets.all(16), child: Text(l10n.agentHandoffNone)),
                for (final option in options)
                  ListTile(
                    leading: ExcludeSemantics(
                      child: AgentMark(id: option.engine ?? 'dsh', label: option.label),
                    ),
                    title: Text(option.label),
                    enabled: !_busy && _safeToLeave,
                    onTap: () => _pick(l10n, option),
                  ),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    label: l10n.agentSwitchDisclosure(target.label),
                    excludeSemantics: true,
                    child: Text(l10n.agentSwitchDisclosure(target.label)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: FilledButton.tonal(
                    onPressed: _busy || !_safeToLeave ? null : () => unawaited(_continueHere(l10n, target)),
                    child: Text(l10n.logicalHistoryContinue),
                  ),
                ),
                FutureBuilder<String>(
                  future: preview,
                  builder: (context, snapshot) {
                    final body = snapshot.data;
                    if (body == null) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(snapshot.hasError ? l10n.agentHandoffFailed : l10n.statePreparing),
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .36),
                          child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: SelectableText(body)),
                        ),
                        if (pinned)
                          CheckboxListTile(
                            title: Text(l10n.agentSwitchCopyPin),
                            value: _includePin,
                            onChanged: _busy ? null : (value) => setState(() => _includePin = value ?? false),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: FilledButton(
                            onPressed: _busy || !_safeToLeave ? null : () => unawaited(_switch(l10n, target, body)),
                            child: Text(l10n.agentHandoffStart(target.label)),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: Text(l10n.commonCancel),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
