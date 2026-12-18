import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/hosts_state.dart' show activeHostProvider;
import '../../common/status_chip.dart';
import '../../providers/provider_widgets.dart' show FormSmallButton;
import '../../shell/page_frame.dart';
import '../../theme/theme.dart';
import '../agent_chat_list.dart';
import '../run_info.dart' show formatSpan;
import '../tool_view.dart';

/// A subagent's own conversation (Claude's Agent tool, Codex's collab
/// agents): what it was asked, what it ran and said, how it ended.
class AgentLanePage extends ConsumerStatefulWidget {
  const AgentLanePage({super.key, required this.callId});

  final String callId;

  static Route<void> route(String callId) => MaterialPageRoute<void>(builder: (_) => AgentLanePage(callId: callId));

  @override
  ConsumerState<AgentLanePage> createState() => _AgentLanePageState();
}

class _AgentLanePageState extends ConsumerState<AgentLanePage> {
  /// The subagent's saved conversation, read when a resumed session has none
  /// of it: the pages so far, oldest first.
  final _events = <Map<String, Object?>>[];
  AgentSubagentPage? _page;
  AgentTranscript? _saved;
  var _loading = false;
  var _loadFailed = false;

  late final _host = ref.read(activeHostProvider);
  late final _conversation = ref.read(agentChatProvider).conversation;
  late final _backend = ref.read(agentChatProvider).backendId;

  bool _matches(AgentChatView view) =>
      ref.read(activeHostProvider) == _host && view.backendId == _backend && view.conversation == _conversation;

  String get callId => widget.callId;

  @override
  void initState() {
    super.initState();
    final view = ref.read(agentChatProvider);
    _matches(view); // Capture the owner before the route can switch host/engine.
    final lane = view.transcript.lanes[callId];
    if (lane != null && lane.transcript.items.isEmpty) unawaited(_load());
  }

  Future<void> _load() async {
    final view = ref.read(agentChatProvider);
    final agentId = view.transcript.lanes[callId]?.agentId;
    if (agentId == null || _loading || !_matches(view)) return;
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    AgentSubagentPage? page;
    try {
      page = await ref.read(agentChatProvider.notifier).subagentHistory(agentId, before: _page);
    } catch (_) {
      // Keep the previous page and offer retry.
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          if (!_matches(ref.read(agentChatProvider))) return;
          final loaded = page;
          _loadFailed = loaded == null;
          if (loaded == null) return;
          _page = loaded;
          if (loaded.events.isEmpty) return;
          _events.insertAll(0, loaded.events);
          _saved = AgentTranscript(lane: true)..reset(_events);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    // Every push rebuilds the lane from the live transcript.
    final view = ref.watch(agentChatProvider);
    ref.watch(activeHostProvider);
    if (!_matches(view)) {
      return AppPage(
        title: l10n.agentLaneTitle,
        slivers: [SliverToBoxAdapter(child: Text(l10n.agentLaneUnknown))],
      );
    }
    final lane = view.transcript.lanes[callId];
    final tool = ref
        .read(agentChatProvider)
        .items
        .whereType<ToolChatItem>()
        .where((t) => t.callId == callId)
        .firstOrNull;
    final prompt = tool == null ? null : ToolView.of(tool).arg('prompt');
    final running = lane?.status == 'running';
    final (tone, state) = switch (lane?.status) {
      'running' => (StatusTone.busy, l10n.agentLaneRunning),
      'completed' => (StatusTone.ok, l10n.agentLaneDone),
      'failed' => (StatusTone.error, l10n.agentLaneFailed),
      'cancelled' => (StatusTone.idle, l10n.agentLaneCancelled),
      _ => (StatusTone.idle, l10n.agentLaneUnknown),
    };
    final facts = [
      if (lane?.model != null) lane!.model!,
      if (lane?.toolUses != null) l10n.agentLaneTools(lane!.toolUses!),
      if (lane?.tokens != null) l10n.agentLaneTokens(lane!.tokens!),
      if (lane?.durationMs case final milliseconds?)
        l10n.featuresJobDuration(formatSpan(Duration(milliseconds: milliseconds))),
    ];
    final items = lane?.transcript.items ?? const <ChatItem>[];
    final saved = _saved;
    final agentId = lane?.agentId;
    final canStop = running && agentId != null && ref.watch(agentChatProvider.select((v) => v.capabilities.subagents));
    bool openLane(String id) {
      Navigator.of(context).push(AgentLanePage.route(id));
      return true;
    }

    return AppPage(
      title: lane?.description.isNotEmpty == true ? lane!.description : l10n.agentLaneTitle,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AnimatedStatusDot(tone: tone, size: 7),
                    const SizedBox(width: 6),
                    Text(state, style: theme.textTheme.labelMedium?.copyWith(color: colors.textTertiary)),
                    if (facts.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          facts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.tabular(theme.textTheme.labelMedium!.copyWith(color: colors.textTertiary)),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    if (canStop)
                      FormSmallButton(
                        label: l10n.commonStop,
                        onPressed: () {
                          Feel.tick();
                          unawaited(ref.read(agentChatProvider.notifier).stopSubagent(agentId));
                        },
                      ),
                  ],
                ),
                if (lane?.summary?.isNotEmpty == true) ...[
                  const SizedBox(height: 8),
                  Text(lane!.summary!, style: theme.textTheme.bodyMedium),
                ],
                if (_loading)
                  Semantics(liveRegion: true, child: Text(l10n.stateLoading))
                else if (_loadFailed)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(liveRegion: true, child: Text(l10n.agentBackendHistoryFailed)),
                      FormSmallButton(label: l10n.commonRetry, onPressed: () => unawaited(_load())),
                    ],
                  )
                else if (_page?.hasOlder ?? false)
                  Center(
                    child: FormSmallButton(label: l10n.agentLaneEarlier, onPressed: () => unawaited(_load())),
                  ),
              ],
            ),
          ),
        ),
        if (saved != null)
          SliverToBoxAdapter(
            child: AgentChatList(
              items: saved.items,
              turns: saved.turns,
              running: false,
              transcript: saved,
              readOnly: true,
              scrollable: false,
              onOpenSubagent: openLane,
              topPadding: 8,
              bottomPadding: items.isEmpty ? 24 : 0,
            ),
          ),
        SliverToBoxAdapter(
          child: AgentChatList(
            items: [
              if (saved == null && prompt != null && prompt.trim().isNotEmpty)
                UserChatItem(
                  seq: -1,
                  time: DateTime.fromMillisecondsSinceEpoch(0),
                  text: prompt,
                  images: const [],
                  files: const [],
                ),
              ...items,
            ],
            turns: lane?.transcript.turns ?? const [],
            running: running,
            transcript: lane?.transcript,
            readOnly: true,
            scrollable: false,
            onOpenSubagent: openLane,
            topPadding: 8,
            bottomPadding: 24,
          ),
        ),
      ],
    );
  }
}
