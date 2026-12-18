// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agy_error_catalog.dart';
import 'package:dsh_app/state/agy_failure.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/turn_failure_text.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/widgets/notice_row.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/sample_chat.dart';

const summary = 'Google Antigravity: Модель недоступна. Обновите список моделей и выберите другую.';
const details =
    'Этап: выбор модели\nИсточник: ответ agy\nПричина: MODEL_NOT_FOUND\nHTTP: 404\nКод JSON-RPC: -32603\nВремя запроса: 6543 мс';
const wire = '$summary\n$details';
const copy = 'Скопировать детали ошибки';

Widget error(String message, {String code = 'TRANSPORT', bool retry = false}) => testApp(
  Scaffold(
    body: SingleChildScrollView(
      child: NoticeRow(
        action: retry ? (label: 'Повторить', onPressed: () {}) : null,
        item: NoticeChatItem(
          seq: 7,
          kind: 'error',
          text: message,
          failure: LlmFailure(code: code, message: message),
        ),
      ),
    ),
  ),
);

List<SemanticsNode> nodes(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal().toList();

void main() {
  setUpAll(loadTestFonts);
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));
  final zero = 'Google Antigravity: ${agyReasons['THOUGHT_ONLY']}';
  const report = 'Этап: ответ модели\nИсточник: DSH Go RU\nПричина: THOUGHT_ONLY\nВремя запроса: 8018 мс';
  const structure = [
    'События ACP: agent_thought_chunk, end_turn, usage_update',
    'Поля чанка: sessionUpdate, content, _meta, другие',
    'Поля события: jsonrpc, method, params',
    'Поля содержимого: type, text',
    'Поля обновления: sessionUpdate, used, size',
    'Поля JSON-RPC: jsonrpc, id, result',
    'Поля результата: stopReason, usage',
    'Продолжение: запрошено один раз',
  ];
  final thought = [zero, report, ...structure].join('\n');
  test('ru.5: old and new thought-only failures preserve only structural information', () {
    final old = '$zero\n$report';
    expect(AgyFailure.parse(old)?.clipboard, old);
    expect(AgyFailure.parse(thought)?.clipboard, thought);
    expect(AgyFailure.parse(thought)?.readerBlocks, [report, ...structure]);
    expect(turnFailureText('EMPTY_RESPONSE', message: thought), zero);
    for (final value in agyAcpEvents) {
      final oldEvent = thought.replaceFirst(structure.first, 'События ACP: $value');
      expect(AgyFailure.parse(oldEvent)?.clipboard, oldEvent);
    }
    for (final key in agyAcpKeys) {
      final withKey = thought.replaceFirst(structure[1], 'Поля чанка: $key');
      expect(AgyFailure.parse(withKey)?.clipboard, withKey);
    }
  });
  test('ru.5: no open key names, duplicate keys, values or raw response strings on clipboard', () {
    for (final bad in [
      thought.replaceFirst('end_turn', 'PRIVATE_SENTINEL'),
      thought.replaceFirst('end_turn', 'agent_thought_chunk'),
      thought.replaceFirst('другие', 'access_token'),
      thought.replaceFirst('другие', 'другие, другие (2)'),
      thought.replaceFirst('другие', 'secret-key-from-server'),
      thought.replaceFirst('sessionUpdate, content', 'sessionUpdate, sessionUpdate'),
      thought.replaceFirst('type, text', 'type, text, /tmp/PRIVATE_SENTINEL'),
      thought.replaceFirst('type, text', 'type, text, name, id, result, status, error, sessionId, update'),
      thought.replaceFirst('type, text', 'type, text: PRIMARY'),
      thought.replaceFirst('запрошено один раз', '12345'),
      thought.replaceFirst('${structure[0]}\n', ''),
      thought.replaceFirst('\n${structure.last}', ''),
      '$thought\nПоля чанка: text',
      '$wire\n${structure.join('\n')}',
    ]) {
      expect(AgyFailure.parse(bad)!.clipboard, contains('Непроверенные данные скрыты.'));
    }
  });
  testWidgets('ru.5: ACP sections are individual swipe targets, copy is an independent button', (tester) async {
    usePhoneView(tester);
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(error(thought, code: 'EMPTY_RESPONSE'));
    await pumpFrames(tester, 4);
    for (final block in [zero, report, ...structure, copy]) {
      await tester.ensureVisible(find.text(block));
      await pumpFrames(tester, 2);
      final target = nodes(tester).singleWhere((n) => n.label == block);
      expect(target.rect.width, greaterThan(0));
      expect(target.rect.height, greaterThan(8));
      if (block == copy) {
        expect(target.rect.height, greaterThanOrEqualTo(48));
        expect(target.getSemanticsData().flagsCollection.isButton, isTrue);
        target.owner!.performAction(target.id, ui.SemanticsAction.tap);
        await pumpFrames(tester, 6);
      }
    }
    expect(copied, [thought]);
    expect(tester.takeException(), isNull);
  });

  test('new provider details replace the generic transport header, not unrelated providers', () {
    expect(turnFailureText('TRANSPORT', message: wire), summary);
    expect(turnFailureText('TRANSPORT', message: 'different'), appL10n.chatErrModelConnection);
    expect(AgyFailure.parse(wire)?.clipboard, wire);
    expect(AgyFailure.parse(null), isNull);
    expect(AgyFailure.parse('Google Antigravity не вернул ответ. Повторите попытку.'), isNull);
  });
  test('every allowlisted reason, stage and source renders as a safe diagnostic', () {
    for (final entry in agyReasons.entries) {
      final text = 'Google Antigravity: ${entry.value}\nЭтап: ответ модели\nИсточник: ответ agy\nПричина: ${entry.key}';
      expect(AgyFailure.parse(text)?.clipboard, text);
    }
    for (final value in agyStages) {
      final text = wire.replaceFirst('выбор модели', value);
      expect(AgyFailure.parse(text)?.clipboard, text);
    }
    for (final value in agySources) {
      final text = wire.replaceFirst('ответ agy', value);
      expect(AgyFailure.parse(text)?.clipboard, text);
    }
    for (final value in ['Код выхода agy: 0', 'Код выхода agy: 137', 'Сигнал: SIGKILL']) {
      final text = '$wire\n$value';
      expect(AgyFailure.parse(text)?.clipboard, text);
    }
  });
  test('tampered remote fields and copied transcript cannot smuggle raw messages or credentials', () {
    for (final text in [
      wire.replaceFirst('выбор модели', 'SECRET'),
      wire.replaceFirst('ответ agy', 'SECRET'),
      wire.replaceFirst('MODEL_NOT_FOUND', 'SECRET'),
      wire.replaceFirst('HTTP: 404', 'HTTP: 404 SECRET'),
      wire.replaceFirst('HTTP: 404', 'HTTP: 200'),
      wire.replaceFirst('6543', '0006543'),
      wire.replaceFirst('6543', '9999999'),
      wire.replaceFirst('мс', 'SECRET'),
      wire.replaceFirst('Модель недоступна', 'SECRET'),
      '$wire\nКод выхода agy: 256',
      '$wire\nHTTP: 404',
      '$wire\nСигнал: SECRET',
      '$wire\nrefresh_token=SECRET',
      wire + ('SECRET' * 1000),
    ]) {
      final value = AgyFailure.parse(text)!;
      expect(value.clipboard, isNot(contains('SECRET')));
      expect(value.details, contains('скрыты'));
    }
  });
  testWidgets('distinct swipe stops, large copy target, reader action copies only safe details', (tester) async {
    usePhoneView(tester);
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(error(wire, retry: true));
    await pumpFrames(tester, 4);
    final seen = nodes(tester);
    final labels = seen.map((n) => n.label);
    expect(labels, containsAllInOrder([summary, details, copy]));
    expect(labels.where((s) => s == copy), hasLength(1));
    expect(labels, contains('Повторить'));
    final target = seen.singleWhere((n) => n.label == copy);
    expect(target.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(target.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    expect(target.rect.height, greaterThanOrEqualTo(48));
    expect(target.rect.width, greaterThanOrEqualTo(48));
    target.owner!.performAction(target.id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 10);
    expect(copied, [wire]);
    expect(find.text('Детали ошибки скопированы'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('chat screen presents the safe error as received from DSH and never replays on copy', (tester) async {
    usePhoneView(tester);
    final copies = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copies.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final failure = LlmFailure.fromJson({'message': wire, 'status': 404, 'code': 'MODEL_UNSUPPORTED'});
    final state = ChatState(
      loading: false,
      items: [
        user(1, 'покажи текущую дату командой date'),
        NoticeChatItem(seq: 10, kind: 'error', text: 'Повторять автоматически нельзя', failure: failure),
      ],
      turns: [TurnTrace(turn: 1, startSeq: 0, start: DateTime(2026), endSeq: 10, end: DateTime(2026), spans: const [])],
    );
    final harness = ChatHarness(session: 's1', states: {'s1': state});
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester, 10);
    expect(find.text(copy), findsOneWidget);
    await tester.ensureVisible(find.text(copy));
    await pumpFrames(tester, 4);
    final target = nodes(tester).singleWhere((n) => n.label == copy);
    expect(target.rect.height, greaterThanOrEqualTo(48));
    expect(target.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    target.owner!.performAction(target.id, ui.SemanticsAction.tap);
    await pumpFrames(tester, 6);
    expect(copies, [wire]);
    expect(harness.controllers['s1']!.sent, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets('unverified provider details are hidden, not shown verbatim or copied', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(error('$wire\naccess_token=SECRET'));
    await pumpFrames(tester, 4);
    expect(nodes(tester).any((n) => n.label.contains('SECRET')), isFalse);
    await tester.tap(find.text(copy));
    await pumpFrames(tester, 5);
    expect(copied.single, isNot(contains('SECRET')));
  });
  testWidgets('a platform clipboard failure is announced instead of pretending success', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'DENIED', message: 'secret not for display');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(error(wire));
    await pumpFrames(tester, 4);
    await tester.tap(find.text(copy));
    await pumpFrames(tester, 12);
    expect(find.text('Не удалось скопировать детали ошибки'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
  });
  testWidgets('unrelated failures keep their normal expandable details and no clipboard shortcut', (tester) async {
    await tester.pumpWidget(error('Другая ошибка'));
    await pumpFrames(tester, 3);
    expect(find.text(copy), findsNothing);
    expect(find.text(appL10n.chatErrModelConnection), findsOneWidget);
    await tester.tap(find.text(appL10n.chatErrModelConnection));
    await pumpFrames(tester, 25);
    expect(find.textContaining('Другая ошибка'), findsOneWidget);
  });
}
