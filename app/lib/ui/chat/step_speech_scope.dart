// SPDX-License-Identifier: AGPL-3.0-only
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/settings_state.dart';
import '../../state/android_features.dart';
import '../../state/thought_translation.dart';
import 'offline_thought.dart';

/// One persisted preference for the chat, modal sheets and nested routes.
/// Headers can also be used outside a ProviderScope (e.g. previews).
class StepSpeechPreferences extends ConsumerWidget {
  const StepSpeechPreferences({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ThoughtScope(
    service: ref.watch(operatingSystemProvider) == 'android' ? ref.watch(thoughtTranslationProvider) : null,
    child: StepSpeechScope(
      detailed: ref.watch(settingsProvider.select((value) => value.detailedStepSpeech)),
      child: child,
    ),
  );
}

class StepSpeechScope extends InheritedWidget {
  const StepSpeechScope({super.key, required this.detailed, required super.child});
  final bool detailed;

  static bool detailedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StepSpeechScope>()?.detailed ?? false;

  @override
  bool updateShouldNotify(StepSpeechScope oldWidget) => detailed != oldWidget.detailed;
}
