import 'dart:async';
import 'dart:typed_data';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../dsh_ui/dsh_ui_blocks.dart' show ViewerPicture;
import '../media/media_viewer.dart' show openPictureViewer;
import '../widgets/attachments.dart' show attachmentPictureLabel;

/// An agent image's bytes, fetched from the Host's bridge once per session.
final agentImageProvider = FutureProvider.autoDispose.family<Uint8List?, (String, String)>((ref, key) async {
  // This watch belongs to the transcript that mounted the thumbnail. A
  // recycled row must not fetch the same id from a different conversation.
  if (key.$1.isEmpty || ref.read(agentChatProvider).session?.key != key.$1) return null;
  final bytes = await ref.read(agentChatProvider.notifier).image(key.$2);
  if (bytes == null || bytes.isEmpty) return null;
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
    final session = ref.watch(agentChatProvider.select((v) => v.session?.key)) ?? '';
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
    for (final (position, image) in images.indexed) {
      final bytes = ref.read(agentImageProvider((session, image.id))).value;
      if (bytes == null) continue;
      if (position == index) selected = pictures.length;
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
    final request = agentImageProvider((session, image.id));
    final bytes = ref.watch(request);
    final ratio = (image.width ?? 4) / ((image.height ?? 3).clamp(1, double.infinity));
    final width = (AgentImageStrip._height * ratio).clamp(72.0, 240.0);
    final l10n = context.l10n;
    final label = attachmentPictureLabel(context, name: image.name, index: index, count: count);
    final ready = bytes.value != null && !bytes.isLoading;
    final action = ready
        ? onTap
        : bytes.isLoading
        ? null
        : () => ref.invalidate(request);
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
            child: switch (bytes) {
              AsyncData(value: final data?) => Image.memory(data, fit: BoxFit.cover, gaplessPlayback: true),
              AsyncLoading() => const SizedBox.shrink(),
              _ => Center(child: Icon(AppIcons.imageBroken, color: DshColors.of(context).textTertiary)),
            },
          ),
        ),
      ),
    );
  }
}
