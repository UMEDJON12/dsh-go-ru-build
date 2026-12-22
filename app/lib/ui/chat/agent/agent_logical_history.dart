import 'dart:convert';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../diagnostics/secret_mask.dart';
import '../../theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../../../state/logical_conversation.dart';
import '../../../state/unified_chat_metadata.dart';

// Explicit cap below the transport limit; model-specific token budget is
// not advertised by all engines, so acceptance is still decided by the host.
const logicalHistoryMaxBytes = 48 * 1024;

typedef LogicalMessage = ({bool byUser, String text});

/// Text only: do not copy raw events, tool inputs, files or internal reasoning.
List<LogicalMessage> visibleLogicalHistory(Iterable<ChatItem> items) => [
  for (final item in items)
    if (item case UserChatItem(:final text, sourceKind: 'user') when text.trim().isNotEmpty)
      (byUser: true, text: text)
    else if (item case AssistantChatItem(:final text, streaming: false) when text.trim().isNotEmpty)
      (byUser: false, text: text),
];

String logicalHandoffContext(L10n l10n, Iterable<LogicalMessage> messages) {
  String withoutSecrets(String text) {
    final out = StringBuffer();
    var start = 0;
    for (final span in findSecrets(text)) {
      out
        ..write(text.substring(start, span.start))
        ..write(l10n.logicalHistoryHidden);
      start = span.end;
    }
    const secretField = r'(?:password|passwd|(?:access|refresh)[_-]?token|client[_-]?secret|token|api[_-]?key|authorization|пароль)';
    final value = (out..write(text.substring(start))).toString();
    // Consume a complete JSON string, including quotes/backslash escapes,
    // without hiding unrelated fields that follow it.
    final jsonMasked = value.replaceAll(
      RegExp(r'"' + secretField + r'"[ \t]*:[ \t]*"(?:(?:\\.)|[^"\\\r\n])*"', caseSensitive: false),
      l10n.logicalHistoryHidden,
    );
    return jsonMasked.replaceAll(
      RegExp(r'(?:\b' + secretField + r'|пароль)[ \t]*[:=][ \t]*[^\r\n,;]+', caseSensitive: false),
      l10n.logicalHistoryHidden,
    );
  }

  final text = [
    l10n.logicalHistoryPrompt,
    for (final item in messages)
      '${item.byUser ? l10n.logicalHistoryUser : l10n.logicalHistoryAgent}: ${withoutSecrets(item.text)}',
    l10n.logicalHistoryEnd,
  ].join('\n\n');
  // Bound the single draft conservatively; never silently shorten history.
  if (utf8.encode(text).length > logicalHistoryMaxBytes) throw const FormatException();
  return text;
}

class LogicalHistoryButton extends ConsumerWidget {
  const LogicalHistoryButton({super.key, required this.part});
  final UnifiedChatKey part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = visibleLogicalConversations(ref.watch(logicalConversationsProvider));
    final group = records?.where((group) => group.current == part).firstOrNull;
    if (group == null || group.archive.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    return IconButton(
      tooltip: l10n.logicalHistoryArchive,
      icon: const Icon(AppIcons.history),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.logicalHistoryArchive),
          content: SizedBox(
            width: 560,
            height: MediaQuery.sizeOf(context).height * .55,
            child: ListView.builder(
              itemCount: group.archive.length,
              itemBuilder: (_, index) {
                final item = group.archive[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SelectableText(
                    '${item.byUser ? l10n.logicalHistoryUser : l10n.logicalHistoryAgent}: ${maskSecrets(item.text)}',
                  ),
                );
              },
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(l10n.commonCancel))],
        ),
      ),
    );
  }
}
