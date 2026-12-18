// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/thought_translation.dart';
import 'settings_widgets.dart';

/// One setting and one independent model action, never one merged tap target.
class ThoughtTranslationSettings extends ConsumerStatefulWidget {
  const ThoughtTranslationSettings({super.key});

  @override
  ConsumerState<ThoughtTranslationSettings> createState() => _ThoughtTranslationSettingsState();
}

class _ThoughtTranslationSettingsState extends ConsumerState<ThoughtTranslationSettings> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final service = ref.read(thoughtTranslationProvider);
      if (service.status != ModelStatus.ready && !service.busy) unawaited(service.refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final service = ref.watch(thoughtTranslationProvider);
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final status = switch (service.status) {
          ModelStatus.unchecked || ModelStatus.checking => l.thoughtChecking,
          ModelStatus.absent => l.thoughtAbsent,
          ModelStatus.downloading => l.thoughtDownloading,
          ModelStatus.removing => l.thoughtRemoving,
          ModelStatus.ready => l.thoughtReady,
          ModelStatus.failed => l.thoughtFailed,
        };
        final (label, action) = switch (service.status) {
          ModelStatus.ready || ModelStatus.removing => (l.thoughtRemove, service.remove),
          ModelStatus.failed || ModelStatus.checking || ModelStatus.unchecked => (l.thoughtRefresh, service.refresh),
          ModelStatus.downloading || ModelStatus.absent => (l.thoughtDownload, service.download),
        };
        final chinese = service.chineseStatus;
        final canInstall = service.status == ModelStatus.ready;
        final chineseStatus = switch (chinese) {
          ModelStatus.unchecked || ModelStatus.checking => l.thoughtChecking,
          ModelStatus.absent => canInstall ? l.thoughtZhAbsent : l.thoughtZhNeedsRu,
          ModelStatus.downloading => l.thoughtDownloading,
          ModelStatus.removing => l.thoughtRemoving,
          ModelStatus.ready => canInstall ? l.thoughtReady : l.thoughtZhNeedsRu,
          ModelStatus.failed => l.thoughtFailed,
        };
        final (zhLabel, zhAction) = switch (chinese) {
          ModelStatus.ready || ModelStatus.removing => (l.thoughtZhRemove, service.removeChinese),
          ModelStatus.failed ||
          ModelStatus.checking ||
          ModelStatus.unchecked => (l.thoughtZhRefresh, service.refreshChinese),
          ModelStatus.downloading || ModelStatus.absent => (l.thoughtZhDownload, service.downloadChinese),
        };
        return SettingsSection(
          children: [
            SettingsSwitchTile(
              key: const ValueKey('offline-thought-switch'),
              spot: Spots.offlineThought,
              subtitle: l.thoughtHint,
              value: service.enabled,
              onChanged: (value) => unawaited(service.setEnabled(value)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Semantics(
                container: true,
                liveRegion: true,
                child: Text(service.saved ? status : '$status. ${l.thoughtUnsaved}'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Semantics(container: true, child: Text(l.thoughtDisclosure)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: OutlinedButton(
                key: const ValueKey('offline-thought-model'),
                onPressed: service.busy || service.chineseBusy ? null : () => unawaited(action()),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                child: Text(label),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Semantics(container: true, liveRegion: true, child: Text('${l.thoughtZhStatus}: $chineseStatus')),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: OutlinedButton(
                key: const ValueKey('offline-thought-model-zh'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: service.busy || service.chineseBusy || (!canInstall && chinese == ModelStatus.absent)
                    ? null
                    : () => unawaited(zhAction()),
                child: Text(zhLabel),
              ),
            ),
          ],
        );
      },
    );
  }
}
