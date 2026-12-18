// 1.9.0: exercise the same routes and accessibility actions a reader uses.
// No real host, permissions, account, WebView session, or model is involved.
import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/session_detail_state.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/fullscreen_draft.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_app/state/timeline_actions.dart';
import 'package:dsh_app/ui/chat/dock/timeline_sheet.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_app_block.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_app_text.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_fullscreen.dart' show dshUiOpenFullscreen;
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_model.dart';
import 'package:dsh_app/ui/plugins/connectors_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart' show ChatHarness, pumpFrames, usePhoneView;
import 'support/timeline_fixture.dart';

final _ru = lookupL10n(AppLocale.ru);

class _Panels extends SessionPanelsController {
  _Panels(super.sessionId);
  @override
  SessionPanels build() => SessionPanels(
    timeline: viewOf(
      tasks: [
        taskJson('task-1', 'Структура отчёта', status: 'pending', details: 'Проверить все заголовки'),
        taskJson('task-2', 'Сравнение данных', status: 'pending'),
      ],
    ),
  );
}

Widget _app(Widget home, {List<Override> overrides = const []}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: AppLocale.ru,
    supportedLocales: AppLocale.supported,
    localizationsDelegates: L10n.localizationsDelegates,
    theme: buildLightTheme(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(accessibleNavigation: true, disableAnimations: true),
      child: child!,
    ),
    home: home,
  ),
);

SemanticsFinder _node(String part, {bool tap = false, bool longPress = false, bool exact = false}) =>
    find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return !node.isMergedIntoParent &&
          (exact ? data.label == part : data.label.contains(part)) &&
          (!tap || data.hasAction(ui.SemanticsAction.tap)) &&
          (!longPress || data.hasAction(ui.SemanticsAction.longPress));
    });
void _target(SemanticsFinder finder) {
  expect(finder, findsOne);
  final rect = finder.evaluate().single.rect;
  expect(rect.width, greaterThanOrEqualTo(44));
  expect(rect.height, greaterThanOrEqualTo(44));
}

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));
  testWidgets('timeline sheet: one target per task, focusable details and note actions', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () => showTimelineSheet(context, 's1'), child: const Text('Открыть')),
          ),
        ),
        overrides: [sessionPanelsProvider.overrideWith2(_Panels.new), timelineEditableProvider.overrideWithValue(true)],
      ),
    );
    await tester.pumpAndSettle();
    tester.semantics.tap(_node('Открыть', tap: true));
    await pumpFrames(tester, 8);
    final row = _node('Структура отчёта', tap: true, longPress: true);
    _target(row);
    _target(_node('Сравнение данных', tap: true, longPress: true));
    expect(row.evaluate().single.getSemanticsData().label, contains('0%'));
    final id = row.evaluate().single.id;
    tester.semantics.tap(row);
    await pumpFrames(tester, 8);
    expect(row.evaluate().single.id, id);
    expect(_node('Проверить все заголовки'), findsOne);
    _target(_node(_ru.chatTimelineOpenDetails, tap: true, exact: true));
    _target(_node(_ru.chatTimelineDiscuss, tap: true, exact: true));
    _target(_node(_ru.chatTimelinePriority, tap: true, exact: true));
    tester.semantics.tap(_node(_ru.chatTimelineDiscuss, tap: true, exact: true));
    await pumpFrames(tester, 8);
    expect(find.byType(TextField), findsOneWidget);
    final input = find.semantics.byPredicate(
      (n) => !n.isMergedIntoParent && n.getSemanticsData().hasAction(ui.SemanticsAction.setText),
    );
    expect(input, findsOne);
    expect(input.evaluate().single.getSemanticsData().hasAction(ui.SemanticsAction.paste), isTrue);
    expect(tester.takeException(), isNull);
  });
  const html =
      '<!doctype html><html><head><title>Карточка</title></head><body>'
      '<h1>Наблюдения</h1><p>Первый <strong>результат</strong></p><img alt="Подпись фотографии">'
      '<ul><li>Абзац 1</li><li>Абзац 2</li></ul><table><tr><th>День</th><td>Вт</td></tr></table>'
      '<style>закрыто</style><script>закрыто</script><div aria-hidden="true">закрыто</div>'
      '<input value="закрыто"><textarea>закрыто</textarea><div hidden>закрыто</div>'
      '<i style="display: none">закрыто</i></body></html>';
  test('HTML reading view keeps original words, headings, table cells and image text, without hidden values', () {
    final data = dshAppTextBlocks(html);
    expect(data.first, (text: 'Наблюдения', heading: true));
    expect(data.map((r) => r.text), [
      'Наблюдения',
      'Первый результат',
      'Подпись фотографии',
      'Абзац 1',
      'Абзац 2',
      'День · Вт',
    ]);
  });
  test('HTML reading view bounds oversized words without splitting emoji', () {
    final text = '👨‍👩‍👧‍👦' * 480;
    final rows = dshAppTextBlocks('<p>$text</p>');
    expect(rows.length, greaterThan(4));
    for (final row in rows) {
      expect(row.text.characters.every((g) => g == '👨‍👩‍👧‍👦'), isTrue);
    }
    expect(rows.map((r) => r.text).join(), text);
    expect(dshAppTextBlocks('a' * 1500000), isEmpty);
  });
  testWidgets('HTML embedded in a chat: independent fallback button opens native paragraph stops', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: SingleChildScrollView(child: DshUiAppBlock(source: html, closed: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = _node('Читать текст страницы', tap: true);
    _target(button);
    tester.semantics.tap(button);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dsh-app-reading-view')), findsOneWidget);
    for (final t in ['Наблюдения', 'Первый результат', 'Абзац 1', 'Абзац 2', 'День · Вт']) {
      expect(_node(t, exact: true), findsOne);
    }
    expect(_node('закрыто'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('fullscreen chart provides a pinned native action and one label per series', (tester) async {
    usePhoneView(tester);
    final chart = DshUiChart(
      path: 'chart',
      kind: DshUiChartKind.bar,
      categories: const ['Весна', 'Лето'],
      unit: 'кг',
      series: const [
        DshUiSeries(name: 'Груши', values: [14, 28]),
        DshUiSeries(name: 'Яблоки', values: [27, 25]),
      ],
    );
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => dshUiOpenFullscreen(context, chart, title: 'Урожай'),
              child: const Text('Развернуть'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.semantics.tap(_node('Развернуть', tap: true));
    await tester.pumpAndSettle();
    final data = _node('Данные диаграммы', tap: true, exact: true);
    _target(data);
    tester.semantics.tap(data);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dsh-ui-chart-readout')), findsOneWidget);
    expect(_node('14 кг'), findsOne);
    expect(_node('27 кг'), findsOne);
    expect(_node('14 кг').evaluate().single.id, isNot(_node('27 кг').evaluate().single.id));
    expect(tester.takeException(), isNull);
  });
  test('official connector strings use Russian; account and external copy are not rewritten', () {
    expect(connectorDisplayText({'en': 'Waiting for you to confirm in the browser'}), 'Подтвердите вход в браузере');
    expect(connectorDisplayText({'zh-CN': '未连接'}), 'Не подключено');
    expect(connectorDisplayText({'ru-RU': 'Подключитесь', 'en': 'Connect'}), 'Подключитесь');
    expect(connectorDisplayText('Acme Connector'), 'Acme Connector');
    expect(connectorDisplayText(''), isEmpty);
    AppLocale.use(AppLocale.en);
    expect(connectorDisplayText('Connect'), 'Connect');
  });
  testWidgets('integrations page: accessible status, separate connection action and server menu', (tester) async {
    usePhoneView(tester);
    const demo = ConnectorAccount(
      key: 'example',
      copy: {
        'title': {'ru': 'Мой сервис'},
      },
      display: {
        'phase': 'idle',
        'badge': 'Not connected',
        'detail': 'Reconnection needed',
        'buttons': [
          {
            'label': 'Connect',
            'command': {'operation': 'demo'},
          },
        ],
      },
    );
    final server = McpManagedServer(
      name: 'Почта',
      configured: true,
      status: McpServerStatus.fromJson({'state': 'connected'}),
    );
    await tester.pumpWidget(
      _app(
        const ConnectorsPage(),
        overrides: [
          connectorAccountsProvider.overrideWith((ref) => Stream.value([demo])),
          mcpServersProvider.overrideWith((ref) => Stream.value([server])),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(_node('Мой сервис, Не подключено'), findsOne);
    expect(_node('Требуется повторное подключение'), findsOne);
    _target(_node('Подключить, Мой сервис', tap: true));
    expect(_node('Not connected'), findsNothing);
    final menu = _node('Другие действия, Почта', tap: true);
    _target(menu);
    tester.semantics.tap(menu);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_node(_ru.connectorsRestart, tap: true), findsOne);
  });

  testWidgets('chat: screen reader can expand the real composer and close it without losing the draft', (tester) async {
    usePhoneView(tester);
    final harness = ChatHarness(
      session: 's1',
      states: {
        's1': ChatState(
          loading: false,
          items: [UserChatItem(seq: 1, time: DateTime(2026), text: 'История', images: const [], files: const [])],
        ),
      },
    );
    await tester.pumpWidget(_app(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester, 8);
    await tester.enterText(find.byType(TextField), 'Неотправленная строка');
    // Simulate a keyboard-free Android accessibility action.
    await pumpFrames(tester, 5);
    final plus = _node(_ru.chatAddAttachment, tap: true, longPress: true);
    _target(plus);
    tester.semantics.longPress(plus);
    await pumpFrames(tester, 8);
    expect(find.byType(FullscreenDraft), findsOneWidget);
    expect(_node('История'), findsNothing);
    expect(_node(_ru.chatAddAttachment), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Неотправленная строка');
    final done = _node(_ru.commonDone, tap: true);
    _target(done);
    tester.semantics.tap(done);
    await pumpFrames(tester, 8);
    expect(find.byType(FullscreenDraft), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Неотправленная строка');
    expect(tester.takeException(), isNull);
  });
  testWidgets('attachment: a single tap and an explicit long press invoke separate actions once', (tester) async {
    int taps = 0, holds = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: AttachButton(onPressed: () => taps++, onExpand: () => holds++),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final plus = _node(_ru.chatAddAttachment, tap: true, longPress: true);
    _target(plus);
    tester.semantics.tap(plus);
    await tester.pump();
    expect((taps, holds), (1, 0));
    tester.semantics.longPress(plus);
    await tester.pump();
    expect((taps, holds), (1, 1));
  });
}
