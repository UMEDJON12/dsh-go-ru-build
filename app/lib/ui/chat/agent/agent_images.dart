import 'dart:async';
import 'dart:typed_data';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/attachments.dart' show chatImageThumbnail;
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../dsh_ui/dsh_ui_blocks.dart' show ViewerPicture;
import '../media/media_viewer.dart' show openPictureViewer;
import '../widgets/attachments.dart' show attachmentPictureLabel;

/// The Host registers image references on the live instance, not on the
/// conversation. A restarted process can reuse both conversation and image IDs.
final agentImageProvider = FutureProvider.autoDispose.family<Uint8List?, (String, String)>((ref, key) async {
  // This watch belongs to the transcript that mounted the thumbnail. A
  // recycled row must not fetch the same id from a different conversation.
  if (key.$1.isEmpty) return null;
  final (session, _, connected) = ref.watch(
    agentChatProvider.select((v) => (v.session?.key, v.session?.instanceId, v.connected)),
  );
  if (session != key.$1 || !connected) return null;
  ref.watch(agentBackendsConnectionProvider.select((connection) => connection?.client));
  final bytes = await ref.read(agentChatProvider.notifier).image(key.$2);
  if (bytes == null || bytes.isEmpty || !ref.mounted) return null;
  ref.keepAlive();
  return Uint8List.fromList(bytes);
});

/// A row of an agent message's pictures; a tap opens the app's viewer.
class AgentImageStrip extends ConsumerWidget {
  const AgentImageStrip({super.key, required this.images});

  final List<AgentImage> images;

  static const _height = 132.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (session, asleep, opening, connected) = ref.watch(
      agentChatProvider.select((v) => (v.session?.key, v.asleep && v.error == null, v.opening, v.connected)),
    );
    if (!connected) return Text(context.l10n.chatReconnecting);
    if (session == null) {
      if (opening) return Text(context.l10n.agentOpeningSession);
      // A disk preview has descriptors only. Leave starting the agent to an
      // explicit action, just like the wake button above the composer.
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: asleep && ref.watch(agentBackendsConnectionProvider) != null
            ? TextButton.icon(
                icon: const Icon(AppIcons.image),
                label: Text(context.l10n.agentWakeForImages),
                onPressed: () => unawaited(ref.read(agentChatProvider.notifier).wake()),
              )
            : Text(context.l10n.agentAsleep),
      );
    }
    return SizedBox(
      height: _height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        addSemanticIndexes: false,
        itemBuilder: (context, index) => _Thumb(
          key: ValueKey(images[index].id),
          session: session,
          image: images[index],
          index: index,
          count: images.length,
          onTap: () => _open(context, ref, session, index),
        ),
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref, String session, int index) {
    final pictures = <ViewerPicture>[];
    int? selected;
    for (final (i, image) in images.indexed) {
      // Do not start downloads for pictures outside the strip's built range.
      final provider = agentImageProvider((session, image.id));
      if (!ref.exists(provider)) continue;
      final entry = ref.read(provider);
      final bytes = entry.value;
      if (entry.isLoading || bytes == null) continue;
      if (i == index) selected = pictures.length;
      pictures.add(
        ViewerPicture(image: MemoryImage(bytes), name: image.name ?? '${image.id}.png', bytes: () async => bytes),
      );
    }
    if (selected == null) return;
    unawaited(openPictureViewer(context, pictures: pictures, index: selected));
  }
}

class _Thumb extends ConsumerWidget {
  const _Thumb({
    super.key,
    required this.session,
    required this.image,
    required this.index,
    required this.count,
    required this.onTap,
  });

  final String session;
  final AgentImage image;
  final int index;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final provider = agentImageProvider((session, image.id));
    final bytes = ref.watch(provider);
    final data = bytes.value;
    final ratio = (image.width ?? 4) / ((image.height ?? 3).clamp(1, double.infinity));
    final width = (AgentImageStrip._height * ratio).clamp(72.0, 240.0);
    final l10n = context.l10n;
    final label = attachmentPictureLabel(context, name: image.name, index: index, count: count);
    final ready = data != null && !bytes.isLoading;
    final action = ready
        ? onTap
        : bytes.isLoading
        ? null
        : () => ref.invalidate(provider);
    Widget broken() => Center(child: Icon(AppIcons.imageBroken, color: DshColors.of(context).textTertiary));
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      value: ready
          ? null
          : bytes.isLoading
          ? l10n.mediaImageLoading
          : l10n.chatImageNotFound,
      hint: ready
          ? l10n.chatImageTapToView
          : action == null
          ? null
          : l10n.chatImageTapToRetry,
      button: action != null,
      onTap: action,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: action,
        child: ClipRSuperellipse(
          borderRadius: AppShape.radiusMd,
          child: Container(
            width: width,
            color: scheme.onSurface.withValues(alpha: 0.05),
            child: bytes.isLoading
                ? const SizedBox.shrink()
                : data == null
                ? broken()
                : Image(
                    image: chatImageThumbnail(
                      MemoryImage(data),
                      width: width,
                      dpr: MediaQuery.devicePixelRatioOf(context),
                    ),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => broken(),
                  ),
          ),
        ),
      ),
    );
  }
}
