import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../links/share_intake.dart' show SharedFile;
import '../../state/gemini_web_share_state.dart';
import '../theme/theme.dart';
import 'web_view_page.dart';

const MethodChannel _webFilesChannel = MethodChannel('dsh/web-files');

/// Resolves shared files into persistent FileProvider URIs, queues them for
/// the next Gemini Web file chooser prompt, and opens [GeminiWebPage].
Future<void> openGeminiWebWithSharedFiles(
  BuildContext context,
  WidgetRef ref,
  List<SharedFile> files,
) async {
  final queued = <PendingGeminiWebFile>[];
  for (final file in files) {
    String? uri;
    try {
      uri = await _webFilesChannel.invokeMethod<String>('getUriForPath', {'path': file.path});
    } on Object {
      uri = null;
    }
    final resolved = (uri != null && uri.isNotEmpty) ? uri : Uri.file(file.path).toString();
    queued.add(PendingGeminiWebFile(name: file.name, path: file.path, uri: resolved));
  }
  if (queued.isNotEmpty) {
    ref.read(pendingGeminiWebFilesProvider.notifier).setFiles(queued);
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/gemini-web'),
      builder: (_) => const GeminiWebPage(),
    ),
  );
}

/// Built-in Gemini Web (`https://gemini.google.com`) using [WebViewPage]
/// with Google-friendly cookies/User-Agent and the accessible file picker.
class GeminiWebPage extends ConsumerWidget {
  const GeminiWebPage({super.key});

  static final Uri geminiUri = Uri.parse('https://gemini.google.com');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingGeminiWebFilesProvider);
    final l10n = context.l10n;
    final banner = pending.isEmpty
        ? null
        : _PendingFilesBanner(
            summary: pending.map((f) => f.name).join(', '),
            onClear: () => ref.read(pendingGeminiWebFilesProvider.notifier).clear(),
          );
    return WebViewPage(
      url: geminiUri,
      title: l10n.geminiWebTitle,
      allowOpenExternal: true,
      dshWeb: false,
      phoneLayout: false,
      geminiWeb: true,
      customFilePicker: true,
      consumePendingFiles: () => ref.read(pendingGeminiWebFilesProvider.notifier).takeAll().map((f) => f.uri).toList(),
      topBanner: banner,
    );
  }
}

class _PendingFilesBanner extends StatelessWidget {
  const _PendingFilesBanner({
    required this.summary,
    required this.onClear,
  });

  final String summary;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final text = l10n.geminiPendingFileBanner(summary);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      borderRadius: AppShape.radiusMd,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                label: text,
                excludeSemantics: true,
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('gemini-pending-clear'),
              onPressed: onClear,
              child: Text(l10n.geminiPendingFileClear),
            ),
          ],
        ),
      ),
    );
  }
}
