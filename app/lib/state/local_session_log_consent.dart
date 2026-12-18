import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only this new, local consent flag can enable the uploader on the bundled
/// Android engine. Old DSH schema defaults and profile files are not consent.
const localSessionLogConsentKey = 'ru_local_session_log_consent';

final localSessionLogConsentProvider =
    AsyncNotifierProvider<LocalSessionLogConsent, bool>(LocalSessionLogConsent.new);

class LocalSessionLogConsent extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.get(localSessionLogConsentKey) == true;
  }

  Future<void> setAllowed(bool allowed) async {
    if (state.isLoading) return;
    final previous = state.value ?? false;
    state = const AsyncLoading();
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setBool(localSessionLogConsentKey, allowed);
      if (ref.mounted) state = AsyncData(saved ? allowed : previous);
    } catch (_) {
      if (ref.mounted) state = AsyncData(previous);
    }
  }
}
