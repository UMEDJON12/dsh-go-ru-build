import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../notify/chat_alerts.dart';
import 'agent_sessions_state.dart' show agentSessionsProvider;
import 'connection_state.dart';
import 'hosts_state.dart';
import 'logical_conversation.dart';
import 'sessions_state.dart';
import 'unified_agent_backends.dart';
import 'unified_chat_metadata.dart';
import 'workspaces_state.dart';

/// Resolve the same visible chat as the drawer, including after an agent handoff.
class NotificationTitles {
  const NotificationTitles(this.metadata, this.groups, {this.listed = const {}});

  final Map<UnifiedChatKey, UnifiedChatMetadata> metadata;
  final List<LogicalConversation> groups;
  final Map<UnifiedChatKey, String> listed;

  UnifiedChatKey origin(UnifiedChatKey key) =>
      groups.where((g) => g.parts.contains(key)).firstOrNull?.origin ?? key;

  String title(UnifiedChatKey key, String? original, {String? fallback}) {
    final group = groups.where((g) => g.parts.contains(key)).firstOrNull;
    final root = group?.origin ?? key;
    String? usable(String? raw) {
      final value = raw?.trim();
      if (value == null || value.isEmpty || value == untitledSession ||
          value == appL10n.agentSwitchUntitled || value == appL10n.commonNewChat) return null;
      return value;
    }

    final source = usable(group?.title) ?? usable(listed[root]) ?? usable(original) ??
        usable(listed[key]) ?? usable(fallback);
    return alertTitle(metadata[root]?.titleFor(source) ?? source);
  }

  // Never substitute message contents, paths or raw session IDs for a missing title.
  String taskTitle(UnifiedChatKey key, String? original, {String? fallback}) {
    final resolved = title(key, original, fallback: fallback);
    if (resolved != untitledSession) return resolved;
    final root = origin(key);
    final engine = switch (root.agentEngine) {
      null => appL10n.agentBackendDsh,
      'codex' => 'Codex',
      'acp:agy' => 'Google Antigravity',
      final other => other,
    };
    final number = root.sessionId.codeUnits.fold<int>(0, (n, unit) => (31 * n + unit) % 10000);
    return '${appL10n.chatChat} $engine №${number + 1}';
  }
}

final notificationTitlesProvider = Provider<NotificationTitles>((ref) {
  final host = ref.watch(activeHostProvider);
  final groups = visibleLogicalConversations(ref.watch(logicalConversationsProvider));
  // Use the same identity-scoped caches as the drawer, without triggering agent detection.
  final folder = ref.watch(selectedWorkspaceProvider)?.path;
  final listed = <UnifiedChatKey, String>{};
  final canReachAgents = host.isLocal || ref.watch(activeConnectionProvider).value?.client.canReachAgentBackends == true;
  if (canReachAgents) {
    for (final engine in unifiedExternalChatEngines) {
      for (final cwd in <String?>{null, folder}) {
        final list = ref.watch(agentSessionsProvider((backend: engine, cwd: cwd)));
        for (final item in list.sessions) {
          if (item.title.trim().isNotEmpty) listed[UnifiedChatKey(host, engine, item.id)] = item.title;
        }
      }
    }
  }
  if (ref.exists(sessionsProvider)) {
    final sessions = ref.watch(sessionsProvider).asData?.value;
    if (sessions != null) {
      for (final item in sessions) {
        if (item.title case final title?) listed[UnifiedChatKey(host, null, item.sessionId)] = title;
      }
    }
  }
  return NotificationTitles(
    ref.watch(unifiedChatMetadataProvider).asData?.value ?? const {},
    [for (final group in groups ?? const <LogicalConversation>[]) if (group.current.host == host) group],
    listed: listed,
  );
});
