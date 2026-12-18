// The two keys that fold and unfold 对话详情 beside the
// chat. They take turns on one spot — the window's top-right corner — so the
// key stays under the finger: the panel's own key while it shows, the chat
// header's corner key once it is folded (DSH Web's expand button lives in
// the conversation header's corner the same way).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/adaptive_layout_state.dart';
import '../../common/smooth_size.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../page_frame.dart' show GlassIconButton;
import 'adaptive_layout.dart';
import 'adaptive_scaffold.dart';

/// The glyph of both keys: a frame with a column on its right.
const detailPanelIcon = AppIcons.sidebar;

/// TalkBack and Jieshuo use a horizontal swipe to change focus, so
/// the otherwise gesture-only compact panel needs a real header key.
/// Only the top-level chat gets a callback; never cover a child route.
class ReaderQuickPanel extends InheritedWidget {
  const ReaderQuickPanel({super.key, required this.open, required super.child});
  final VoidCallback? open;

  static VoidCallback? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ReaderQuickPanel>()?.open;

  @override
  bool updateShouldNotify(ReaderQuickPanel oldWidget) => open != oldWidget.open;
}

/// The chat header's corner key: unfolds 对话详情 again. Draws nothing on
/// phones unless accessibility navigation needs the gesture alternative. Goes last in
/// the header row, after the new-chat key.
class DetailPanelKey extends ConsumerWidget {
  const DetailPanelKey({super.key, this.gap = AdaptiveMetrics.gap});

  /// Space before the key (the header's gap between pieces).
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shows = AdaptiveChrome.maybeOf(context)?.showsPanelKey ?? false;
    final openQuick = !shows && MediaQuery.accessibleNavigationOf(context) ? ReaderQuickPanel.of(context) : null;
    return SmoothSize(
      duration: AppMotion.of(context, AppMotion.quick),
      curve: AppMotion.std,
      alignment: Alignment.centerRight,
      child: shows || openQuick != null
          ? Padding(
              padding: EdgeInsets.only(left: gap),
              child: GlassIconButton(
                key: ValueKey(shows ? 'chat-panel-key' : 'chat-quick-panel-key'),
                icon: detailPanelIcon,
                tooltip: shows ? l10n.shellChatDetails : l10n.shellQuickPanel,
                onPressed: openQuick ?? () => ref.read(layoutPrefsProvider.notifier).setPanelOpen(true),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// The panel's own key, at the end of its bar: folds it away.
class DetailPanelCollapseKey extends ConsumerWidget {
  const DetailPanelCollapseKey({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => GlassIconButton(
    key: const ValueKey('panel-collapse'),
    icon: detailPanelIcon,
    tooltip: context.l10n.shellCollapseDetails,
    onPressed: () => ref.read(layoutPrefsProvider.notifier).setPanelOpen(false),
  );
}
