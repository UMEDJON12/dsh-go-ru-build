// Feeds the out-of-app overlay (`dsh/pet_overlay`) every new [PetState].

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../companion/companion_float.dart';
import '../state/agent_backend_state.dart';
import '../state/android_features.dart';
import '../state/live_activity_state.dart';
import '../state/notify_state.dart';
import '../ui/common/app_dialog.dart';
import 'overlay_channel.dart';
import 'pet_overlay_actions.dart';
import 'pet_signals.dart';
import 'pet_state.dart';
import 'pet_voice_dialog.dart';

/// Where states go: the overlay's channel (`dsh/pet_overlay`).
final petOverlayPushProvider = Provider<Future<void> Function(PetState state)>((ref) {
  final channel = ref.watch(petOverlayChannelProvider);
  return (state) => channel.push(state, hideDetails: ref.read(notifyPrefsProvider).redact);
});

/// The DSH pet reducer only knows about native sessions. On Android,
/// keep the selected pet awake for external agents too, even when live
/// notifications are off. Never route a backend ID through a DSH action.
PetState outsidePetState(PetState pet, LiveActivity? activity) {
  if (pet.packId == noPetId || pet.active || pet.bubble != null ||
      activity == null || activity.backendId == null ||
      (activity.kind != LiveKind.running && activity.kind != LiveKind.waiting)) {
    return pet;
  }
  return PetState(
    state: activity.kind == LiveKind.waiting ? PetStateName.notification : PetStateName.working,
    tier: 1,
    active: true,
    foreground: pet.foreground,
    packId: pet.packId,
    size: pet.size,
    bodyHeight: pet.bodyHeight,
    quiet: pet.quiet,
    reduceMotion: pet.reduceMotion,
    hosts: pet.hosts,
    fade: pet.fade,
    alertSound: pet.alertSound,
    alertHaptics: pet.alertHaptics,
  );
}

final outsidePetProvider = Provider<PetState>((ref) {
  final pet = ref.watch(petStateProvider);
  if (pet.packId == noPetId || pet.active || ref.watch(operatingSystemProvider) != 'android') return pet;
  return outsidePetState(pet, ref.watch(liveActivityProvider));
});

/// Watch it to keep the overlay fed: pushes the state on start and on every
/// change (equal states are not pushed twice). Failures are dropped: no
/// native side in tests, or the overlay is off.
final petOverlayBridgeProvider = Provider<void>((ref) {
  ref.watch(companionFloatProvider.notifier);
  ref.watch(petOverlayActionBridgeProvider);
  // The status bar's live activity tells the same state in words.
  ref.watch(liveActivityBridgeProvider);
  // 停止 on the Android or iOS live activity is the pet's own stop, with its checks.
  final os = ref.read(operatingSystemProvider);
  if (os == 'ios' || os == 'android') {
    ref.read(notifyChannelProvider).onLiveStop((host, session) async {
      final ext = ref.read(agentChatProvider);
      final activity = ref.read(liveActivityProvider);
      if (activity?.backendId != null && activity!.backendId == ext.backendId &&
          (host == null || host == activity.target?.host.encode()) &&
          ext.running && session != null && ext.sessionId == session) {
        await ref.read(agentChatProvider.notifier).stop();
        return true;
      }
      final fallback = ref.read(petStateProvider).target;
      final resolvedHost = host ?? fallback?.host.encode();
      final resolvedSession = session ?? fallback?.sessionId;
      if (resolvedHost == null || resolvedSession == null || resolvedSession.isEmpty) return false;
      return await ref
              .read(petOverlayActionsProvider)
              .handle(MethodCall('stop', {'host': resolvedHost, 'sessionId': resolvedSession})) ==
          true;
    });
  }
  Future<void> push(PetState state) async {
    try {
      await ref.read(petOverlayPushProvider)(state);
    } catch (_) {}
  }

  ref.listen<PetState>(outsidePetProvider, (previous, next) {
    if (previous != next) unawaited(push(next));
  }, fireImmediately: true);
  ref.listen(notifyPrefsProvider.select((p) => p.redact), (_, hide) {
    // Android may hold a reply for a few more seconds after the in-app bubble closes.
    final state = ref.read(petStateProvider);
    if (hide || state.bubble != null) unawaited(push(state));
  });
});

/// Keeps [petOverlayBridgeProvider] alive where it is mounted (the home
/// shell, so the overlay is fed in both 原生 and 网页 modes). Draws nothing.
class PetOverlayBridge extends ConsumerStatefulWidget {
  const PetOverlayBridge({super.key});
  @override
  ConsumerState<PetOverlayBridge> createState() => _PetOverlayBridgeState();
}

class _PetOverlayBridgeState extends ConsumerState<PetOverlayBridge> {
  late final PetOverlayChannel _channel;
  bool _voiceOpen = false;

  @override
  void initState() {
    super.initState();
    _channel = ref.read(petOverlayChannelProvider);
    _channel.voiceFallback = (text) async {
      if (!mounted || _voiceOpen) return text;
      _voiceOpen = true;
      try {
        return await showAppDialog<String>(
              context: context,
              barrierDismissible: false,
              builder: (_) => PetVoiceDialog(text: text),
            ) ??
            text;
      } finally {
        _voiceOpen = false;
      }
    };
  }

  @override
  void dispose() {
    _channel.voiceFallback = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<void>(petOverlayBridgeProvider, (_, _) {});
    return const SizedBox.shrink();
  }
}
