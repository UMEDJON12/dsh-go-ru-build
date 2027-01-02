import 'dart:async';
import 'dart:math' as math;

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/question_text.dart';
import '../../../state/chat_state.dart' show QuestionInput;
import '../../common/pressable.dart';
import '../../common/reader_icon_button.dart';
import '../../common/unfocused_editing_actions.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../widgets/question_card.dart' show QuestionResponder;

/// Docked frosted-glass card for official ACP Form Elicitation
/// (`elicitation/create`, `mode: "form"`), e.g. `/grill-me` and `ask_question`.
///
/// Renders directly in the bottom composer area of [AgentChatScreen] with full
/// Jieshuo+ / TalkBack accessibility:
/// - Full multi-line wrapping on every prompt, option label, and description
///   (zero ellipsis truncation).
/// - Single-swipe accessible option rows with radio/checkbox semantics.
/// - Inline custom-answer fields for paired `*_other` properties and direct
///   inputs for standalone text/number questions.
/// - Bottom **Submit** (`accept`) + **Skip** (`decline`) action pair, header
///   **Cancel** (`cancel`), and prominent **Stop** button while a turn runs.
class AcpElicitationCard extends StatefulWidget {
  const AcpElicitationCard({
    super.key,
    required this.request,
    required this.onSubmit,
    required this.onDecline,
    required this.onCancel,
    this.running = false,
    this.stopping = false,
    this.onStop,
    this.onFocusReturn,
  });

  final UserQuestionRequest request;
  final QuestionResponder onSubmit;
  final Future<void> Function(UserQuestionRequest request) onDecline;
  final Future<void> Function(UserQuestionRequest request) onCancel;
  final bool running;
  final bool stopping;
  final VoidCallback? onStop;
  final VoidCallback? onFocusReturn;

  @override
  State<AcpElicitationCard> createState() => _AcpElicitationCardState();
}

enum _BusyAction { submit, decline, cancel }

class _AcpElicitationCardState extends State<AcpElicitationCard> {
  final FocusNode _headerFocus = FocusNode(debugLabel: 'acp-elicitation-header');
  late List<Set<int>> _picked;
  late List<TextEditingController> _custom;
  _BusyAction? _busy;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _initFields();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusHeaderAndAnnounce());
  }

  @override
  void didUpdateWidget(AcpElicitationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.request.sameForm(widget.request)) {
      _disposeControllers();
      _initFields();
      _busy = null;
      _validationError = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusHeaderAndAnnounce());
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    _headerFocus.dispose();
    super.dispose();
  }

  void _initFields() {
    final questions = widget.request.questions;
    final rawQuestions = widget.request.raw['questions'];
    final rawList = rawQuestions is List ? rawQuestions : const [];
    _picked = [
      for (var i = 0; i < questions.length; i++) _defaultPicked(questions[i], i < rawList.length ? rawList[i] : null),
    ];
    _custom = [for (final _ in questions) TextEditingController()];
  }

  Set<int> _defaultPicked(UserQuestion question, Object? rawItem) {
    final picked = <int>{};
    if (rawItem is Map && rawItem['defaultSelected'] is List) {
      final defaults = (rawItem['defaultSelected'] as List).whereType<String>().toSet();
      final visible = _visibleOptions(question);
      for (var j = 0; j < visible.length; j++) {
        if (defaults.contains(visible[j].label)) picked.add(j);
      }
    }
    return picked;
  }

  void _disposeControllers() {
    for (final c in _custom) {
      c.dispose();
    }
  }

  void _focusHeaderAndAnnounce() {
    if (!mounted) return;
    _headerFocus.requestFocus();
    final l10n = context.l10n;
    final title = _announceSubject(l10n);
    unawaited(SemanticsService.announce(l10n.acpElicitationAnnounceOpened(title), Directionality.of(context)));
  }

  String _announceSubject(L10n l10n) {
    final msg = widget.request.elicitationMessage?.trim();
    if (msg != null && msg.isNotEmpty) return msg;
    final first = widget.request.questions.firstOrNull?.promptText(l10n).trim();
    if (first != null && first.isNotEmpty) return first;
    return l10n.acpElicitationTitle;
  }

  /// Visible choice rows for question [q]. Filters out the synthetic "Skip"
  /// option injected for non-required fields because optional fields can be
  /// left blank directly in this card.
  List<QuestionOption> _visibleOptions(UserQuestion q) {
    final skip = q.skipOptionLabel;
    if (skip == null || q.required) return q.options;
    return [
      for (final option in q.options)
        if (option.label != skip) option,
    ];
  }

  bool _showsCustomInput(int index) {
    final q = widget.request.questions[index];
    final options = _visibleOptions(q);
    return q.hasOther || options.isEmpty || widget.request.acceptsCustomAnswer(index);
  }

  String? _customText(int index) {
    if (!_showsCustomInput(index)) return null;
    final text = _custom[index].text.trim();
    return text.isEmpty ? null : text;
  }

  bool _questionAnswered(int index) {
    final q = widget.request.questions[index];
    if (!q.required) return true;
    return _picked[index].isNotEmpty || _customText(index) != null;
  }

  bool get _canSubmit {
    for (var i = 0; i < widget.request.questions.length; i++) {
      if (!_questionAnswered(i)) return false;
    }
    return true;
  }

  void _toggleOption(int qIndex, int optionIndex, bool multi) {
    if (_busy != null) return;
    Feel.tick();
    setState(() {
      _validationError = null;
      final picked = _picked[qIndex];
      if (picked.remove(optionIndex)) return;
      if (!multi) picked.clear();
      picked.add(optionIndex);
    });
  }

  Future<void> _submit() async {
    if (_busy != null) return;
    final l10n = context.l10n;
    if (!_canSubmit) {
      setState(() => _validationError = l10n.acpElicitationRequiredError);
      unawaited(SemanticsService.announce(l10n.acpElicitationRequiredError, Directionality.of(context)));
      return;
    }
    Feel.tap();
    setState(() {
      _busy = _BusyAction.submit;
      _validationError = null;
    });
    final questions = widget.request.questions;
    final answers = [
      for (var i = 0; i < questions.length; i++)
        QuestionAnswer(
          questions[i].id,
          selected: () {
            final visible = _visibleOptions(questions[i]);
            return [
              for (var j = 0; j < visible.length; j++)
                if (_picked[i].contains(j)) visible[j].label,
            ];
          }(),
          custom: _customText(i),
        ),
    ];
    try {
      await widget.onSubmit(widget.request, answers);
      if (mounted) {
        unawaited(SemanticsService.announce(l10n.acpElicitationAnnounceSubmitted, Directionality.of(context)));
        widget.onFocusReturn?.call();
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _decline() async {
    if (_busy != null) return;
    final l10n = context.l10n;
    Feel.tap();
    setState(() {
      _busy = _BusyAction.decline;
      _validationError = null;
    });
    try {
      await widget.onDecline(widget.request);
      if (mounted) {
        unawaited(SemanticsService.announce(l10n.acpElicitationAnnounceSkipped, Directionality.of(context)));
        widget.onFocusReturn?.call();
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _cancel() async {
    if (_busy != null) return;
    final l10n = context.l10n;
    Feel.tap();
    setState(() {
      _busy = _BusyAction.cancel;
      _validationError = null;
    });
    try {
      await widget.onCancel(widget.request);
      if (mounted) {
        unawaited(SemanticsService.announce(l10n.acpElicitationAnnounceCancelled, Directionality.of(context)));
        widget.onFocusReturn?.call();
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  TextInputType _keyboardTypeFor(UserQuestion q) => switch (q.fieldKind) {
    'integer' => const TextInputType.numberWithOptions(signed: true),
    'number' => const TextInputType.numberWithOptions(decimal: true, signed: true),
    _ => TextInputType.multiline,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final l10n = context.l10n;
    final media = MediaQuery.of(context);
    final keyboardOpen = media.viewInsets.bottom > 0;
    final availableHeight = math.max(
      220.0,
      media.size.height - media.padding.top - media.padding.bottom - media.viewInsets.bottom,
    );
    final maxCardHeight = math.min(availableHeight * (keyboardOpen ? 0.72 : 0.58), 520.0);
    final message = widget.request.elicitationMessage?.trim();
    final questions = widget.request.questions;
    final busy = _busy != null;

    const buttonMinSize = Size.fromHeight(48);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 10);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxCardHeight),
          child: GlassSurface(
            key: const ValueKey('acp-elicitation-card'),
            tier: GlassTier.sheet,
            borderRadius: AppShape.radiusXl,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Header: title + optional Stop + explicit Cancel ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Icon(AppIcons.question, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Focus(
                          focusNode: _headerFocus,
                          child: Semantics(
                            header: true,
                            child: Text(
                              l10n.acpElicitationTitle,
                              softWrap: true,
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                        ),
                      ),
                      if (widget.running && widget.onStop != null)
                        Semantics(
                          button: true,
                          label: l10n.acpElicitationStop,
                          excludeSemantics: true,
                          child: TextButton.icon(
                            key: const ValueKey('acp-elicitation-stop'),
                            onPressed: widget.stopping ? null : widget.onStop,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              foregroundColor: colors.danger,
                            ),
                            icon: const Icon(AppIcons.stop, size: 16),
                            label: Text(l10n.acpElicitationStop),
                          ),
                        ),
                      readerIconButton(
                        key: const ValueKey('acp-elicitation-cancel'),
                        tooltip: l10n.acpElicitationCancel,
                        icon: _busy == _BusyAction.cancel
                            ? SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurfaceVariant),
                              )
                            : Icon(AppIcons.close, size: 20, color: scheme.onSurfaceVariant),
                        onPressed: busy ? null : () => unawaited(_cancel()),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.4)),
                // ── Scrollable form body (all questions in one card) ──
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (message != null && message.isNotEmpty) ...[
                          Text(
                            message,
                            softWrap: true,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        for (var i = 0; i < questions.length; i++) ...[
                          if (i > 0) ...[
                            const SizedBox(height: 16),
                            Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.35)),
                            const SizedBox(height: 14),
                          ],
                          _buildQuestionBlock(context, i, questions[i], questions.length, message),
                        ],
                        if (_validationError case final err?) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              err,
                              softWrap: true,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.danger,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // ── Footer: Skip (decline) + Submit (accept) ──
                Divider(height: 1, thickness: 0.5, color: scheme.outlineVariant.withValues(alpha: 0.4)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('acp-elicitation-skip'),
                          style: FilledButton.styleFrom(
                            minimumSize: buttonMinSize,
                            padding: buttonPadding,
                            foregroundColor: scheme.onSurface,
                            backgroundColor: scheme.onSurface.withValues(alpha: 0.06),
                          ),
                          onPressed: busy ? null : () => unawaited(_decline()),
                          child: _busy == _BusyAction.decline
                              ? SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSurface),
                                )
                              : Text(l10n.acpElicitationSkip, textAlign: TextAlign.center, softWrap: true),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('acp-elicitation-submit'),
                          style: FilledButton.styleFrom(
                            minimumSize: buttonMinSize,
                            padding: buttonPadding,
                          ),
                          onPressed: busy ? null : () => unawaited(_submit()),
                          child: _busy == _BusyAction.submit
                              ? SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onPrimary),
                                )
                              : Text(l10n.acpElicitationSubmit, textAlign: TextAlign.center, softWrap: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuestionBlock(
    BuildContext context,
    int index,
    UserQuestion question,
    int total,
    String? topMessage,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    final l10n = context.l10n;
    final options = _visibleOptions(question);
    final showCustom = _showsCustomInput(index);
    final busy = _busy != null;

    // Avoid duplicating the card-level message inside the first question's detail.
    final rawDetail = question.detailText(l10n)?.trim();
    String? detail;
    if (rawDetail != null && rawDetail.isNotEmpty) {
      if (index == 0 && topMessage != null && topMessage.isNotEmpty) {
        final lines = rawDetail
            .split('\n')
            .where((line) => line.trim() != topMessage && line.trim() != question.error?.trim())
            .join('\n')
            .trim();
        detail = lines.isEmpty ? null : lines;
      } else {
        detail = rawDetail;
      }
    }

    final metaParts = <String>[
      if (total > 1) l10n.acpElicitationQuestionCounter(index + 1, total),
      question.required ? l10n.acpElicitationRequired : l10n.acpElicitationOptional,
      if (options.isNotEmpty) (question.multiSelect ? l10n.acpElicitationMultiHint : l10n.acpElicitationSingleHint),
    ];

    final customLabel = (question.otherTitle?.trim().isNotEmpty == true)
        ? question.otherTitle!.trim()
        : l10n.acpElicitationCustomLabel;
    final customHint = (question.otherDescription?.trim().isNotEmpty == true)
        ? question.otherDescription!.trim()
        : l10n.acpElicitationCustomHint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            question.promptText(l10n),
            softWrap: true,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, height: 1.38),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          metaParts.join(' · '),
          softWrap: true,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary, height: 1.35),
        ),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            detail,
            softWrap: true,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
        ],
        if (question.error case final err? when err.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              err,
              softWrap: true,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.danger, fontWeight: FontWeight.w500),
            ),
          ),
        ],
        for (var j = 0; j < options.length; j++)
          _AcpOptionRow(
            key: ValueKey('acp-option-$index-$j'),
            label: question.choiceText(options[j].label, l10n),
            description: question.choiceDescription(options[j], l10n),
            selected: _picked[index].contains(j),
            multi: question.multiSelect,
            enabled: !busy,
            onTap: () => _toggleOption(index, j, question.multiSelect),
          ),
        if (showCustom) ...[
          const SizedBox(height: 10),
          if (options.isNotEmpty) ...[
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  customLabel,
                  softWrap: true,
                  style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ],
          UnfocusedEditingActions(
            label: options.isNotEmpty ? customLabel : question.promptText(l10n),
            controller: _custom[index],
            readOnly: busy,
            singleLine: question.fieldKind == 'integer' || question.fieldKind == 'number',
            onChanged: (_) {
              if (_validationError != null) setState(() => _validationError = null);
              else setState(() {});
            },
            builder: (context, focus) => TextField(
              key: ValueKey('acp-custom-$index'),
              controller: _custom[index],
              focusNode: focus,
              enabled: !busy,
              keyboardType: _keyboardTypeFor(question),
              minLines: 1,
              maxLines: 4,
              onChanged: (_) {
                if (_validationError != null) setState(() => _validationError = null);
                else setState(() {});
              },
              decoration: InputDecoration(
                isDense: true,
                hintText: customHint,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                filled: true,
                fillColor: scheme.onSurface.withValues(alpha: 0.045),
                border: const OutlineInputBorder(
                  borderRadius: AppShape.radiusMd,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppShape.radiusMd,
                  borderSide: BorderSide(color: scheme.primary, width: 1.5),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AcpOptionRow extends StatelessWidget {
  const _AcpOptionRow({
    super.key,
    required this.label,
    required this.description,
    required this.selected,
    required this.multi,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String? description;
  final bool selected;
  final bool multi;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    final subFg = selected ? scheme.onPrimaryContainer.withValues(alpha: 0.82) : scheme.onSurfaceVariant;
    final icon = selected
        ? (multi ? AppIcons.checkboxOn : AppIcons.radioOn)
        : (multi ? AppIcons.checkboxOff : AppIcons.radioOff);
    final desc = description?.trim();
    final semanticLabel = desc != null && desc.isNotEmpty ? '$label, $desc' : label;
    final duration = AppMotion.of(context, AppMotion.quick);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        container: true,
        enabled: enabled,
        checked: selected,
        inMutuallyExclusiveGroup: !multi,
        label: semanticLabel,
        onTap: enabled ? onTap : null,
        excludeSemantics: true,
        child: Pressable(
          enabled: enabled,
          behavior: HitTestBehavior.translucent,
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.std,
            decoration: ShapeDecoration(
              color: selected ? scheme.primaryContainer : scheme.onSurface.withValues(alpha: 0.04),
              shape: Squircle.border(
                12,
                side: BorderSide(
                  color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.5),
                  width: selected ? 1.25 : 0.75,
                ),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: enabled ? onTap : null,
                customBorder: Squircle.border(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            icon,
                            size: 20,
                            color: selected ? scheme.primary : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                softWrap: true,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: fg,
                                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                                  height: 1.35,
                                ),
                              ),
                              if (desc != null && desc.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  desc,
                                  softWrap: true,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: subFg,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
