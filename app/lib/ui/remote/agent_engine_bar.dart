// Which engine chats run on, one tap from where conversations are picked:
// a row of capsules over the drawer's list (DSH, then the agents this Host
// can run), and the same choice as a sheet from a new chat's options.
//
// ```
//   ( 🐋 DSH ) ( ✳ Claude Agent ) ( ◎ Codex ) ( A Antigravity )  ⚙
// ```

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/agent_backend_state.dart';
import '../../state/agent_known_state.dart';
import '../../state/agent_live_state.dart';
import '../../state/connection_state.dart';
import '../../state/unified_agent_backends.dart';
import '../chat/agent/agent_mark.dart';
import '../common/app_sheet.dart';
import '../common/pressable.dart';
import '../common/reader_icon_button.dart';
import '../common/sheet_title_bar.dart';
import '../common/status_chip.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'agent_backend_section.dart';
import 'agent_sign_in_page.dart';
import 'agents_page.dart';
import 'channels/agent_route_chip.dart';
import 'channels/channel_bits.dart' show agentHasChannels;

/// The engines of the active Host over the session list, from what the phone
/// last saw there (asking the Host would start its agents to look at them).
/// Absent when it has seen none: installing one is the Agents page's business.
class AgentEngineBar extends ConsumerWidget {
  const AgentEngineBar({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(10, 0, 4, 6),
    required this.onLeave,
    this.showAll = false,
    this.allSelected = false,
    this.onAll,
    this.onSingle,
    this.onHistoryEngine,
    this.historyEngine,
    this.scopedAgents = const [],
  });

  final EdgeInsets padding;
  final bool showAll;
  final bool allSelected;
  final VoidCallback? onAll;
  final VoidCallback? onSingle;
  final ValueChanged<String?>? onHistoryEngine;
  final String? historyEngine;
  final List<KnownAgent> scopedAgents;

  /// The drawer closes for a page pushed over it.
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final choice = ref.watch(agentBackendChoiceProvider);
    final agents = {
      for (final agent in ref.watch(knownAgentsProvider)) agent.id: agent,
      for (final agent in scopedAgents) agent.id: agent,
    }.values.toList();
    final hasNativeDsh = hostHasNativeDsh(
      connectionHasDsh: ref.watch(activeConnectionProvider.select((c) => c.value?.hasDsh)),
    );
    final options = resolveAgentEngineOptions(
      known: agents,
      dshLabel: l10n.agentBackendDsh,
      hasNativeDsh: hasNativeDsh,
    ).where((o) => hasNativeDsh || o.backendId != null).toList();
    bool historyOption(String? id) =>
        onHistoryEngine != null && (id == null || unifiedExternalChatEngines.contains(id));
    if (options.isEmpty && !showAll) return const SizedBox.shrink();
    // What each is doing, asked only while the drawer is on screen.
    final live = agents.isNotEmpty && TickerMode.valuesOf(context).enabled
        ? ref.watch(agentLiveProvider).value ?? const <AgentLiveSession>[]
        : const <AgentLiveSession>[];
    StatusTone? toneOf(String id) {
      final mine = live.where((s) => s.backendId == id);
      if (mine.any((s) => s.status == 'requires-action')) return StatusTone.warn;
      return mine.any((s) => s.status == 'running') ? StatusTone.busy : null;
    }

    void choose(String? id) {
      onSingle?.call();
      if (choice != id) unawaited(ref.read(agentBackendChoiceProvider.notifier).select(id));
    }

    void push(Route<void> route) {
      unawaited(Navigator.of(context).push(route));
      onLeave();
    }

    // The chosen agent's chat is on screen and has its detection already.
    final chosen = choice == null
        ? null
        : ref.watch(agentBackendsProvider.select((s) => s.value?.backends.where((b) => b.id == choice).firstOrNull));

    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
          if (showAll) ...[
            _EngineCapsule(
              label: l10n.stateDrawerAll,
              semanticsLabel: l10n.unifiedSessionsHistory,
              selected: allSelected,
              onTap: onAll!,
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final option in options)
                    _EngineCapsule(
                      id: option.iconId,
                      label: option.label.trim().isEmpty ? option.iconId : option.label,
                      selected: !allSelected && (onHistoryEngine != null ? historyEngine : choice) == option.backendId,
                      signInMissing: option.signInMissing,
                      tone: option.backendId == null ? null : toneOf(option.backendId!),
                      onTap: () {
                        final id = option.backendId;
                        // A history category is not an authorization request
                        // or a switch of the current conversation.
                        if (historyOption(id)) {
                          onHistoryEngine!.call(id);
                        } else if (option.signInMissing && id != null) {
                          onSingle?.call();
                          push(AgentSignInPage.route(id, choose: true));
                        } else {
                          choose(id);
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
          readerIconButton(
            tooltip: l10n.agentsManage,
            visualDensity: VisualDensity.compact,
            color: DshColors.of(context).textTertiary,
            icon: const Icon(AppIcons.configure, size: 18),
            onPressed: () => push(AgentsPage.route()),
          ),
          ]),
          if (choice != null && agentHasChannels(chosen))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AgentRouteChip(backendId: choice),
            ),
        ],
      ),
    );
  }
}

/// The drawer's quiet filter capsule (CapsuleChoiceChip) with an agent's mark.
class _EngineCapsule extends StatelessWidget {
  const _EngineCapsule({
    this.id,
    required this.label,
    this.semanticsLabel,
    required this.selected,
    required this.onTap,
    this.tone,
    this.signInMissing = false,
  });

  /// A session of it is working ([StatusTone.busy]) or waits for an answer
  /// ([StatusTone.warn]): a dot after its name.
  final StatusTone? tone;

  final String? id;
  final String label;
  final String? semanticsLabel;
  final bool selected;
  final VoidCallback onTap;
  final bool signInMissing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final ink = selected ? scheme.surface : scheme.onSurfaceVariant;
    final l10n = context.l10n;
    final states = [
      if (signInMissing) l10n.agentSignInMissing,
      if (tone == StatusTone.warn) l10n.commonWaitingAnswer,
      if (tone == StatusTone.busy) l10n.commonRunning,
    ];
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      value: states.isEmpty ? null : states.join(", "),
      onTap: selected ? null : () => Feel.unlessFelt(onTap, Haptic.tick),
      child: Pressable(
        behavior: HitTestBehavior.translucent,
        child: InkWell(
          customBorder: const StadiumBorder(),
          excludeFromSemantics: true,
          onTap: selected ? null : () => Feel.unlessFelt(onTap, Haptic.tick),
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.quick),
            curve: AppMotion.std,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected
                  ? scheme.onSurface
                  : dark
                  ? Colors.white.withValues(alpha: 0.07)
                  : scheme.onSurface.withValues(alpha: 0.05),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (id case final id?) AgentGlyph(id: id, label: label, size: 15, color: ink),
                Text(label, maxLines: 1, style: theme.textTheme.labelLarge?.copyWith(fontSize: 13, color: ink)),
                if (tone case final tone?) AnimatedStatusDot(tone: tone, size: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The same choice from a new chat: the host sheet's 「Agent 引擎」 group on
/// its own.
Future<void> showAgentEngineSheet(BuildContext context) => showAppSheet<void>(
  context,
  isScrollControlled: true,
  builder: (sheet) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: SheetTitleBar.inset + 4),
            child: SheetTitleBar(sheet.l10n.agentsPick),
          ),
          const AgentBackendSection(title: false),
        ],
      ),
    ),
  ),
);
