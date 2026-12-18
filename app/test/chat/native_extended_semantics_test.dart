import 'dart:async';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/widgets/approval_card.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

Widget _screen(Widget child) => testApp(
  Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: true), child: child),
    ),
  ),
);

SemanticsNode _node(WidgetTester tester, String label) =>
    tester.semantics.simulatedAccessibilityTraversal().singleWhere((node) => node.label == label);

void _activate(SemanticsNode node) => node.owner!.performAction(node.id, ui.SemanticsAction.tap);

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('a Russian composer keeps one named send/stop action and retains the draft field', (tester) async {
    AppLocale.use(AppLocale.ru);
    final controller = TextEditingController(text: 'Сообщение');
    addTearDown(controller.dispose);
    var sends = 0;
    var stops = 0;
    Widget app(bool running) => _screen(
      Composer(controller: controller, connected: true, running: running, onSend: () => sends++, onStop: () => stops++),
    );
    await tester.pumpWidget(app(false));
    await pumpFrames(tester);
    final send = _node(tester, appL10n.commonSend);
    _activate(send);
    expect(sends, 1);
    final field = tester.element(find.byType(TextField));
    controller.clear();
    await tester.pumpWidget(app(true));
    await pumpFrames(tester);
    final stop = _node(tester, appL10n.chatStopGenerating);
    expect(stop.id, send.id);
    expect(tester.element(find.byType(TextField)), same(field));
    _activate(stop);
    expect(stops, 1);
    expect(controller.text, isEmpty);
  });

  testWidgets('approval labels survive busy state and Reject is the only decision sent', (tester) async {
    AppLocale.use(AppLocale.ru);
    final response = Completer<void>();
    final calls = <ApprovalDecision>[];
    final request = ApprovalRequest(
      eventId: 'preview',
      sessionId: 'local-test',
      toolName: 'preview',
      reason: 'Тестовый запрос к интерфейсу',
    );
    await tester.pumpWidget(
      _screen(
        ApprovalCard(
          request: request,
          onRespond: (_, decision) {
            calls.add(decision);
            return response.future;
          },
        ),
      ),
    );
    await pumpFrames(tester);
    final deny = _node(tester, appL10n.chatDecline);
    final allow = _node(tester, appL10n.chatAllowOnce);
    expect(deny.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(allow.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    _activate(deny);
    await pumpFrames(tester);
    expect(calls, [ApprovalDecision.reject]);
    expect(_node(tester, appL10n.chatDecline).getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);
    expect(_node(tester, appL10n.chatAllowOnce).getSemanticsData().hasAction(ui.SemanticsAction.tap), isFalse);
    response.complete();
    await pumpFrames(tester);
    expect(_node(tester, appL10n.chatDecline).getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
  });

  testWidgets('a reply exposes a quote, nested lists and table cells in order', (tester) async {
    AppLocale.use(AppLocale.ru);
    const answer = """
## Этапы

> Короткая цитата

1. Внешний этап
   1. Первый подэтап
   2. Второй подэтап
2. Следующий этап

После списка.

| Раздел | Итог |
| --- | --- |
| Чат | Готов всюду |

После таблицы.
""";
    await tester.pumpWidget(_screen(SingleChildScrollView(child: AssistantMessage(item: assistant(2, answer)))));
    await pumpFrames(tester);
    final labels = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.label).toList();
    int index(String text) {
      final matches = [
        for (var i = 0; i < labels.length; i++)
          if (labels[i].contains(text)) i,
      ];
      expect(matches, hasLength(1), reason: '$text in $labels');
      return matches.single;
    }

    final indices = [
      'Этапы',
      'Короткая цитата',
      'Внешний этап',
      'Первый подэтап',
      'Второй подэтап',
      'Следующий этап',
      'После списка.',
      'Раздел',
      'Готов всюду',
      'После таблицы.',
    ].map(index).toList();
    expect(indices, orderedEquals([...indices]..sort()));
  });
}
