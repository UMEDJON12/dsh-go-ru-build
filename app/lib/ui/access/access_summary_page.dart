// First run, after the walk: where each item ended up, a way back to any
// that is still off, and what happens next for voice.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/access_state.dart';
import '../common/overview_card.dart' show OverviewChevron;
import '../onboarding/onboarding_scaffold.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'access_text.dart';
import 'system_access_route.dart';

/// ```
///   ▣  还有 1 项没开
///      随时可在「设置 › 系统权限」补开
///   ╭──────────────────────────────────╮
///   │ ▢ 允许使用麦克风          已开启   │
///   │ ▢ 允许通知               未开启 › │
///   │ ▢ 允许后台高耗电          已去设置 › │
///   ╰──────────────────────────────────╯
///   语音模型（约 241 MB）会在引擎就绪后开始下载…
///   (               继续               )
/// ```
class AccessSummaryPage extends ConsumerWidget {
  const AccessSummaryPage({super.key, required this.items, required this.voice, required this.onDone});

  /// What the picked features need, in walk order.
  final List<AccessItem> items;

  /// 语音输入 was picked and has a model: it downloads once the engine is up.
  final bool voice;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final readings = ref.watch(accessReadingsProvider).value ?? const AccessReadings();
    final visited = ref.watch(accessVisitedProvider);
    final rows = [
      for (final item in items)
        if (accessStateOf(item, readings, visited) case final state?) (item, state),
    ];
    final left = rows.where((r) => !r.$2.settled).length;
    // The summary card fills OnboardingScaffold's capped, padded column.
    // Calculate the width here: a SettingsTile value would use a LayoutBuilder
    // under the scaffold's IntrinsicHeight, which cannot measure that child.
    final safeWidth = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal;
    final cardWidth = math.min(safeWidth, 440.0) - 48;
    final theme = Theme.of(context);
    final warning = DshColors.of(context).warning;

    Widget itemRow(AccessItem item, AccessState state) {
      final canOpen = state != AccessState.on;
      final rightPadding = canOpen ? SettingsMetrics.trailingPad : SettingsMetrics.inset;
      final statusWidth = math.max(0.0, (cardWidth - SettingsMetrics.inset - rightPadding) * 0.48);
      return SettingsTile(
        key: ValueKey('access-item-${item.name}'),
        icon: item.icon,
        tinted: false,
        title: item.title(l10n, vendor: readings.vendor),
        chevron: false,
        onTap: canOpen ? () => openAccessItem(context, item) : null,
        trailing: Padding(
          // Keep SettingsTile's 12dp value gap and its value/chevron inset.
          padding: EdgeInsetsDirectional.only(start: 4, end: rightPadding - SettingsMetrics.trailingPad),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: statusWidth),
                child: Text(
                  state.label(l10n),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: state == AccessState.off ? warning : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (canOpen) ...[const SizedBox(width: 4), const OverviewChevron()],
            ],
          ),
        ),
      );
    }

    return OnboardingScaffold(
      children: [
        const Spacer(),
        OnboardingHeader(
          icon: left == 0 ? AppIcons.completed : AppIcons.systemAccess,
          title: left == 0 ? l10n.accessSummaryAllSet : l10n.accessSummaryLeft(left),
          message: l10n.accessSummaryMessage,
        ),
        const SizedBox(height: 28),
        SettingsSection(
          key: const ValueKey('access-summary-card'),
          margin: EdgeInsets.zero,
          footer: voice
              ? Text(l10n.accessVoiceDownload(voiceModelApproxMb), key: const ValueKey('access-voice'))
              : null,
          children: [for (final (item, state) in rows) itemRow(item, state)],
        ),
        const Spacer(flex: 2),
        const SizedBox(height: 24),
        FilledButton(key: const ValueKey('access-summary-done'), onPressed: onDone, child: Text(l10n.commonContinue)),
      ],
    );
  }
}
