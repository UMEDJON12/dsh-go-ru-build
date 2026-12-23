// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/chat/render/reading_paragraph.dart';
import 'package:dsh_app/ui/chat/run_info.dart';
import 'package:dsh_app/ui/chat/step_detail_page.dart';
import 'package:dsh_app/ui/chat/step_excerpt.dart';
import 'package:dsh_app/ui/chat/step_speech.dart';
import 'package:dsh_app/ui/chat/step_speech_scope.dart';
import 'package:dsh_app/ui/chat/tool_view.dart';
import 'package:dsh_app/ui/chat/trajectory_sheet.dart';
import 'package:dsh_app/ui/chat/widgets/tool_row.dart';
import 'package:dsh_app/ui/settings/interface_page.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader_regression_test.dart' show nodes, activate, globalBounds, hitAt;
import 'support/harness.dart';
import 'support/sample_chat.dart';

const _id = '00000000-0000-4000-8800-badc0ffee000';
const _private = 'synthetic-not-for-speech';
const _cmd = 'ls -la /root/work';
const _thought = 'Проверю файлы проекта';
final _clock = DateTime.utc(2026, 1, 1);
DateTime _at(int ms) => _clock.add(Duration(milliseconds: ms));

final _agent = tool(
  'call_agent777',
  'agy_tool',
  {
    'id': _id,
    'tool_name': 'run_command',
    'arguments': jsonEncode({
      'CommandLine': _cmd,
      'token': _private,
      'env': {'PASSWORD': _private},
    }),
  },
  result: jsonEncode({
    'id': _id,
    'content': [
      {'type': 'text', 'text': 'Найдено три файла. ${'Запись. ' * 40}Последняя строка.'},
    ],
    'credentials': _private,
  }),
);

final _tools = [
  _agent,
  tool('read-1', 'read', {'file_path': '/root/lib/tokenizer.dart'}, result: 'Открыто пять строк'),
  tool('shell-2', 'bash', {'command': 'cat README'}, status: ToolStatus.failed, result: 'Ошибка чтения'),
];

final _trace = TurnTrace(
  turn: 5,
  startSeq: 100,
  start: _clock,
  spans: [
    TraceSpan(
      kind: TraceKind.model,
      step: 2,
      seq: 101,
      start: _clock,
      end: _at(7200),
      toolCalls: 3,
      hasReasoning: true,
    ),
    for (final (i, t) in _tools.indexed)
      TraceSpan(
        kind: TraceKind.tool,
        step: 2,
        seq: 102 + i,
        start: _at(7200 + i * 30),
        end: _at(7230 + i * 30),
        toolName: t.name,
        callId: t.callId,
        arguments: t.arguments,
        failed: t.status == ToolStatus.failed,
      ),
  ],
  endSeq: 110,
  end: _at(7310),
  endReason: const TurnEndReason('completed'),
);

List<ChatItem> _items() => [
  assistant(93, '', reasoning: 'Чужой ответ'),
  assistant(101, '', reasoning: _thought, rowKey: 'm5.2'),
  ..._tools,
];

void main() {
  setUp(() {
    AppLocale.use(AppLocale.ru);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  test('8: exact durable message, exact live row, no inference for page gaps or interrupted retries', () {
    final items = StepReplies([
      ..._items(),
      assistant(500, '', streaming: true, rowKey: 'm5.3', reasoning: 'Свежий текст'),
    ]);
    expect(items.forSpan(5, _trace.spans.first)?.reasoning, _thought);
    final live = TraceSpan(kind: TraceKind.model, step: 3, seq: -1, start: _clock);
    expect(items.forSpan(5, live)?.reasoning, 'Свежий текст');
    expect(items.forSpan(6, live), isNull);
    expect(
      items.forSpan(5, TraceSpan(kind: TraceKind.model, step: 3, seq: -1, start: _clock, end: _at(1), cutShort: true)),
      isNull,
    );
    expect(items.forSpan(5, TraceSpan(kind: TraceKind.model, step: 2, seq: 812, start: _clock)), isNull);
  });

  test('8: agent summaries resolve nested arguments and results; only explicit details retain long text', () {
    final v = ToolView.of(_agent);
    expect(v.verb, appL10n.stepReaderAgent);
    expect(v.summary, contains(_cmd));
    expect(v.summary, isNot(contains(_id)));
    final brief = describeTool(v, detailed: false, duration: const Duration(milliseconds: 30));
    final long = describeTool(v, detailed: true, duration: const Duration(milliseconds: 30));
    for (final words in [brief, long]) {
      expect(words, contains('Инструмент агента'));
      expect(words, contains(_cmd));
      expect(words, contains('Найдено три файла'));
      expect(words, contains('Выполнено'));
      expect(words, contains('меньше 0,1 секунды'));
      expect(words, isNot(contains(_id)));
      expect(words, isNot(contains(_private)));
      expect(words, isNot(contains('agy_tool')));
      expect(words, isNot(contains('call_agent777')));
      expect(words, isNot(contains('Последняя строка')));
    }
    expect(brief.length, lessThan(long.length));
    expect(_agent.resultText, contains('Последняя строка'));
    expect(_agent.arguments, contains(_private));
  });

  test('8: running, permission, refused, failed, cancelled and success are distinct; commands and URLs are safe', () {
    final phrases = <String>{};
    for (final status in ToolStatus.values) {
      final item = tool('t', 'bash', {'command': 'printf done'}, status: status);
      final words = describeTool(ToolView.of(item), detailed: false);
      expect(words, contains('printf done'));
      phrases.add(words);
    }
    expect(phrases, hasLength(ToolStatus.values.length - 1)); // streaming and running intentionally share one label
    expect(phrases.join(' '), contains('Выполняется'));
    expect(phrases.join(' '), contains('Отклонено'));
    expect(phrases.join(' '), contains('Отменено'));
    final unsafe = [
      'curl -H "Authorization: Bearer $_private" https://example.invalid',
      'curl http://guest:$_private@127.0.0.1:13080/?q=$_private#$_private',
      'read --password="$_private"',
      'AUTH_TOKEN=$_private',
      'слово пароль: $_private',
      'curl https://example.invalid/?key=$_private',
      'run --api-key $_private',
      'cookie: session=$_private',
      'id $_id call_secret42 run_testid99',
    ];
    for (final input in unsafe) {
      final words = stepExcerpt(input, 400);
      for (final forbidden in [_id, _private, 'call_secret42', 'run_testid99']) {
        expect(words, isNot(contains(forbidden)), reason: input);
      }
    }
    final agy = tool(
      't',
      'agy_tool',
      {
        'request': {
          'tool': 'read_file',
          'parameters': {'targetFile': '/root/data.dat'},
        },
      },
      status: ToolStatus.failed,
      result: '{"stdout":"не итог","stderr":"Доступ закрыт"}',
    );
    final error = describeTool(ToolView.of(agy), detailed: false);
    expect(error, contains('/root/data.dat'));
    expect(error, contains('Доступ закрыт'));
    expect(error, contains('Ошибка'));
    expect(error, isNot(contains('не итог')));
    final link = tool('t', 'web_fetch', {'url': 'http://127.0.0.1:13080/report?auth=$_private#$_private'});
    final url = describeTool(ToolView.of(link), detailed: false);
    expect(url, contains('127.0.0.1:13080/report'));
    expect(url, isNot(contains(_private)));
    final unknown = tool('t', 'agy_tool', {
      'opaque_id': _id,
      'debug_key': _private,
    }, result: '{"id":"$_id","raw":"$_private"}');
    final minimal = describeTool(ToolView.of(unknown), detailed: true);
    expect(minimal, contains('Инструмент агента'));
    expect(minimal, isNot(contains(_id)));
    expect(minimal, isNot(contains(_private)));
  });

  testWidgets('8: reader swipes every timeline call without expanding the group; separate actual taps and bounds', (
    tester,
  ) async {
    usePhoneView(tester);
    TraceSpan? selected;
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: ChatReadingScope(
            active: true,
            child: TrajectoryList(
              trace: _trace,
              total: _trace.duration!,
              tools: toolsById(_items()),
              replies: StepReplies(_items()),
              onOpen: (span) => selected = span,
            ),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    expect(find.byType(SpanTile), findsNWidgets(4));
    final order = nodes(tester).where((n) => n.label.contains(', длительность ')).toList();
    expect(order, hasLength(4));
    for (final (i, match) in [_thought, _cmd, '/root/lib/tokenizer.dart', 'cat README'].indexed) {
      final n = order[i];
      expect(n.label, contains(match));
      expect(n.flagsCollection.isButton, isTrue);
      expect(n.flagsCollection.isLiveRegion, isFalse);
      expect(n.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
      final bounds = globalBounds(n);
      expect(bounds.height, greaterThan(30));
      expect(hitAt(n.owner!.rootSemanticsNode!, bounds.center)?.id, n.id);
      activate(n);
      await tester.pump();
      expect(selected, same(_trace.spans[i]));
    }
    expect(order.first.label, contains('7,2'));
    expect(order[1].label, contains('Найдено три файла'));
    expect(order[2].label, contains('Открыто пять строк'));
    expect(order[3].label, contains('Ошибка чтения'));
    final all = nodes(tester).map((n) => n.label).join(' ');
    for (final hidden in [_id, _private, 'Чужой ответ', 'Последняя строка']) {
      expect(all, isNot(contains(hidden)));
    }
  });

  testWidgets('8: actual activity sheet routes its spoken agent action into the unabridged detail page', (
    tester,
  ) async {
    usePhoneView(tester);
    tester.platformDispatcher.semanticsEnabledTestValue = true;
    try {
      final harness = ChatHarness(
        session: 's1',
        states: {
          's1': ChatState(loading: false, items: _items(), turns: [_trace]),
        },
      );
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showTrajectorySheet(context, sessionId: 's1', turn: 5),
                child: const Text('Показать шаги'),
              ),
            ),
          ),
          overrides: harness.overrides,
        ),
      );
      await tester.tap(find.text('Показать шаги'));
      await pumpFrames(tester, 40);
      expect(find.byType(TrajectorySheet), findsOneWidget);
      expect(find.byType(SpanTile), findsNWidgets(4));
      await tester.ensureVisible(find.byType(SpanTile).at(1));
      await pumpFrames(tester);
      final call = nodes(tester).singleWhere((n) => n.label.contains(_cmd));
      expect(call.label, contains('Найдено три файла'));
      activate(call);
      await pumpFrames(tester, 40);
      expect(find.byType(StepDetailPage), findsOneWidget);
      expect(tester.widget<StepDetailPage>(find.byType(StepDetailPage)).callId, _agent.callId);
      expect(_agent.resultText, contains('Последняя строка'));
      await tester.pumpWidget(const SizedBox());
    } finally {
      tester.platformDispatcher.clearSemanticsEnabledTestValue();
    }
  });

  testWidgets('8: real preference uses separate selected buttons, changes the live row and survives a restart', (
    tester,
  ) async {
    usePhoneView(tester);
    Future<void> open() async {
      await tester.pumpWidget(
        testApp(
          StepSpeechPreferences(
            child: Scaffold(
              body: ListView(
                children: [
                  const StepSpeechSection(),
                  ToolRow(item: _agent, onRespond: (_, _) async {}, duration: const Duration(seconds: 1)),
                ],
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(StepSpeechSection)));
      for (var i = 0; i < 30 && !container.read(settingsProvider).loaded; i++) {
        await tester.pump();
      }
      expect(container.read(settingsProvider).loaded, isTrue);
      await pumpFrames(tester, 20);
    }

    await open();
    final before = nodes(tester).singleWhere((n) => n.label.contains(_cmd));
    final length = before.label.length;
    final selected = nodes(tester).singleWhere((n) => n.label == appL10n.stepReaderLong);
    expect(selected.flagsCollection.isButton, isTrue);
    expect(selected.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    activate(selected);
    await pumpFrames(tester, 20);
    final after = nodes(tester).singleWhere((n) => n.label.contains(_cmd));
    expect(after.id, before.id);
    expect(after.label.length, greaterThan(length));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('detailed_step_speech'), isTrue);
    await tester.pumpWidget(const SizedBox());
    await open();
    expect(nodes(tester).singleWhere((n) => n.label.contains(_cmd)).label, after.label);
    activate(nodes(tester).singleWhere((n) => n.label == appL10n.stepReaderShort));
    await pumpFrames(tester, 20);
    expect(prefs.getBool('detailed_step_speech'), isFalse);
    expect(nodes(tester).singleWhere((n) => n.label.contains(_cmd)).label.length, length);
  });
}
