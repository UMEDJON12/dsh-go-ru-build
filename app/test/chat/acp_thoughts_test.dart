// SPDX-License-Identifier: AGPL-3.0-only
import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/thought_translation.dart';
import 'package:dsh_app/ui/chat/agent_chat_list.dart';
import 'package:dsh_app/ui/chat/offline_thought.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show activate, globalBounds, nodes;
import 'support/harness.dart';

void main() {
  testWidgets('ACP transcript: stable Russian thought and answer semantics across chunks and completion', (
    tester,
  ) async {
    AppLocale.use(AppLocale.ru);
    addTearDown(() => AppLocale.use(AppLocale.zhCN));
    SharedPreferences.setMockInitialValues({'fold_completed_turns': true});
    usePhoneView(tester);

    final platform = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final sent = <String>[];
    platform.setMockMethodCallHandler(ThoughtTranslator.bridge, (call) async {
      return switch (call.method) {
        'status' => true,
        'statusZh' => false,
        'translate' => () {
          sent.add(call.arguments as String);
          return 'Локальный перевод.';
        }(),
        _ => null,
      };
    });
    addTearDown(() => platform.setMockMethodCallHandler(ThoughtTranslator.bridge, null));
    final translator = ThoughtTranslator();
    addTearDown(translator.dispose);
    await translator.setEnabled(true);

    const first = 'Check the punctuation.';
    const second = 'Read the heading.';
    const start = 'Первый абзац ответа.';
    const target = 'Второй абзац ответа.';
    final late = List.generate(36, (i) => 'Поздний абзац №${i + 1}.').join('\n\n');
    final transcript = AgentTranscript();
    final view = ValueNotifier<int>(0);
    addTearDown(view.dispose);
    void events(List<Map<String, Object?>> payload) {
      transcript.apply(payload);
      view.value++;
    }

    Map<String, Object?> delta(String kind, String text) => {
      'type': 'assistant.delta',
      'attemptId': 'fixture',
      'delta': {'kind': kind, 'text': text},
    };

    await tester.pumpWidget(
      testApp(
        ThoughtScope(
          service: translator,
          child: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(accessibleNavigation: true),
                child: ValueListenableBuilder(
                  valueListenable: view,
                  builder: (context, _, _) => AgentChatList(
                    items: transcript.items,
                    turns: transcript.turns,
                    running: transcript.turns.any((turn) => turn.running),
                    topPadding: 54,
                    bottomPadding: 80,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    events([
      {'type': 'turn.start', 'turn': 1, 'time': 1},
      {'type': 'user.message', 'id': 'prompt', 'seq': 1, 'text': 'Условный запрос', 'time': 1},
      {'type': 'tool.call', 'callId': 'tool', 'seq': 2, 'turn': 1, 'name': 'Fixture', 'argsJson': '{}', 'time': 2},
      {'type': 'tool.result', 'callId': 'tool', 'turn': 1, 'text': 'Результат заглушки', 'time': 2},
      delta('reasoning', '$first '),
    ]);
    await pumpFrames(tester, 12);
    final streamingThought = nodes(tester).singleWhere((n) => n.label.contains('Локальный перевод'));
    expect(streamingThought.rect.height, greaterThanOrEqualTo(48));
    expect(streamingThought.flagsCollection.isLiveRegion, isFalse);
    events([delta('reasoning', '$second ')]);
    await pumpFrames(tester, 10);
    expect(nodes(tester).singleWhere((n) => n.label.contains('Локальный перевод')).id, streamingThought.id);
    final title = nodes(tester).singleWhere((n) => n.label == appL10n.chatThinkingActive);
    activate(title);
    await pumpFrames(tester, 8);
    expect(nodes(tester).any((n) => n.label == appL10n.chatViewOriginal), isTrue);
    events([delta('text', '$start\n\n$target\n\n')]);
    await pumpFrames(tester, 8);
    final heading = nodes(tester).singleWhere((n) => n.label == appL10n.chatThinking);
    expect(heading.id, title.id);
    expect(nodes(tester).any((n) => n.label == appL10n.chatViewOriginal), isTrue);
    expect(nodes(tester).where((n) => n.label == start), hasLength(1));
    final paragraph = nodes(tester).singleWhere((n) => n.label == target);
    final before = globalBounds(paragraph).center.dy;
    events([delta('text', late)]);
    await pumpFrames(tester, 10);
    final after = nodes(tester).singleWhere((n) => n.label == target);
    expect(after.id, paragraph.id);
    expect(globalBounds(after).center.dy, closeTo(before, 1));
    events([
      {
        'type': 'assistant.message',
        'attemptId': 'fixture',
        'seq': 3,
        'turn': 1,
        'blocks': [
          {'type': 'reasoning', 'text': '$first $second '},
          {'type': 'text', 'text': '$start\n\n$target\n\n$late'},
        ],
        'time': 3,
      },
      {
        'type': 'turn.end',
        'turn': 1,
        'reason': {'kind': 'completed'},
        'time': 4,
      },
    ]);
    await pumpFrames(tester, 12);
    expect(nodes(tester).singleWhere((n) => n.label == target).id, paragraph.id);
    expect(nodes(tester).where((n) => n.label == start), hasLength(1));
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.chatThinking));
    await pumpFrames(tester, 8);
    expect(nodes(tester).where((n) => n.label == appL10n.chatViewOriginal), isEmpty);
    expect(sent, [first, second]);
    expect(tester.takeException(), isNull);
  });
}
