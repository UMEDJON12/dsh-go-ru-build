import 'package:dsh_app/ui/providers/agy_orchestrator.dart';
import 'package:dsh_app/ui/providers/antigravity_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('model changes preserve the other role and clamp unsupported depth', (tester) async {
    const channel = MethodChannel('dsh/antigravity');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Map? posted;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      if (args['action'] == 'orchestratorPost') posted = args;
      return {
        'planner': args['planner'] ?? 'gemini-4-neon-xhigh',
        'executor': args['executor'] ?? 'gemini-helium-high',
        'rows': [
          for (final level in ['medium', 'xhigh'])
            {'slug': 'gemini-4-neon-$level', 'name': 'Gemini Neon', 'planner': true, 'executor': true},
          {'slug': 'gemini-4-carbon-medium', 'name': 'Gemini Carbon', 'planner': true, 'executor': false},
          {'slug': 'gemini-helium-high', 'name': 'Gemini Helium', 'planner': false, 'executor': true},
        ],
      };
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [antigravityVisibleProvider.overrideWithValue(true)],
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AgyOrchestrator()))),
    ));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Главный.*Gemini Neon.*Сверхвысокий')), findsOneWidget);
    expect(find.textContaining('agy CLI'), findsOneWidget);
    expect(find.textContaining('agy acp v1.6.1'), findsOneWidget);
    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Gemini Neon');
    await tap('Gemini Carbon');
    expect(find.text('Средний'), findsOneWidget);
    expect(find.text('Сверхвысокий'), findsNothing);
    await tap('Сохранить');
    expect(posted?['planner'], 'gemini-4-carbon-medium');
    expect(posted?['executor'], 'gemini-helium-high');
    expect(find.textContaining('Оркестратор сохранён'), findsOneWidget);
  }, semanticsEnabled: true);
}
