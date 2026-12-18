import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'read_list_identity.dart';
import 'unified_chat_metadata.dart';

bool sameSwitchDirectory(String actual, String expected) {
  String canonical(String input) => input == '/' ? input : input.replaceAll(RegExp(r'/+$'), '');
  return canonical(actual) == canonical(expected);
}

/// One view over separate sessions. Backend IDs remain scoped to the
/// backend, host and credential identity that created them.
final class LogicalConversation {
  LogicalConversation({
    required this.parts,
    required this.cwd,
    required this.title,
    required this.archive,
    required this.priorContext,
    required this.pinned,
    required this.date,
  });

  final List<UnifiedChatKey> parts;
  final String cwd, title, priorContext;
  final List<({bool byUser, String text})> archive;
  final bool pinned;
  final int date;

  UnifiedChatKey get origin => parts.first;
  UnifiedChatKey get current => parts.last;

  Map<String, Object?> toJson() => {
    'parts': parts.map((key) => key.toJson()).toList(),
    'cwd': cwd,
    'title': title,
    'priorContext': priorContext,
    'pinned': pinned,
    'date': date,
    'archive': archive.map((entry) => [entry.byUser, entry.text]).toList(),
  };

  static LogicalConversation fromJson(Map<String, dynamic> map) {
    final parts = (map['parts'] as List).map((value) => UnifiedChatKey.fromJson(value as Map)).toList();
    if (parts.length < 2 || parts.length != parts.toSet().length || parts.any((part) => part.host != parts.first.host))
      throw const FormatException();
    return LogicalConversation(
      parts: List.unmodifiable(parts),
      cwd: map['cwd'] as String,
      title: map['title'] as String,
      pinned: map['pinned'] as bool,
      date: map['date'] as int,
      priorContext: map['priorContext'] as String,
      archive: List.unmodifiable(
        (map['archive'] as List).map((value) {
          final row = value as List;
          return (byUser: row[0] as bool, text: row[1] as String);
        }),
      ),
    );
  }
}

final logicalConversationsProvider = AsyncNotifierProvider<LogicalConversationStore, List<LogicalConversation>>(
  LogicalConversationStore.new,
  retry: (_, _) => null,
);

/// Riverpod may retain a previous value while a different account's snapshot
/// loads. Never render or route that value across the owner boundary.
List<LogicalConversation>? visibleLogicalConversations(AsyncValue<List<LogicalConversation>> snapshot) =>
    snapshot.isLoading || snapshot.hasError ? null : snapshot.asData?.value;

class LogicalConversationStore extends AsyncNotifier<List<LogicalConversation>> {
  static final _queue = UnifiedChatMetadataWriteQueue();

  String _key(ReadListIdentity identity) => 'logical_conversations.v1.${identity.digest}';

  Future<List<LogicalConversation>> _load(ReadListIdentity identity) async {
    final raw = await SharedPreferencesAsync().getString(_key(identity));
    if (raw == null) return const [];
    final values = (jsonDecode(raw) as List)
        .map((value) => LogicalConversation.fromJson(value as Map<String, dynamic>))
        .toList();
    final seen = <UnifiedChatKey>{};
    if (values.any((group) => group.parts.any((part) => !seen.add(part)))) {
      throw const FormatException();
    }
    return List.unmodifiable(values);
  }

  @override
  Future<List<LogicalConversation>> build() async {
    final identity = ref.watch(logicalConversationIdentityProvider);
    if (identity == null) return const [];
    return _queue.run(() => _load(identity));
  }

  Future<void> append({
    required ReadListIdentity identity,
    required UnifiedChatKey source,
    required UnifiedChatKey destination,
    required String cwd,
    required String title,
    required String priorContext,
    required bool pinned,
    required List<({bool byUser, String text})> archive,
  }) => _queue.run(() async {
    void verify() {
      if (!ref.mounted ||
          ref.read(logicalConversationIdentityProvider) != identity ||
          destination.host != source.host ||
          source.agentEngine == destination.agentEngine) {
        throw const UnifiedChatMetadataFailure();
      }
    }

    verify();
    final before = await _load(identity);
    final previous = before.where((group) => group.parts.contains(source)).firstOrNull;
    if (previous != null && (previous.current != source || !sameSwitchDirectory(previous.cwd, cwd)) ||
        before.any((group) => group.parts.contains(destination))) {
      throw const UnifiedChatMetadataFailure();
    }
    final next = [
      for (final group in before)
        if (group != previous) group,
      LogicalConversation(
        parts: List.unmodifiable([...?previous?.parts, if (previous == null) source, destination]),
        cwd: cwd,
        title: previous?.title ?? title,
        archive: List.unmodifiable(archive),
        pinned: previous?.pinned ?? pinned,
        priorContext: priorContext,
        date: DateTime.now().millisecondsSinceEpoch,
      ),
    ];
    final serialized = jsonEncode(next.map((group) => group.toJson()).toList());
    verify();
    final prefs = SharedPreferencesAsync(), key = _key(identity);
    await prefs.setString(key, serialized);
    if (await prefs.getString(key) != serialized) throw const UnifiedChatMetadataFailure();
    if (ref.mounted && ref.read(logicalConversationIdentityProvider) == identity) {
      state = AsyncData(List.unmodifiable(next));
    }
  });
}
