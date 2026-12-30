// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../common/app_sheet.dart';
import '../../common/pressable.dart';
import '../../common/sheet_title_bar.dart';
import '../../common/smooth_size.dart';
import '../../providers/antigravity_controller.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../composer.dart';

String _formatShortPercent(double value) => '${value.round()}%';

String _formatSpokenPercent(BuildContext context, double value) {
  final lang = Localizations.localeOf(context).languageCode;
  final raw = value.toStringAsFixed(1).replaceFirst(RegExp(r'\.?0+$'), '');
  final localized = (lang == 'ru' || lang == 'es') ? raw.replaceFirst('.', ',') : raw;
  return '$localized%';
}

String _quotaSemanticsLabel(BuildContext context, AgState ag, {required bool loading}) {
  final l10n = context.l10n;
  final five = ag.fiveHourWindow?.remaining;
  final weekly = ag.weeklyWindow?.remaining;
  final prefix = l10n.agQuotaSemanticsPrefix;
  final hint = l10n.agQuotaHint;
  final parts = <String>[
    if (five != null) l10n.agQuotaSemanticsFive(_formatSpokenPercent(context, five)),
    if (weekly != null) l10n.agQuotaSemanticsWeekly(_formatSpokenPercent(context, weekly)),
  ];
  if (parts.isNotEmpty) {
    final body = parts.join(', ');
    final tail = loading ? ' (${l10n.agQuotaSemanticsLoading})' : '';
    return '$prefix: $body$tail. $hint';
  }
  final body = loading ? l10n.agQuotaSemanticsLoading : l10n.agQuotaSemanticsUnknown;
  return '$prefix: $body. $hint';
}

/// Compact quota chip shown next to the model pill for `acp:agy` on Android local host.
class AntigravityQuotaPill extends ConsumerWidget {
  const AntigravityQuotaPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ag = ref.watch(antigravityProvider);
    final loading = ag.busy && ag.action == 'quota';
    final five = ag.fiveHourWindow?.remaining;
    final visual = five != null
        ? l10n.agQuotaPillFiveHour(_formatShortPercent(five))
        : loading
        ? l10n.agQuotaPillLoading
        : l10n.agQuotaPillShort;
    final semanticsLabel = _quotaSemanticsLabel(context, ag, loading: loading);

    void onTap() {
      Composer.prepareFooterAction(context);
      unawaited(showAntigravityQuotaSheet(context));
    }

    return Semantics(
      button: true,
      excludeSemantics: true,
      label: semanticsLabel,
      onTap: onTap,
      child: Pressable(
        behavior: HitTestBehavior.translucent,
        child: InkResponse(
          key: const ValueKey('composer-ag-quota'),
          onTap: onTap,
          highlightShape: BoxShape.rectangle,
          borderRadius: AppShape.radiusLg,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: ShapeDecoration(color: colors.onSurface.withValues(alpha: 0.06), shape: const StadiumBorder()),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: SmoothSize(
                duration: AppMotion.of(context, AppMotion.quick),
                curve: AppMotion.std,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  visual,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 12.5,
                    color: colors.onSurface,
                    fontWeight: FontWeight.w400,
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

/// Accessible bottom sheet displaying both Antigravity quota windows and a refresh action.
Future<void> showAntigravityQuotaSheet(BuildContext context) => showAppSheet<void>(
  context,
  isScrollControlled: true,
  dismissal: SheetDismissal.button,
  builder: (_) => const _AntigravityQuotaSheetBody(),
);

class _AntigravityQuotaSheetBody extends ConsumerWidget {
  const _AntigravityQuotaSheetBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ag = ref.watch(antigravityProvider);
    final loading = ag.busy && ag.action == 'quota';
    final now = DateTime.now();
    final windows = <GeminiWindow>[
      ?ag.fiveHourWindow,
      ?ag.weeklyWindow,
    ];
    final errorMessage = ag.action == 'quota' && ag.failure.isNotEmpty ? ag.message : null;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitleBar(l10n.agQuotaSheetTitle),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SheetTitleBar.inset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (loading) ...[
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                l10n.agQuotaRefreshing,
                                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (errorMessage != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.errorContainer.withValues(alpha: 0.45),
                          borderRadius: AppShape.radiusMd,
                        ),
                        child: Text(
                          errorMessage,
                          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onErrorContainer),
                        ),
                      ),
                    ),
                  ],
                  if (windows.isEmpty && !loading) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        l10n.agQuotaEmpty,
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ),
                  ],
                  for (final window in windows) ...[
                    Semantics(
                      container: true,
                      child: Container(
                        key: ValueKey(window.weekly ? 'ag-quota-window-weekly' : 'ag-quota-window-five'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.onSurface.withValues(alpha: 0.05),
                          borderRadius: AppShape.radiusMd,
                        ),
                        child: Text(
                          window.describe(now),
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: FilledButton.icon(
                      key: const ValueKey('ag-quota-sheet-refresh'),
                      onPressed: ag.busy
                          ? null
                          : () => unawaited(ref.read(antigravityProvider.notifier).run('quota')),
                      icon: const Icon(AppIcons.refresh, size: 18),
                      label: Text(loading ? l10n.agQuotaRefreshing : l10n.agQuotaRefresh),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
