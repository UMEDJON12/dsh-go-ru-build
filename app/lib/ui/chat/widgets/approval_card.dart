// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.
// Layout after DSH Web's ApprovalPanel (warning hairline, warning strip, title,
// monospace command, right-aligned buttons).

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';

import '../../../feel/feel.dart';
import '../../../l10n/host_text.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/phone_tools.dart';
import '../../common/brief_notice.dart';
import '../../common/fluid_bits.dart';
import '../../common/risk_notice.dart';
import '../../common/scroll_edge_fade.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../tool_view.dart';
import 'chat_card.dart';

typedef ApprovalResponder = Future<void> Function(ApprovalRequest request, ApprovalDecision decision);

/// "本对话都允许":允许这一次,并让本对话之后的审批都自动放行。
typedef ApprovalAllowAll = Future<void> Function(ApprovalRequest request);

/// 外部 Agent 的"本对话全部放行":切到 bypass/full-access 并返回失败原因(成功为 null)。
typedef ApprovalAllowForSession = Future<String?> Function(ApprovalRequest request);

final _allowAlwaysPrefix = RegExp(
  r'^(?:always\s+allow|allow\s+always|always|总是允许|始终允许)[\s:：·\-]*',
  caseSensitive: false,
);

/// Formats a backend `allow-always` option label honestly: strips redundant
/// generic prefixes and surfaces the narrow rule scope (`允许此类 · git status`),
/// falling back to concise `允许此类` when the backend sent only a generic label.
String formatAllowAlwaysLabel(L10n l10n, String? rawLabel) {
  final trimmed = rawLabel?.trim() ?? '';
  if (trimmed.isEmpty) return l10n.chatAllowSimilar;
  final scope = trimmed.replaceFirst(_allowAlwaysPrefix, '').trim();
  if (scope.isEmpty) return l10n.chatAllowSimilar;
  return l10n.chatAllowSimilarRule(scope);
}

/// 审批卡:**屏幕上最显眼的东西,但不靠大红色**。
///
/// 本机没有 bash 沙箱,审批是最后一道闸。外壳与标题行是 [ChatCard] 的
/// 「警示」语气:警示色盾牌 + 1px 警示细线,标题直接问「允许运行这条命令？」。
///
/// ```
/// ┌──────────────────────────────────┐
/// │ ⛉ 允许运行这条命令？             │
/// │   运行登录相关测试               │  说明(次级)
/// │ ┌──────────────────────────────┐ │
/// │ │ $ flutter test test/auth     │ │  命令井
/// │ └──────────────────────────────┘ │
/// │   沙箱外运行:需要联网            │  理由(三级)
/// │ [    拒绝    ]  [   允许本次   ] │  等宽两键,主色只给"允许本次"
/// │           本对话都允许           │  更宽的授权降为文字按钮,避免误触
/// └──────────────────────────────────┘
/// ```
class ApprovalCard extends StatefulWidget {
  const ApprovalCard({
    super.key,
    required this.request,
    required this.onRespond,
    this.onAllowAll,
    this.onAllowAlways,
    this.onAllowForSession,
    this.view,
    this.onRiskRouteChanged,
    this.interactive = true,
  });

  final ApprovalRequest request;
  final ApprovalResponder onRespond;
  final bool interactive;

  /// DSH 原生对话的"本对话都允许";null 时不显示。
  final ApprovalAllowAll? onAllowAll;

  /// 外部 Agent 后端提供的窄范围"允许此类";仅在 `request.offersAllowAlways` 为真时显示。
  final ApprovalAllowAll? onAllowAlways;

  /// 外部 Agent 的"本对话全部放行";触发风险确认后切至放行模式。
  final ApprovalAllowForSession? onAllowForSession;
  final ValueChanged<ModalRoute<Object?>>? onRiskRouteChanged;

  /// 对应的工具调用(有的话用它的命令 / 路径做正文)。
  final ToolView? view;

  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

enum _ApprovalBusy { reject, allowOnce, allowAlways, allowForSession }

class _ApprovalCardState extends State<ApprovalCard> {
  _ApprovalBusy? _busy;
  bool _confirming = false;
  bool get _agent => widget.request.raw['options'] is List;
  bool get _canAllowOnce => !_agent || widget.request.agentOptions.any((o) => o.kind == 'allow-once');

  Future<void> _respond(ApprovalDecision decision) async {
    if (decision == ApprovalDecision.allowOnce && !_canAllowOnce) return;
    final state = decision == ApprovalDecision.reject ? _ApprovalBusy.reject : _ApprovalBusy.allowOnce;
    await _run(state, (request) async {
      await widget.onRespond(request, decision);
      return null;
    });
  }

  RiskNotice _rememberPermission(L10n l10n) => RiskNotice(
    id: 'agent.permission.always',
    level: RiskLevel.high,
    title: l10n.agentPermissionAlwaysConfirmTitle,
    body: l10n.agentPermissionAlwaysConfirmBody,
    action: l10n.agentPermissionAlways,
  );

  Future<void> _allowAll() async {
    final allow = widget.onAllowAll;
    if (allow == null || (_agent && !widget.request.offersAllowAlways)) return;
    await _run(_ApprovalBusy.allowForSession, (request) async {
      await allow(request);
      return null;
    }, risk: _agent ? _rememberPermission(context.l10n) : RiskNotices.allowForChat);
  }

  Future<void> _allowAlways() async {
    final allow = widget.onAllowAlways;
    if (allow == null || !widget.request.offersAllowAlways) return;
    await _run(_ApprovalBusy.allowAlways, (request) async {
      await allow(request);
      return null;
    }, risk: _rememberPermission(context.l10n));
  }

  Future<void> _allowForSession() async {
    final allow = widget.onAllowForSession;
    if (allow == null) return;
    await _run(_ApprovalBusy.allowForSession, allow, risk: RiskNotices.allowForChat);
  }

  Future<void> _run(
    _ApprovalBusy state,
    Future<String?> Function(ApprovalRequest request) run, {
    RiskNotice? risk,
  }) async {
    if (_busy != null || _confirming || !widget.interactive) return;
    final request = widget.request;
    final l10n = context.l10n;
    _confirming = true;
    Feel.tap();
    try {
      if (risk != null && !await confirmRisk(context, risk, onRouteChanged: widget.onRiskRouteChanged)) return;
      if (!mounted || !widget.interactive || !identical(widget.request, request)) return;
      setState(() => _busy = state);
      final error = await run(request);
      if (mounted && error != null && error.trim().isNotEmpty) showBriefNotice(context, error.trim());
    } catch (_) {
      if (mounted) showBriefNotice(context, l10n.stateChatApprovalFailed);
    } finally {
      _confirming = false;
      if (mounted && _busy != null) setState(() => _busy = null);
    }
  }

  String get _title {
    final name = widget.view?.name ?? widget.request.toolName;
    return switch (name) {
      'bash' || 'pwsh' => appL10n.chatApproveCommand,
      'write' => appL10n.chatApproveWrite,
      'edit' || 'str_replace_editor' => appL10n.chatApproveEdit,
      'web_fetch' => appL10n.chatApproveWebpage,
      'web_search' => appL10n.chatApproveSearch,
      _ => appL10n.chatApproveTool(name),
    };
  }

  String? _reason(String locale) =>
      localizedHostText(widget.request.displayReason, locale: locale, fallback: widget.request.reason);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = DshColors.of(context);
    final view = widget.view;
    final raw = widget.request.raw;
    final command = view?.command ?? (raw['command'] is String ? raw['command'] as String : null);
    final code = command ?? view?.path;
    final description = view?.arg('description')?.trim();
    final reason = _reason(l10n.localeName);
    final phoneLabel = phoneMcpLabel(widget.request.toolName);
    const button = Size(0, 48);

    return ChatCard(
      icon: AppIcons.approval,
      title: phoneLabel == null ? _title : l10n.chatApproveTool(phoneLabel),
      tone: ChatCardTone.attention,
      titleMaxLines: null,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(ChatCard.inset, 0, ChatCard.inset, ChatCard.inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (phoneLabel != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(widget.request.toolName, style: AppType.monoSmall(color: colors.onSurfaceVariant)),
                ),
              if (description != null && description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(description, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
                ),
              if (code != null && code.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                _CommandWell(text: code.trim(), isCommand: command != null),
              ],
              if (reason != null) ...[
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 148),
                  child: ScrollEdgeFade(
                    child: SingleChildScrollView(
                      key: ValueKey(widget.request.eventId),
                      primary: false,
                      child: Text(reason, style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary)),
                    ),
                  ),
                ),
              ],
              if (widget.interactive) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy == null ? () => _respond(ApprovalDecision.reject) : null,
                        style: OutlinedButton.styleFrom(
                          minimumSize: button,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          side: BorderSide(color: colors.outline.withValues(alpha: 0.5)),
                        ),
                        child: _BusySwap(busy: _busy == _ApprovalBusy.reject, label: l10n.chatDecline),
                      ),
                    ),
                    if (_canAllowOnce) const SizedBox(width: 12),
                    if (_canAllowOnce)
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy == null ? () => _respond(ApprovalDecision.allowOnce) : null,
                          style: FilledButton.styleFrom(
                            minimumSize: button,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: _BusySwap(
                            busy: _busy == _ApprovalBusy.allowOnce,
                            color: colors.onPrimary,
                            label: l10n.chatAllowOnce,
                          ),
                        ),
                      ),
                  ],
                ),
                if (widget.onAllowAlways != null && widget.request.offersAllowAlways) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    key: const ValueKey('approval-allow-always'),
                    onPressed: _busy == null ? _allowAlways : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    child: _BusySwap(
                      busy: _busy == _ApprovalBusy.allowAlways,
                      color: colors.onSecondaryContainer,
                      label: formatAllowAlwaysLabel(l10n, widget.request.allowAlwaysLabel),
                    ),
                  ),
                ],
                if (widget.onAllowForSession != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Center(
                      child: TextButton(
                        key: const ValueKey('approval-allow-session'),
                        onPressed: _busy == null ? _allowForSession : null,
                        style: TextButton.styleFrom(
                          foregroundColor: dsh.warning,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
                        ),
                        child: _BusySwap(
                          busy: _busy == _ApprovalBusy.allowForSession,
                          color: dsh.warning,
                          label: l10n.chatAllowSessionBypass,
                        ),
                      ),
                    ),
                  )
                else if (widget.onAllowAll != null && (!_agent || widget.request.offersAllowAlways))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Center(
                      child: TextButton(
                        onPressed: _busy == null ? _allowAll : null,
                        style: TextButton.styleFrom(
                          foregroundColor: colors.onSurfaceVariant,
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          textStyle: theme.textTheme.labelMedium?.copyWith(fontSize: 13),
                        ),
                        child: _BusySwap(
                          busy: _busy == _ApprovalBusy.allowForSession,
                          label: _agent ? l10n.agentPermissionAlways : l10n.chatAllowForChat,
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CommandWell extends StatelessWidget {
  const _CommandWell({required this.text, required this.isCommand});

  final String text;
  final bool isCommand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = DshColors.of(context);
    final guardedWallpaper = DshSurfaces.maybeOf(context)?.wallpaperGuarded ?? false;
    final dark = theme.brightness == Brightness.dark;
    final style = AppType.mono(color: dsh.codeWellFg);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: guardedWallpaper ? colors.onSurface.withValues(alpha: 0.045) : dsh.codeWellBg,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppShape.radiusSm,
          side: BorderSide(
            color: guardedWallpaper ? colors.onSurface.withValues(alpha: dark ? 0.12 : 0.10) : dsh.codeWellBorder,
            width: 0.5,
          ),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 148),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SizedBox(
            width: double.infinity,
            child: SelectableText.rich(
              TextSpan(
                children: [
                  if (isCommand)
                    TextSpan(
                      text: r'$ ',
                      style: style.copyWith(color: dsh.lineNumberFg),
                    ),
                  TextSpan(text: displayPathIfPath(text, isCommand)),
                ],
              ),
              style: style,
            ),
          ),
        ),
      ),
    );
  }

  static String displayPathIfPath(String text, bool isCommand) => isCommand ? text : displayPath(text);
}

/// 按钮文字与小环交叉淡变(按钮宽度不跟着跳)。
class _BusySwap extends StatelessWidget {
  const _BusySwap({required this.busy, required this.label, this.color});

  final bool busy;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      value: busy ? context.l10n.chatSending : null,
      excludeSemantics: true,
      child: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.quick),
        child: busy
            ? AppMotion.fluid(context)
                  ? QuietArc(
                      key: const ValueKey('busy'),
                      size: 16,
                      color: color ?? Theme.of(context).colorScheme.primary,
                    )
                  : SizedBox.square(
                      key: const ValueKey('busy'),
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: color),
                    )
            : Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, key: const ValueKey('idle')),
      ),
    );
  }
}
