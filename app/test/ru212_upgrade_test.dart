import 'package:dsh_app/state/unified_chat_metadata.dart';
import 'package:dsh_app/ui/common/reader_icon_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  test('2.1.0 v1 metadata retains title and explicit unpin across reload', () async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final prefs = SharedPreferencesAsync();
    const fixture = '[{"hostKind":"ssh","hostId":"test","sessionId":"1","engine":"codex",'
        '"customTitle":"Архив","isPinned":false,"legacyPin":true}]';
    await prefs.setString('unified_chat_metadata.v1', fixture);
    for (var i = 0; i < 2; i++) {
      final container = ProviderContainer();
      final rows = await container.read(unifiedChatMetadataProvider.future);
      expect(rows.keys.single.agentEngine, 'codex');
      expect(rows.values.single.titleFor('Новое'), 'Архив');
      expect(rows.values.single.isPinnedOverride, isFalse);
      container.dispose();
    }
    expect(await prefs.getString('unified_chat_metadata.v1'), fixture);
  });

  testWidgets('one named switch action, disabled state has no tap', (tester) async {
    for (final active in [true, false]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: readerIconButton(
        icon: const Icon(Icons.swap_horiz),
        tooltip: 'Сменить агента',
        onPressed: active ? () {} : null,
      ))));
      final button = find.bySemanticsLabel('Сменить агента');
      expect(button, findsOneWidget);
      expect(tester.getSemantics(button), matchesSemantics(
        label: 'Сменить агента', isButton: true, hasEnabledState: true,
        isEnabled: active, hasTapAction: active, textDirection: TextDirection.ltr,
      ));
    }
  });
}
