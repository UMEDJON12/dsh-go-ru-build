// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_app/ui/chat/widgets/thinking_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('RU 1.9 full summary in one collapsed row and a real disclosure action', (tester) async {
    usePhoneView(tester);
    const preview = 'Проверяю два файла';
    const hidden = 'Вторая часть видна после раскрытия.';
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: ChatReadingScope(
            active: true,
            child: AssistantMessage(item: assistant(8, 'Всё готово.', reasoning: '**$preview**\n\n$hidden')),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    final node = tester.semantics.simulatedAccessibilityTraversal().singleWhere((n) => n.label.contains(preview));
    expect(node.label, 'Размышления · $preview $hidden');
    expect(node.hint, appL10n.shellExpand);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(node.rect.height, greaterThan(14));
    expect(tester.semantics.simulatedAccessibilityTraversal().any((n) => n.label.contains(hidden)), isTrue);
    final id = node.id;
    final owner = node.owner!;
    owner.performAction(id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 20);
    final expanded = tester.semantics.simulatedAccessibilityTraversal().singleWhere((n) => n.label == 'Размышления');
    expect(expanded.id, id);
    expect(expanded.hint, appL10n.commonCollapse);
    expect(tester.semantics.simulatedAccessibilityTraversal().where((n) => n.label.contains(hidden)), hasLength(1));
    owner.performAction(expanded.id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 20);
    expect(tester.semantics.simulatedAccessibilityTraversal().singleWhere((n) => n.label.contains(preview)).id, id);
  });

  testWidgets('RU.4 thinking ticker stays quiet, then updates one header without disclosing credentials', (
    tester,
  ) async {
    Widget app(bool active, String text) => testApp(
      Scaffold(
        body: ChatReadingScope(
          active: true,
          child: ThinkingPill(reasoning: text, active: active, streaming: active),
        ),
      ),
    );
    const identifier = '00000000-0000-4000-8000-000000000001';
    const thought = 'Сверяю данные $identifier http://localhost:13080/?token=synthetic-private';
    await tester.pumpWidget(app(true, 'Сверяю'));
    await tester.pump();
    final header = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
      (n) => n.label == appL10n.chatThinkingActive,
    );
    final id = header.id;
    await tester.pumpWidget(app(true, thought));
    await tester.pump();
    expect(tester.semantics.simulatedAccessibilityTraversal().any((n) => n.label.contains('Сверяю')), isTrue);
    await tester.pumpWidget(app(false, thought));
    await pumpFrames(tester, 20);
    final finished = tester.semantics.simulatedAccessibilityTraversal().singleWhere(
      (n) => n.label.contains('Сверяю данные'),
    );
    expect(finished.id, id);
    expect(finished.label, isNot(contains(identifier)));
    expect(finished.label, isNot(contains('synthetic-private')));
    expect(finished.flagsCollection.isLiveRegion, isFalse);
  });
}
