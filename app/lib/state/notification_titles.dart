import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../notify/chat_alerts.dart';
import 'hosts_state.dart';
import 'logical_conversation.dart';
import 'unified_chat_metadata.dart';

/// Resolve the same visible chat as the drawer, including after an agent handoff.
class NotificationTitles {
  const NotificationTitles(this.metadata, this.groups);

  final Map<UnifiedChatKey, UnifiedChatMetadata> metadata;
  final List<LogicalConversation> groups;

  UnifiedChatKey origin(UnifiedChatKey key) =>
      groups.where((g) => g.parts.contains(key)).firstOrNull?.origin ?? key;

  String title(UnifiedChatKey key, String? original, {String? fallback}) {
    final group = groups.where((g) => g.parts.contains(key)).firstOrNull;
    final supplied = original?.trim();
    final usable = supplied == null || supplied.isEmpty || supplied == untitledSession ? fallback : supplied;
    final visible = group?.title.trim();
    final source = visible != null && visible.isNotEmpty ? visible : usable;
    return alertTitle(metadata[group?.origin ?? key]?.titleFor(source) ?? source);
  }
}

final notificationTitlesProvider = Provider<NotificationTitles>((ref) {
  final host = ref.watch(activeHostProvider);
  final groups = visibleLogicalConversations(ref.watch(logicalConversationsProvider));
  return NotificationTitles(
    ref.watch(unifiedChatMetadataProvider).asData?.value ?? const {},
    [for (final group in groups ?? const <LogicalConversation>[]) if (group.current.host == host) group],
  );
});
