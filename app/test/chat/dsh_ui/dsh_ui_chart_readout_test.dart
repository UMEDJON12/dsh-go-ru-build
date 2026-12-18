import 'dart:ui' as ui;

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_chart.dart';
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_fullscreen.dart' show dshUiOpenFullscreen;
import 'package:dsh_app/ui/chat/dsh_ui/dsh_ui_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart' show testApp, usePhoneView;

final _ru = lookupL10n(AppLocale.ru);
const _title = 'Данные диаграммы';
final _sheet = find.byKey(const ValueKey('dsh-ui-chart-readout'));

SemanticsFinder _chartAction() => find.semantics.byPredicate((node) {
  final data = node.getSemanticsData();
  return !node.isMergedIntoParent &&
      data.label.isNotEmpty &&
      data.hint == _title &&
      data.hasAction(ui.SemanticsAction.tap);
});

SemanticsFinder _speaks(String heading, String fragment) => find.semantics.byPredicate((node) {
  final data = node.getSemanticsData();
  return !node.isMergedIntoParent && data.label.startsWith('$heading\n') && data.label.split('\n').contains(fragment);
});

Widget _inline(DshUiChart chart) => testApp(
  Scaffold(
    body: Center(
      child: SizedBox(
        width: 340,
        child: SingleChildScrollView(child: DshUiChartView(chart: chart)),
      ),
    ),
  ),
);

DshUiChart _category(DshUiChartKind kind) => DshUiChart(
  path: 'chart',
  kind: kind,
  categories: const ['Январь', 'Февраль', 'Март'],
  series: const [
    DshUiSeries(name: 'Продажи', values: [127.125, 40, 80]),
  ],
  unit: 'кг',
);

DshUiChart _candles(int count) => DshUiChart(
  path: 'chart',
  kind: DshUiChartKind.candlestick,
  categories: List.generate(count, (i) => 'Период ${i + 1}'),
  candles: DshUiCandles(
    candles: List.generate(
      count,
      (i) => DshUiCandle(open: 10.125 + i, high: 14.0 + i, low: 9.0 + i, close: 13.0 + i, volume: 675.5 + i),
    ),
  ),
  unit: '₽',
);

void main() {
  setUp(() => AppLocale.use(AppLocale.ru));
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  final fixtures = [
    for (final kind in [
      DshUiChartKind.bar,
      DshUiChartKind.hbar,
      DshUiChartKind.line,
      DshUiChartKind.area,
      DshUiChartKind.radar,
      DshUiChartKind.donut,
    ])
      (_category(kind), 'Январь', _ru.viewLabeledValue('Продажи', '127,125 кг')),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.scatter,
        xLabel: 'Расстояние',
        xUnit: 'км',
        yLabel: 'Время',
        unit: 'ч',
        series: [
          DshUiSeries(
            name: 'Поездки',
            points: [
              DshUiPoint(1, 2),
              DshUiPoint(2.125, 4, size: 6.755, label: 'Вторая'),
              DshUiPoint(6, 9),
            ],
          ),
        ],
      ),
      'Поездки. Вторая',
      _ru.viewLabeledValue('Расстояние', '2,125 км'),
    ),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.gauge,
        gauge: DshUiGauge(value: 72.125, label: 'Загрузка', target: 90),
        unit: '%',
      ),
      'Загрузка',
      '72,125%',
    ),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.heatmap,
        heatmap: DshUiHeatmap(
          rows: ['Утро', 'Вечер'],
          columns: ['Вчера', 'Сегодня'],
          values: [
            [1, 7],
            [3.125, null],
          ],
        ),
      ),
      'Вечер. Вчера',
      '3,125',
    ),
    (
      DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.gantt,
        categories: const ['Подготовка'],
        gantt: DshUiGantt(
          tasks: [
            DshUiGanttTask(
              name: 'Подготовка',
              start: DateTime.utc(2026, 12, 1),
              end: DateTime.utc(2026, 12, 5),
              progress: 0.5,
              group: 'Запуск',
            ),
          ],
        ),
      ),
      'Подготовка',
      _ru.viewChartProgressSemantics('50%'),
    ),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.funnel,
        categories: ['Посещения', 'Заказы'],
        series: [
          DshUiSeries(values: [100, 25]),
        ],
      ),
      'Заказы',
      _ru.viewLabeledValue(_ru.viewChartConversion, '25%'),
    ),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.waterfall,
        categories: ['Доход', 'Расход'],
        series: [
          DshUiSeries(values: [100, -30]),
        ],
      ),
      'Расход',
      _ru.viewLabeledValue(_ru.viewChartRunningTotal, '70'),
    ),
    (
      const DshUiChart(
        path: 'chart',
        kind: DshUiChartKind.boxplot,
        categories: ['Проба'],
        boxplot: DshUiBoxplot(
          boxes: [
            DshUiBox(min: 2, q1: 4.125, median: 6, q3: 7, max: 9, outliers: [20.25]),
          ],
        ),
      ),
      'Проба',
      _ru.viewLabeledValue(_ru.viewChartQ1, '4,125'),
    ),
    (_candles(3), 'Период 2', _ru.viewLabeledValue(_ru.viewChartVolume, '676,5')),
  ];

  for (final (chart, heading, fragment) in fixtures) {
    testWidgets('${chart.kind.name}: has a named action and readable data without touching the canvas', (tester) async {
      usePhoneView(tester);
      await tester.pumpWidget(_inline(chart));
      await tester.pumpAndSettle();
      final action = _chartAction();
      expect(action, findsOne);
      expect(_sheet, findsNothing);
      tester.semantics.tap(action);
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(_speaks(heading, fragment), findsOne);
      final close = find.semantics.byLabel(_ru.commonClose);
      tester.semantics.tap(close);
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(_chartAction(), findsOne);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('canvas taps still select visually and do not move focus into the readout', (tester) async {
    usePhoneView(tester);
    final chart = _category(DshUiChartKind.bar);
    await tester.pumpWidget(_inline(chart));
    await tester.pumpAndSettle();
    final summaryNode = _chartAction().evaluate().single.id;
    await tester.tapAt(tester.getCenter(find.byType(DshUiChartView)));
    await tester.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(_chartAction().evaluate().single.id, summaryNode);
  });

  testWidgets('wide fullscreen chart reads later rows through the sheet scroll action', (tester) async {
    usePhoneView(tester);
    final chart = _candles(80);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => dshUiOpenFullscreen(context, chart, title: 'Котировки'),
              child: const Text('Во весь экран'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Во весь экран'));
    await tester.pumpAndSettle();
    tester.semantics.tap(_chartAction());
    await tester.pumpAndSettle();
    final later = _speaks('Период 20', _ru.viewLabeledValue(_ru.viewChartOpen, '29,125 ₽'));
    expect(later, findsNothing);
    for (var i = 0; i < 20 && later.evaluate().isEmpty; i++) {
      final scrollable = find.semantics.byPredicate((node) {
        final data = node.getSemanticsData();
        return !node.isMergedIntoParent && data.hasAction(ui.SemanticsAction.scrollUp) && data.scrollChildCount == 80;
      });
      tester.semantics.scrollUp(scrollable: scrollable);
      await tester.pumpAndSettle();
    }
    expect(later, findsOne);
    expect(tester.takeException(), isNull);
  });
}
