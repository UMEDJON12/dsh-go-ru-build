// SPDX-License-Identifier: AGPL-3.0-only
// Spoken summaries use only the visible transcript, never hidden protocol
// state. The original arguments, response and copy actions stay untouched.
import 'package:dsh_client/dsh_client.dart';

import '../../l10n/l10n.dart';
import 'run_info.dart';
import 'step_excerpt.dart';
import 'step_parameters.dart';
import 'tool_view.dart';

/// Index once for the sheet/tab, not on every elapsed-clock tick. Do not use
/// the nearest/last answer: concurrent calls and retries may share a step.
final class StepReplies {
  StepReplies(Iterable<ChatItem> items) {
    for (final item in items) {
      if (item is AssistantChatItem) {
        if (item.seq case final seq?) {
          _bySeq[seq] = item;
        } else if (item.streaming && item.rowKey != null) {
          _drafts[item.rowKey!] = item;
        }
      }
    }
  }

  final _bySeq = <int, AssistantChatItem>{};
  final _drafts = <String, AssistantChatItem>{};

  AssistantChatItem? forSpan(int turn, TraceSpan span) {
    if (span.kind != TraceKind.model) return null;
    if (span.seq >= 0) return _bySeq[span.seq];
    return span.open ? _drafts['m$turn.${span.step}'] : null;
  }
}

String _timed(String words, Duration? duration) {
  if (duration == null || duration.isNegative) return words;
  var time = duration.inMilliseconds < 100 ? appL10n.stepReaderInstant : formatSpan(duration);
  if (AppLocale.isRussian) time = time.replaceAll('.', ',');
  return appL10n.activityTraceGroupSemantics(words, time);
}

String describeTraceSpan(
  TraceSpan span, {
  required bool detailed,
  ToolChatItem? tool,
  AssistantChatItem? reply,
  String? displayThought,
  Duration? duration,
}) {
  final l = appL10n;
  final elapsed = duration ?? span.duration;
  if (span.kind == TraceKind.model) {
    final label = spanLabel(span);
    final thinking = spokenThought(displayThought ?? reply?.reasoning ?? '');
    final answer = stepExcerpt(reply?.text ?? '', detailed ? 240 : 96);
    return _timed(
      [
        if (thinking.isNotEmpty) '${l.activityThinking}: $thinking' else label.title,
        if (answer.isNotEmpty && (thinking.isEmpty || detailed || span.hasText && span.toolCalls == 0))
          '${l.stepReaderResponse}: $answer',
        if (label.detail.isNotEmpty) label.detail,
        if (span.cutShort || span.interrupted) l.commonStopped else if (span.open) l.stepReaderRunning,
      ].join('. '),
      elapsed,
    );
  }
  final view = viewOfSpan(span, tool);
  if (span.kind == TraceKind.approval) {
    final decision = switch (span.outcome) {
      ApprovalOutcome.allowedOnce => l.activityApprovalAllowed,
      ApprovalOutcome.rejected => l.commonDeclined,
      ApprovalOutcome.cancelled => l.commonCancelled,
      ApprovalOutcome.unavailable => l.activityApprovalUnanswered,
      ApprovalOutcome.unknown => l.activityApprovalAnswered,
      _ =>
        span.open
            ? l.commonWaitingApproval
            : span.cutShort
            ? l.commonStopped
            : l.activityWaitingApproval,
    };
    return _timed([l.activityWaitingApproval, _action(view, detailed), decision].join('. '), elapsed);
  }
  return describeTool(view, detailed: detailed, duration: elapsed, span: span);
}

/// Share the same label between the inline chat, the step list in the bottom
/// sheet, the session history and the list of calls inside a model step.
String describeTool(ToolView view, {required bool detailed, Duration? duration, TraceSpan? span}) {
  final l = appL10n;
  final t = view.item;
  final status = switch (t.status) {
    ToolStatus.denied => l.commonDeclined,
    ToolStatus.cancelled => l.commonCancelled,
    ToolStatus.awaitingApproval => l.commonWaitingApproval,
    _ when span?.cutShort ?? false => l.commonStopped,
    _ when view.sandboxBlocked => l.activityStepNeedsPermission,
    _ when span?.failed == true || t.status == ToolStatus.failed => l.commonFailed,
    _ when view.phoneResult != null => view.phoneResult!.word,
    ToolStatus.streaming ||
    ToolStatus.running => span?.kind == TraceKind.question ? l.commonWaitingAnswer : l.stepReaderRunning,
    _ => l.stepReaderSuccess,
  };
  final excerpt = view.isActive || t.status == ToolStatus.denied || t.status == ToolStatus.cancelled
      ? ''
      : _result(t, detailed ? 320 : 105);
  return _timed(
    [
      _action(view, detailed),
      status,
      if (excerpt.isNotEmpty)
        '${l.chatResult}: $excerpt'
      else if (status == l.stepReaderSuccess && t.resultParts.isEmpty && span?.cutShort != true)
        l.stepReaderNoResult,
    ].join('. '),
    duration,
  );
}

String _action(ToolView view, bool detailed) {
  final limit = detailed ? 320 : 104;
  final name = view.name;
  final delegated = isAgentBridge(name);
  final verb = view.verb;
  final known = !delegated && name.isNotEmpty && !name.startsWith('mcp__') && verb != name;
  if (known) {
    // In particular never speak the job id as a job's purpose.
    final param = switch (name) {
      'job_output' || 'job_kill' || 'get_goal' || 'job_list' || 'list_subagent_models' => '',
      'web_fetch' => view.arg('url') ?? '',
      'read' || 'write' || 'edit' || 'read_image' || 'str_replace_editor' => view.path ?? '',
      'create_goal' || 'update_goal' => view.arg('objective') ?? view.arg('description') ?? '',
      'interrupt_agent' || 'subagent_fork' => view.arg('description') ?? '',
      _ => view.summary,
    };
    final detail = stepExcerpt(param, limit);
    return detail.isEmpty ? verb : '$verb: $detail';
  }
  return externalAction(args: view.args, name: name, verb: verb, detailed: detailed);
}

String _result(ToolChatItem item, int limit) {
  var budget = 40;
  String extract(Object? value, int depth) {
    if (depth > 6 || --budget < 0) return '';
    if (value is String) {
      if (value.isEmpty) return '';
      final trimmed = value.trimLeft();
      // Protocol envelopes can include whole credential maps. Only pass
      // through named, human-readable fields, not their raw serialization.
      if (trimmed.startsWith('{') || trimmed.startsWith('[{') || trimmed.startsWith('["')) {
        return extract(decodeStepPayload(trimmed), depth + 1);
      }
      return stepExcerpt(trimmed, limit);
    }
    if (value is List) {
      for (final part in value.take(6)) {
        final candidate = extract(part, depth + 1);
        if (candidate.isNotEmpty) return candidate;
      }
    } else if (value is Map) {
      final fields = <String, Object?>{
        for (final e in value.entries.take(60))
          if (e.key is String && (e.key as String).length <= 64) stepFieldKey(e.key as String): e.value,
      };
      for (final field in [
        if (item.status == ToolStatus.failed) ...['stderr', 'error', 'reason'],
        'summary',
        'stdout',
        'output',
        'text',
        'result',
        'content',
        'message',
        'response',
        'lines',
        'data',
        'stderr',
        'error',
      ]) {
        if (!fields.containsKey(field)) continue;
        final candidate = extract(fields[field], depth + 1);
        if (candidate.isNotEmpty) return candidate;
      }
    }
    return '';
  }

  for (final part in item.resultParts.whereType<TextPart>().take(6)) {
    final candidate = extract(part.text, 0);
    if (candidate.isNotEmpty) return candidate;
  }
  return extract(item.failure?.reason ?? item.meta, 0);
}
