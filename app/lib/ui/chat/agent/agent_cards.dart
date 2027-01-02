import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../common/brief_notice.dart';
import '../../common/smooth_size.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../render/markdown_body.dart';
import '../widgets/chat_card.dart';
import '../widgets/question_card.dart';

/// Which card a backend's question needs: a plan to approve, a sign-in step,
/// or DSH's own question card.
Widget agentQuestionCard({
  required UserQuestionRequest request,
  required QuestionResponder onAnswer,
  required Future<void> Function(UserQuestionRequest request) onDismiss,
}) {
  if (request.questions.isEmpty) return const SizedBox.shrink();
  if (request.isPlanReview) return PlanReviewCard(request: request, onAnswer: onAnswer);
  if (request.isSignIn) return AgentAuthCard(request: request, onAnswer: onAnswer, onDismiss: onDismiss);
  return QuestionCard(request: request, onAnswer: onAnswer, onReject: onDismiss);
}

String localizeAgentPlanChoice(L10n l10n, String source) {
  if (!l10n.localeName.startsWith('ru')) return source;
  return switch (source) {
    'Yes, and auto-accept edits' || '批准，并自动接受编辑' => l10n.agentPlanReviewApproveAutoEdits,
    'Yes, and approve each edit' || '批准，编辑仍逐个确认' => l10n.agentPlanReviewApproveManualEdits,
    'Yes, implement this plan' || '是，实施这个计划' => l10n.agentPlanReviewApprove,
    'Yes, clear context and implement' || '是，清空上下文后实施' => l10n.agentPlanReviewApproveClearContext,
    'No, stay in Plan mode' || '否，留在 Plan 模式' || 'No, keep planning' || '继续规划' => l10n.agentPlanReviewKeep,
    _ => source,
  };
}

String _planText(L10n l10n, String source) {
  if (!l10n.localeName.startsWith('ru')) return source;
  return switch (source) {
    'Claude has a plan. Ready to start?' ||
    'Claude 准备好了计划，要开始执行吗？' ||
    'Implement this plan?' ||
    '要实施这个计划吗？' => l10n.agentPlanReviewReady,
    _ => source,
  };
}

String agentQuestionPrompt(L10n l10n, UserQuestionRequest request) {
  final source = request.questions.firstOrNull?.question ?? '';
  if (request.isPlanReview) return _planText(l10n, source);
  if (request.isSignIn) return localizeAgentAuthText(l10n, source);
  return source;
}

/// Claude Code's ExitPlanMode / Codex's plan review: the plan, the backend's
/// ways to go ahead, and 「继续规划」 with an optional note.
class PlanReviewCard extends StatefulWidget {
  const PlanReviewCard({super.key, required this.request, required this.onAnswer});

  final UserQuestionRequest request;
  final QuestionResponder onAnswer;

  @override
  State<PlanReviewCard> createState() => _PlanReviewCardState();
}

class _PlanReviewCardState extends State<PlanReviewCard> {
  final _note = TextEditingController();
  bool _expanded = false;
  bool _revising = false;
  String? _busy;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  UserQuestion get _question => widget.request.questions.first;

  Future<void> _answer(String label, {String? custom}) async {
    if (_busy != null || label.trim().isEmpty) return;
    Feel.tick();
    setState(() => _busy = label);
    try {
      await widget.onAnswer(widget.request, [
        QuestionAnswer(_question.id, selected: [label], custom: custom),
      ]);
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.stateChatApprovalFailed);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dsh = DshColors.of(context);
    final (:approve, :also, decline: keep) = widget.request.planChoices;
    final plan = _question.detail?.trim() ?? '';
    const button = Size(0, 48);

    return ChatCard(
      icon: AppIcons.planMode,
      title: l10n.agentPlanReviewTitle,
      tone: ChatCardTone.ask,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(ChatCard.inset, 0, ChatCard.inset, ChatCard.inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_question.question.trim().isNotEmpty)
                Text(
                  _planText(l10n, _question.question),
                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              if (plan.isNotEmpty) ...[
                const SizedBox(height: 10),
                AgentPlanWell(text: plan, expanded: _expanded),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    expanded: _expanded,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      style: TextButton.styleFrom(
                        foregroundColor: dsh.textTertiary,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 36),
                      ),
                      icon: Icon(_expanded ? AppIcons.collapse : AppIcons.expand, size: 16),
                      label: Text(_expanded ? l10n.agentPlanReviewCollapse : l10n.agentPlanReviewExpand),
                    ),
                  ),
                ),
              ],
              if (_busy != null) Semantics(liveRegion: true, child: Text(l10n.chatSending)),
              const SizedBox(height: 6),
              SmoothSize(
                duration: AppMotion.of(context, AppMotion.standard),
                curve: AppMotion.std,
                alignment: Alignment.topCenter,
                child: _revising
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _note,
                            autofocus: true,
                            enabled: _busy == null,
                            minLines: 1,
                            maxLines: 5,
                            decoration: InputDecoration(
                              hintText: l10n.agentPlanReviewNoteHint,
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: AppShape.radiusSm),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy == null ? () => setState(() => _revising = false) : null,
                                  style: OutlinedButton.styleFrom(minimumSize: button),
                                  child: Text(l10n.commonCancel),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: FilledButton(
                                  onPressed: _busy == null
                                      ? () => _answer(
                                          keep ?? '',
                                          custom: _note.text.trim().isEmpty ? null : _note.text.trim(),
                                        )
                                      : null,
                                  style: FilledButton.styleFrom(minimumSize: button),
                                  child: Text(l10n.agentPlanReviewSendNote),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (approve.trim().isNotEmpty)
                            FilledButton(
                              onPressed: _busy == null ? () => _answer(approve) : null,
                              style: FilledButton.styleFrom(minimumSize: button),
                              child: Text(localizeAgentPlanChoice(l10n, approve)),
                            ),
                          for (final label
                              in also.where((label) => label.trim().isNotEmpty && label != approve).toSet()) ...[
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: _busy == null ? () => _answer(label) : null,
                              style: OutlinedButton.styleFrom(
                                minimumSize: button,
                                side: BorderSide(color: scheme.outline.withValues(alpha: 0.5)),
                              ),
                              child: Text(localizeAgentPlanChoice(l10n, label)),
                            ),
                          ],
                          if (keep != null && keep.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Center(
                                child: TextButton(
                                  onPressed: _busy == null ? () => setState(() => _revising = true) : null,
                                  style: TextButton.styleFrom(
                                    foregroundColor: scheme.onSurfaceVariant,
                                    minimumSize: const Size(0, 40),
                                    textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
                                  ),
                                  child: Text(localizeAgentPlanChoice(l10n, keep)),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The plan in a quiet well: a few screens' worth folded, the rest on demand.
class AgentPlanWell extends StatelessWidget {
  const AgentPlanWell({super.key, required this.text, required this.expanded});

  final String text;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: MarkdownBody(text: text, selectable: true, accessibilityBlocks: true),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: scheme.onSurface.withValues(alpha: 0.035),
        shape: RoundedSuperellipseBorder(borderRadius: AppShape.radiusSm),
      ),
      child: SmoothSize(
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.std,
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: expanded ? double.infinity : 260),
          child: ShaderMask(
            shaderCallback: (rect) => expanded
                ? const LinearGradient(colors: [Colors.black, Colors.black]).createShader(rect)
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black, Colors.black, Colors.transparent],
                    stops: [0, 0.78, 1],
                  ).createShader(rect),
            blendMode: BlendMode.dstIn,
            child: SingleChildScrollView(physics: const NeverScrollableScrollPhysics(), child: body),
          ),
        ),
      ),
    );
  }
}

/// Translate the bundled Codex prompts only; the exact raw option and
/// device code are retained for the backend.
String localizeAgentAuthText(L10n l10n, String source) {
  if (!l10n.localeName.startsWith('ru')) return source;
  final code = RegExp(r'^(?:Enter this device code on the verification page: |在验证页面输入设备码：)([A-Z0-9-]+)$')
      .firstMatch(source)
      ?.group(1);
  if (code != null) return l10n.agentAuthDeviceCodePrompt(code);
  return switch (source) {
    'Choose a Codex sign-in method' || '选择 Codex 登录方式' => l10n.agentAuthChooseMethod,
    'Built-in ChatGPT OAuth' || '内置 ChatGPT OAuth' => l10n.agentAuthChatGptOAuth,
    'Use dsh-auth; supply in-memory tokens only to first-party routes' ||
    '复用 dsh-auth 登录，只向第一方路由提供内存令牌' => l10n.agentAuthChatGptOAuthDetail,
    'Codex device-code login' || 'Codex 设备码登录' => l10n.agentAuthDeviceCode,
    'Enter a device code in a browser; Codex stores the credential' ||
    '在浏览器输入设备码，凭据由 Codex 保存' => l10n.agentAuthDeviceCodeDetail,
    'API key' => l10n.agentControlAccountApiKey,
    'Enter an OpenAI API key' || '输入 OpenAI API key' => l10n.agentAuthOpenAiKey,
    'This method writes the API key into your Codex credential store' ||
    '此方式会把 API key 写入用户的 Codex 凭据存储' => l10n.agentAuthOpenAiKeyDetail,
    'Waiting for browser authorization; you can cancel this login' ||
    '等待浏览器授权完成；可取消本次登录' => l10n.agentAuthWaitingBrowser,
    'Cancel this login' || '取消本次登录' => l10n.commonCancel,
    _ => source,
  };
}

/// A sign-in step (Codex `/login`): pick a method, open a device-code link,
/// or paste a key that is never shown again.
class AgentAuthCard extends StatefulWidget {
  const AgentAuthCard({super.key, required this.request, required this.onAnswer, required this.onDismiss});

  final UserQuestionRequest request;
  final QuestionResponder onAnswer;
  final Future<void> Function(UserQuestionRequest request) onDismiss;

  @override
  State<AgentAuthCard> createState() => _AgentAuthCardState();
}

class _AgentAuthCardState extends State<AgentAuthCard> {
  final _input = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _answer({String? option, String? custom}) async {
    if (_busy) return;
    Feel.tick();
    setState(() => _busy = true);
    try {
      await widget.onAnswer(widget.request, [
        for (final q in widget.request.questions)
          QuestionAnswer(q.id, selected: option == null ? const [] : [option], custom: custom),
      ]);
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.stateSignInStartFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dismiss() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onDismiss(widget.request);
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.commonFailedTryAgain);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLink(String source) async {
    final link = Uri.tryParse(source);
    if (link != null && (link.scheme == 'https' || link.scheme == 'http') && link.host.isNotEmpty) {
      try {
        if (await launchUrl(link, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Report a short app-local error, not raw platform text.
      }
    }
    if (mounted) showBriefNotice(context, context.l10n.stateLinkOpenFailed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final question = widget.request.questions.first;
    final link = widget.request.link;
    final secret = widget.request.isSecret;
    final freeText = widget.request.allowsFreeText && (secret || question.options.isEmpty);
    const button = Size(0, 48);
    final title = question.header?.trim();

    return ChatCard(
      icon: secret ? AppIcons.lock : AppIcons.link,
      title: title == null || title.isEmpty ? l10n.agentAuthTitle : localizeAgentAuthText(l10n, title),
      tone: ChatCardTone.ask,
      titleMaxLines: 2,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(ChatCard.inset, 0, ChatCard.inset, ChatCard.inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                localizeAgentAuthText(l10n, question.question),
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (question.detail?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 8),
                SelectableText(localizeAgentAuthText(l10n, question.detail!.trim()), style: AppType.mono()),
              ],
              if (link != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => unawaited(_openLink(link)),
                  style: OutlinedButton.styleFrom(minimumSize: button),
                  icon: const Icon(AppIcons.openExternal, size: 18),
                  label: Text(l10n.agentAuthOpenLink),
                ),
              ],
              for (final option in question.options) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busy ? null : () => _answer(option: option.label),
                  style: OutlinedButton.styleFrom(minimumSize: button, alignment: Alignment.centerLeft),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(localizeAgentAuthText(l10n, option.label)),
                      if (option.description?.isNotEmpty == true)
                        Text(
                          localizeAgentAuthText(l10n, option.description!),
                          style: theme.textTheme.bodySmall?.copyWith(color: DshColors.of(context).textTertiary),
                        ),
                    ],
                  ),
                ),
              ],
              if (freeText) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _input,
                  enabled: !_busy,
                  obscureText: secret,
                  enableIMEPersonalizedLearning: !secret,
                  enableSuggestions: !secret,
                  autocorrect: !secret,
                  decoration: InputDecoration(
                    labelText: l10n.agentAuthInputHint,
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: AppShape.radiusSm),
                  ),
                  onSubmitted: (value) {
                    if (!_busy && value.trim().isNotEmpty) unawaited(_answer(custom: value.trim()));
                  },
                ),
              ],
              if (_busy) Semantics(liveRegion: true, child: Text(l10n.statePreparing)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy ? null : () => unawaited(_dismiss()),
                      style: OutlinedButton.styleFrom(minimumSize: button),
                      child: Text(l10n.commonCancel),
                    ),
                  ),
                  if (freeText) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: _input,
                        builder: (context, _) => FilledButton(
                          onPressed: _busy || _input.text.trim().isEmpty
                              ? null
                              : () => _answer(custom: _input.text.trim()),
                          style: FilledButton.styleFrom(minimumSize: button),
                          child: Text(l10n.agentAuthSubmit),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
