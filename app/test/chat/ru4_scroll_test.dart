// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_list.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show activate, globalBounds, nodes;
import 'support/harness.dart';
import 'support/sample_chat.dart';

const _prompt = 'Новый вопрос';
const _answer = 'Первая строка ответа.';
final _history = <ChatItem>[
  user(1, 'Начало истории'),
  assistant(2, List.generate(65, (i) => 'Старый абзац номер $i.').join('\n\n')),
];
final _echo = UserChatItem(
  seq: 3,
  time: DateTime.utc(2026),
  text: _prompt,
  requestId: 'mine',
  files: const [],
  images: const [],
);

ChatState _pending() => ChatState(
  loading: false,
  items: _history,
  pending: [PendingPrompt(requestId: 'mine', time: _echo.time, text: _prompt)],
);

ChatState _reply(String? text, {bool live = true, String reasoning = ''}) => ChatState(
  loading: false,
  running: live,
  items: [
    ..._history,
    _echo,
    if (text != null) assistant(4, text, streaming: live, reasoning: reasoning, rowKey: 'm1.1'),
  ],
);

ScrollPosition _position(WidgetTester tester) =>
    tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.position;

Future<void> _withChat(
  WidgetTester tester,
  Future<void> Function(FakeChatController chat) run, {
  bool screen = false,
}) async {
  usePhoneView(tester);
  mockClipboard(tester);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.semanticsEnabledTestValue = true;
  try {
    final harness = ChatHarness(
      session: 's1',
      states: {'s1': ChatState(loading: false, items: _history)},
    );
    await tester.pumpWidget(
      testApp(
        screen ? const ChatScreen() : const Scaffold(body: ChatList(sessionId: 's1', topInset: 48, bottomInset: 40)),
        overrides: harness.overrides,
      ),
    );
    await pumpFrames(tester, 12);
    expect(_position(tester).extentAfter, lessThan(1));
    await run(harness.controllers['s1']!);
    expect(tester.takeException(), isNull);
  } finally {
    dispatcher.clearSemanticsEnabledTestValue();
  }
}

void _visibleAtBottom(WidgetTester tester, String text) {
  final scroll = _position(tester);
  expect(scroll.extentAfter, lessThan(1), reason: text);
  final traversal = nodes(tester);
  expect(traversal.where((n) => n.label == appL10n.chatBackToBottom), isEmpty);
  final match = traversal.singleWhere((n) => n.label.contains(text));
  final screen = tester.getRect(find.byType(CustomScrollView));
  final rect = globalBounds(match);
  final ratio = tester.view.devicePixelRatio;
  expect(rect.top / ratio, greaterThanOrEqualTo(screen.top - 1));
  expect(rect.bottom / ratio, lessThanOrEqualTo(screen.bottom + 1));
  expect(rect.height, greaterThan(1));
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.ru);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));
  const android = TargetPlatformVariant({TargetPlatform.android});

  testWidgets('Android chat send, IME, echo, reasoning and first words land; later tokens do not drag', (tester) async {
    await _withChat(tester, (chat) async {
      final field = find.descendant(of: find.byType(Composer), matching: find.byType(TextField));
      await tester.enterText(field, _prompt);
      tester.view.viewInsets = const FakeViewPadding(bottom: 420);
      await pumpFrames(tester);
      await tester.tap(find.byIcon(AppIcons.send));
      await pumpFrames(tester);
      expect(chat.sent, [_prompt]);
      // FakeChatController records the submit instead of contacting a host.
      // Drive its real optimistic / echo / stream projections explicitly.
      chat.emit(_pending());
      await pumpFrames(tester);
      _visibleAtBottom(tester, _prompt);
      tester.view.viewInsets = const FakeViewPadding();
      chat.emit(_reply(null));
      await pumpFrames(tester, 10);
      _visibleAtBottom(tester, _prompt);
      const thought = 'Подготовка.';
      chat.emit(_reply('', reasoning: thought));
      await pumpFrames(tester);
      expect(_position(tester).extentAfter, lessThan(1));
      chat.emit(_reply(_answer, reasoning: thought));
      await pumpFrames(tester);
      _visibleAtBottom(tester, _answer);
      final start = _position(tester).pixels;
      final id = nodes(tester).singleWhere((n) => n.label == _answer).id;
      for (final n in [10, 20]) {
        chat.emit(_reply('$_answer\n\n${'Продолжение ответа.\n\n' * n}', reasoning: thought));
        await pumpFrames(tester);
        expect(_position(tester).pixels, closeTo(start, 1));
        expect(nodes(tester).singleWhere((n) => n.label == _answer).id, id);
      }
      expect(_position(tester).extentAfter, greaterThan(100));
    }, screen: true);
  }, variant: android);

  testWidgets('fast echo without a pending frame and a complete answer both land', (tester) async {
    await _withChat(tester, (chat) async {
      chat.emit(_reply(null));
      await pumpFrames(tester);
      _visibleAtBottom(tester, _prompt);
      chat.emit(_reply(_answer, live: false));
      await pumpFrames(tester);
      _visibleAtBottom(tester, _answer);
    });
  }, variant: android);

  testWidgets('history reading wins over pending, echo and answer until explicit reader jump', (tester) async {
    await _withChat(tester, (chat) async {
      final scroll = _position(tester);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 420));
      await pumpFrames(tester, 12);
      final held = scroll.pixels;
      expect(scroll.extentAfter, greaterThan(160));
      final paragraph = nodes(tester).where((n) => n.label.startsWith('Старый абзац')).toList();
      final middle = paragraph[paragraph.length ~/ 2];
      final placement = globalBounds(middle);
      for (final state in [_pending(), _reply(null), _reply(_answer)]) {
        chat.emit(state);
        await pumpFrames(tester);
        expect(scroll.pixels, closeTo(held, 0.5));
        expect(globalBounds(nodes(tester).singleWhere((n) => n.id == middle.id)).top, closeTo(placement.top, 1));
      }
      final jump = nodes(tester).singleWhere((n) => n.label == appL10n.chatBackToBottom);
      expect(jump.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
      activate(jump);
      // Frame one jumps to the estimated end; frame two lays the newly
      // visible rows out. extentAfter alone cannot detect an overshoot.
      await pumpFrames(tester, 2);
      expect(scroll.pixels, closeTo(scroll.maxScrollExtent, 0.01));
      expect(scroll.isScrollingNotifier.value, isFalse);
      await pumpFrames(tester, 4);
      _visibleAtBottom(tester, _answer);
      chat.emit(ChatState(loading: false, items: [..._reply(_answer, live: false).items, assistant(5, 'Далее.')]));
      await pumpFrames(tester);
      _visibleAtBottom(tester, 'Далее.');
    });
  }, variant: android);

  testWidgets('a new reply never cancels a drag in progress', (tester) async {
    await _withChat(tester, (chat) async {
      chat.emit(_reply(null));
      await pumpFrames(tester);
      final scroll = _position(tester);
      final finger = await tester.startGesture(tester.getCenter(find.byType(CustomScrollView)));
      await finger.moveBy(const Offset(0, 100));
      await tester.pump();
      final held = scroll.pixels;
      chat.emit(_reply(_answer));
      await tester.pump();
      expect(scroll.pixels, closeTo(held, 1));
      await finger.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(scroll.pixels, lessThan(held - 40));
      await finger.up();
      await pumpFrames(tester);
    });
  }, variant: android);
}
