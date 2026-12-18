import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_list.dart';
import 'package:dsh_app/ui/chat/render/reading_markdown.dart';
import 'package:dsh_app/ui/chat/widgets/assistant_message.dart';
import 'package:dsh_app/ui/chat/widgets/thinking_pill.dart';
import 'package:dsh_app/ui/chat/widgets/tool_row.dart';
import 'package:dsh_app/ui/chat/widgets/user_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

Widget _accessible(Widget child) => Builder(
  builder: (context) => MediaQuery(data: MediaQuery.of(context).copyWith(accessibleNavigation: true), child: child),
);

void main() {
  setUpAll(loadTestFonts);
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  testWidgets('separate reply paragraphs keep their semantics when a later paragraph streams', (tester) async {
    const first = 'First paragraph.\n\nSecond paragraph.\n\n';
    Widget app(String tail) =>
        testApp(Scaffold(body: _accessible(AssistantMessage(item: assistant(2, '$first$tail', streaming: true)))));

    await tester.pumpWidget(app('Third paragraph'));
    await pumpFrames(tester);
    expect(find.byType(ReadingMarkdown), findsAtLeastNWidgets(3));
    final firstParagraph = find.bySemanticsLabel('First paragraph.');
    final secondParagraph = find.bySemanticsLabel('Second paragraph.');
    final firstId = tester.getSemantics(firstParagraph).id;
    final secondId = tester.getSemantics(secondParagraph).id;
    expect(firstId, isNot(secondId));

    await tester.pumpWidget(app('Third paragraph grows into a longer answer.'));
    await pumpFrames(tester);
    expect(tester.getSemantics(firstParagraph).id, firstId);
    expect(tester.getSemantics(secondParagraph).id, secondId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Russian user prompt exposes each paragraph and its message menu without speaking credentials', (
    tester,
  ) async {
    AppLocale.use(AppLocale.ru);
    const secret = 'sk-0123456789abcdef0123456789abcdef';
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: _accessible(const UserBubble(text: 'Первый абзац вопроса.\n\nВторой абзац вопроса.\n\nКлюч: $secret')),
        ),
      ),
    );
    await pumpFrames(tester);
    final traversal = tester.semantics.simulatedAccessibilityTraversal();
    final first = traversal.singleWhere((node) => node.label == 'Первый абзац вопроса.');
    final second = traversal.singleWhere((node) => node.label == 'Второй абзац вопроса.');
    expect(first.id, isNot(second.id));
    expect(first.getSemanticsData().hasAction(ui.SemanticsAction.longPress), isTrue);
    expect(second.getSemanticsData().hasAction(ui.SemanticsAction.longPress), isTrue);
    expect(traversal.any((node) => node.label.contains(secret)), isFalse);
  });

  testWidgets('live thoughts are readable once without interruption and paragraphs remain after streaming ends', (
    tester,
  ) async {
    AppLocale.use(AppLocale.ru);
    const text = 'Первый блок размышлений.\n\nВторой блок размышлений.';
    Widget app(bool streaming) => testApp(
      Scaffold(
        body: _accessible(ThinkingPill(reasoning: text, active: streaming, streaming: streaming)),
      ),
    );
    await tester.pumpWidget(app(true));
    await pumpFrames(tester);
    Iterable<SemanticsData> nodes() =>
        tester.semantics.simulatedAccessibilityTraversal().map((node) => node.getSemanticsData());
    // RU.5 exposes the ticker once, with both paragraphs, but it must
    // never interrupt the current utterance to read each streaming chunk.
    final preview = nodes().singleWhere((node) => node.label.contains('Первый блок'));
    expect(preview.label, contains('Второй блок размышлений.'));
    expect(preview.flagsCollection.isLiveRegion, isFalse);
    expect(preview.hasAction(ui.SemanticsAction.tap), isFalse);
    final headerLabel = appL10n.chatThinkingActive;
    final header = nodes().singleWhere((node) => node.label == headerLabel);
    expect(header.hint, appL10n.shellExpand);
    expect(header.hasAction(ui.SemanticsAction.tap), isTrue);
    await tester.tap(find.text(headerLabel));
    await pumpFrames(tester, 12);
    expect(nodes().any((node) => node.label == 'Второй блок размышлений.'), isTrue);
    await tester.pumpWidget(app(false));
    await pumpFrames(tester, 12);
    expect(nodes().any((node) => node.label == 'Второй блок размышлений.'), isTrue);
    expect(nodes().singleWhere((node) => node.label == appL10n.chatThinking).hint, appL10n.commonCollapse);
  });

  testWidgets('Russian reply and code have different, actionable copy labels', (tester) async {
    AppLocale.use(AppLocale.ru);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: _accessible(
            Column(
              children: [
                AssistantMessage(item: assistant(2, '```text\nПример\n```'), showActions: true),
                ToolRow(item: tool('read1', 'read', {'path': '/tmp/readme'}), onRespond: (_, _) async {}),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    final nodes = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.getSemanticsData()).toList();
    for (final label in [appL10n.chatCopyCode, 'Копировать весь ответ']) {
      final named = nodes.where((node) => node.label == label || node.tooltip == label);
      expect(named, hasLength(1), reason: label);
      expect(named.single.hasAction(ui.SemanticsAction.tap), isTrue, reason: label);
    }
    final toolHeader = nodes.singleWhere((node) => node.label.contains('readme') && node.hint == appL10n.shellExpand);
    expect(toolHeader.hasAction(ui.SemanticsAction.tap), isTrue);
  });

  testWidgets('native reply exposes a Markdown link as a separate tap action', (tester) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: _accessible(
            AssistantMessage(
              item: assistant(2, 'Introduction.\n\nRead [Documentation](https://example.org/docs) for the details.'),
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    // RenderParagraph generates link semantics nodes independently of the
    // widget tree. Read the traversal seen by the accessibility service.
    final traversal = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.getSemanticsData());
    final link = traversal.singleWhere((data) => data.label == 'Documentation');
    expect(link.hasAction(ui.SemanticsAction.tap), isTrue);
    expect(traversal.any((data) => data.label == 'Introduction.'), isTrue);
  });

  testWidgets('structured Russian reply exposes ordered reading and separate controls', (tester) async {
    AppLocale.use(AppLocale.ru);
    const reply = '''
## План проверки

Первый абзац для чтения.

Второй абзац для чтения.

- Пункт про клавиатуру
- Пункт про навигацию

```text
Образец кода
```

| Раздел | Итог |
| --- | --- |
| Чат | Пройден |

Финальная метка: конец ответа.
''';
    await tester.pumpWidget(testApp(Scaffold(body: _accessible(AssistantMessage(item: assistant(2, reply))))));
    await pumpFrames(tester);
    final data = tester.semantics.simulatedAccessibilityTraversal().map((node) => node.getSemanticsData()).toList();
    int uniqueIndex(String text) {
      final matches = [
        for (var i = 0; i < data.length; i++)
          if (data[i].label.contains(text)) i,
      ];
      expect(matches, hasLength(1), reason: text);
      return matches.single;
    }

    final heading = uniqueIndex('План проверки');
    expect(data[heading].flagsCollection.isHeader, isTrue);
    final order = [
      heading,
      uniqueIndex('Первый абзац'),
      uniqueIndex('Второй абзац'),
      uniqueIndex('Пункт про клавиатуру'),
      uniqueIndex('Пункт про навигацию'),
      uniqueIndex('Образец кода'),
      uniqueIndex('Раздел'),
      uniqueIndex('Итог'),
      uniqueIndex('Чат'),
      uniqueIndex('Пройден'),
      uniqueIndex('Финальная метка'),
    ];
    for (var i = 1; i < order.length; i++) {
      expect(order[i], greaterThan(order[i - 1]));
    }
    final code = data[order[5]];
    expect(code.hasAction(ui.SemanticsAction.tap), isFalse);
    expect(
      data.any((node) => node.label.toLowerCase().contains('копир') && node.hasAction(ui.SemanticsAction.tap)),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a streaming reply does not drag accessibility navigation to its end', (tester) async {
    AppLocale.use(AppLocale.en);
    usePhoneView(tester);
    ChatState content(int paragraphs) => ChatState(
      loading: false,
      running: true,
      items: [
        user(1, 'First prompt'),
        assistant(
          2,
          List.generate(paragraphs, (i) => 'Paragraph ${i + 1} to read in the reply.').join('\n\n'),
          streaming: true,
        ),
      ],
    );
    final harness = ChatHarness(session: 's1', states: {'s1': content(45)});
    await tester.pumpWidget(
      testApp(
        Scaffold(body: _accessible(const ChatList(sessionId: 's1', topInset: 0, bottomInset: 0))),
        overrides: harness.overrides,
      ),
    );
    await pumpFrames(tester, 12);

    final position = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.position;
    final before = position.pixels;
    expect(position.extentAfter, lessThan(1));

    harness.controllers['s1']!.emit(content(65));
    await pumpFrames(tester, 20);
    expect(position.pixels, closeTo(before, 1));
    expect(position.extentAfter, greaterThan(1));

    final jump = find.bySemanticsLabel(appL10n.chatBackToBottom);
    expect(jump, findsOneWidget);
    final node = tester.getSemantics(jump);
    expect(node.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    node.owner!.performAction(node.id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 20);
    expect(position.extentAfter, lessThan(1));
    expect(
      tester.semantics.simulatedAccessibilityTraversal().where(
        (node) => node.getSemanticsData().label == appL10n.chatBackToBottom,
      ),
      isEmpty,
    );
  });

  testWidgets('read-only task list exposes checked and unchecked states', (tester) async {
    await tester.pumpWidget(
      testApp(
        Scaffold(body: _accessible(AssistantMessage(item: assistant(2, '- [ ] Pending item\n- [x] Finished item')))),
      ),
    );
    await pumpFrames(tester);
    final pending = tester.getSemantics(find.bySemanticsLabel('Pending item')).getSemanticsData();
    final done = tester.getSemantics(find.bySemanticsLabel('Finished item')).getSemanticsData();
    expect(pending.flagsCollection.isChecked, ui.CheckedState.isFalse);
    expect(done.flagsCollection.isChecked, ui.CheckedState.isTrue);
    expect(done.hasAction(ui.SemanticsAction.tap), isFalse);
  });
}
