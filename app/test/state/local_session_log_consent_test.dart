import 'package:dsh_app/state/local_session_log_consent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default off ignores old flags; only a new opt-in persists across restarts', () async {
    SharedPreferences.setMockInitialValues({'session-log-deepseek.enabled': true});
    final initial = ProviderContainer();
    addTearDown(initial.dispose);
    expect(await initial.read(localSessionLogConsentProvider.future), isFalse);
    await initial.read(localSessionLogConsentProvider.notifier).setAllowed(true);
    final next = ProviderContainer();
    addTearDown(next.dispose);
    expect(await next.read(localSessionLogConsentProvider.future), isTrue);
    await next.read(localSessionLogConsentProvider.notifier).setAllowed(false);
    expect(await next.read(localSessionLogConsentProvider.future), isFalse);
    expect((await SharedPreferences.getInstance()).getBool('session-log-deepseek.enabled'), isTrue);
  });
}
