import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/read_list_identity.dart';
import '../../../state/unified_agent_backends.dart';
import '../../../state/hosts_state.dart';
import '../../../state/models_state.dart';
import '../../../state/sessions_state.dart';
import '../../common/brief_notice.dart';
import '../model_sheet.dart';
import 'agent_model_sheet.dart';
import 'agent_switch_sheet.dart';

/// Used by model selectors in the active chat, not settings/bot editors.
class AgentSwitchLink extends ConsumerWidget {
  const AgentSwitchLink({super.key, required this.external, this.enabled = true});

  final bool external;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(readListLiveConnectionProvider);
    final backends = ref.watch(unifiedAgentBackendsProvider);
    final current = ref.watch(activeAgentBackendProvider);
    final dshReady = ref.watch(currentModelCatalogProvider)?.routableProviders.isNotEmpty == true;
    final l10n = context.l10n;
    final options = quickSwitchTargets(
      l10n,
      source: current,
      dshReady: dshReady,
      backends: backends.isLoading || backends.hasError
          ? const []
          : backends.value?.backends.where(quickSwitchCandidate) ?? const [],
    );
    if (!enabled ||
        (external ? current == null : current != null) ||
        connection?.client.canReachAgentBackends != true ||
        options.isEmpty) {
      return const SizedBox.shrink();
    }

    Future<void> open() async {
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final container = ProviderScope.containerOf(context, listen: false);
      final ownerRoute = ModalRoute.of(context);
      final result = await showQuickAgentSwitch(context);
      if (result == null || !context.mounted || !navigator.mounted || ownerRoute?.isCurrent != true) return;
      final scope = container.read(modelSelectionScopeProvider);
      bool stillHere() =>
          navigator.mounted &&
          identical(scope, container.read(modelSelectionScopeProvider)) &&
          container.read(activeHostProvider) == result.host &&
          container.read(activeAgentBackendProvider) == result.engine &&
          (result.engine == null
              ? container.read(currentSessionProvider) == result.sessionId
              : container.read(agentChatProvider).sessionId == result.sessionId);
      navigator.pop();
      // Wait until the destination page's composer and header are attached.
      // Don't open another picker if the user changed chats or Hosts meanwhile.
      await WidgetsBinding.instance.endOfFrame;
      if (!stillHere()) return;
      if (messenger?.mounted == true) {
        messenger!.showBriefNotice(
          result.configure
              ? l10n.agentSwitchOpened(result.label)
              : result.metadataSaved
              ? l10n.agentSwitchDraftReady(result.label)
              : "${l10n.agentSwitchDraftReady(result.label)} ${l10n.agentSwitchMetadataFailed}",
        );
      }
      if (!result.configure || !navigator.mounted) return;
      if (result.engine != null) {
        await showAgentModelSheet(navigator.context);
        return;
      }
      await showModelSheet(
        navigator.context,
        current: container.read(pendingModelProvider) ?? container.read(currentModelCatalogProvider)?.defaultSelection,
        allowAgentSwitch: true,
        onSelected: (selection) {
          if (stillHere()) container.read(pendingModelProvider.notifier).select(selection);
        },
      );
    }

    return TextButton(onPressed: () => unawaited(open()), child: Text(l10n.agentSwitchTitle));
  }
}
