// A coordinate-free readout of the chart's normalized data. The drawing and
// its pointer-only tooltips keep their exact layout and gesture behavior.
part of 'dsh_ui_chart.dart';

String _chartReadoutTitle() => AppLocale.inline('图表数据', 'Chart data', 'Данные диаграммы');

/// A pinned alternative to tapping a plot inside a wide, horizontally
/// scrollable viewport. The live, unrounded data stays in one shared sheet.
void showDshUiChartData(BuildContext context, DshUiChart chart) => _showChartReadout(context, chart);
String get dshUiChartDataLabel => _chartReadoutTitle();

void _showChartReadout(BuildContext context, DshUiChart chart) {
  unawaited(showAppSheet<void>(context, heightFactor: 0.82, builder: (context) => _ChartReadout(chart)));
}

typedef _ChartReadoutRow = ({String heading, List<String> fields});
typedef _ChartReadoutRowBuilder = _ChartReadoutRow Function();

class _ChartReadout extends StatelessWidget {
  const _ChartReadout(this.chart);

  final DshUiChart chart;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme;
    final rows = _chartReadoutRows(chart, l10n).toList(growable: false);
    return SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitleBar(_chartReadoutTitle(), maxLines: 2),
          Expanded(
            child: rows.isEmpty
                ? Center(child: Text(l10n.viewChartNoData))
                : ListView.separated(
                    key: const ValueKey('dsh-ui-chart-readout'),
                    padding: const EdgeInsets.fromLTRB(kSheetGutter, 4, kSheetGutter, 16),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final row = rows[index]();
                      if ((chart.series.length > 1 && row.fields.length > 1) ||
                          row.fields.length > 6 ||
                          row.fields.join().length > 480) {
                        return Semantics(
                          container: true,
                          explicitChildNodes: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                container: true,
                                header: true,
                                child: Text(row.heading, style: style.titleSmall),
                              ),
                              for (final field in row.fields)
                                Semantics(
                                  container: true,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    child: Text(field, style: style.bodyMedium),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }
                      return Semantics(
                        container: true,
                        excludeSemantics: true,
                        label: [row.heading, ...row.fields].join('\n'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(row.heading, style: style.titleSmall),
                              for (final field in row.fields) Text(field, style: style.bodyMedium),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

Iterable<_ChartReadoutRowBuilder> _chartReadoutRows(DshUiChart chart, L10n l10n) sync* {
  String value(double? number, [String? unit]) {
    if (number == null || !number.isFinite) return l10n.viewChartNoData;
    // Use the normalized value itself, not the rounded visual tick format.
    var raw = number.toString();
    if (raw.endsWith('.0')) raw = raw.substring(0, raw.length - 2);
    if (AppLocale.isRussian) raw = raw.replaceFirst('.', ',');
    return unit == null || unit.isEmpty ? raw : (unit == '%' ? '$raw%' : '$raw $unit');
  }

  String name(String? text, int index) => text == null || text.trim().isEmpty ? '${index + 1}' : text;
  String category(int index) => name(chart.categories[index], index);
  String seriesName(DshUiSeries series, int index) =>
      series.name == null || series.name!.trim().isEmpty ? l10n.viewChartSeries(index + 1) : series.name!;
  String field(String label, String v) => l10n.viewLabeledValue(label, v);
  _ChartReadoutRowBuilder row(String Function() heading, List<String> Function() fields) =>
      () => (heading: heading(), fields: fields());

  switch (chart.kind) {
    case DshUiChartKind.bar:
    case DshUiChartKind.hbar:
    case DshUiChartKind.line:
    case DshUiChartKind.area:
    case DshUiChartKind.radar:
    case DshUiChartKind.donut:
      for (var index = 0; index < chart.categories.length; index++) {
        final i = index;
        yield row(
          () => category(i),
          () => [
            for (final (s, series) in chart.series.indexed)
              field(seriesName(series, s), value(series.values[i], series.right ? chart.unitRight : chart.unit)),
          ],
        );
      }
    case DshUiChartKind.scatter:
      for (final (s, series) in chart.series.indexed) {
        for (final (i, point) in series.points.indexed) {
          yield row(
            () => '${seriesName(series, s)}. ${name(point.label, i)}',
            () => [
              field(chart.xLabel ?? l10n.viewChartX, value(point.x, chart.xUnit)),
              field(chart.yLabel ?? l10n.viewChartY, value(point.y, chart.unit)),
              if (point.size != null) field(l10n.viewChartSize, value(point.size)),
            ],
          );
        }
      }
    case DshUiChartKind.gauge:
      final gauge = chart.gauge!;
      yield row(
        () => gauge.label ?? l10n.viewChartGauge,
        () => [
          value(gauge.value, chart.unit),
          field(l10n.viewChartMin, value(gauge.min, chart.unit)),
          field(l10n.viewChartMax, value(gauge.max, chart.unit)),
          if (gauge.target != null) l10n.viewChartTarget(value(gauge.target, chart.unit)),
        ],
      );
    case DshUiChartKind.heatmap:
      final heat = chart.heatmap!;
      for (final (r, label) in heat.rows.indexed) {
        for (final (c, column) in heat.columns.indexed) {
          yield row(() => '${name(label, r)}. ${name(column, c)}', () => [value(heat.values[r][c], chart.unit)]);
        }
      }
    case DshUiChartKind.gantt:
      final gantt = chart.gantt!;
      for (final task in gantt.tasks) {
        String date(DateTime time) => dshUiDateLabel(time, timed: gantt.timed, year: true);
        yield row(
          () => task.name,
          () => [
            if (task.milestone)
              field(l10n.viewChartMilestone, date(task.start))
            else
              l10n.viewChartDateRange(date(task.start), date(dshUiGanttLastDay(gantt, task))),
            if (task.progress case final progress?) l10n.viewChartProgressSemantics(_percentText(progress)),
            ?task.group,
          ],
        );
      }
    case DshUiChartKind.funnel:
      final values = chart.series.first.values;
      for (final (i, amount) in values.indexed) {
        final conversion = i == 0 ? null : _rate(amount, values[i - 1]);
        final share = i <= 1 ? null : _rate(amount, values.first);
        yield row(
          () => category(i),
          () => [
            value(amount, chart.unit),
            if (conversion != null) field(l10n.viewChartConversion, _percentText(conversion)),
            if (share != null) field(l10n.viewChartShareOfFirst, _percentText(share)),
          ],
        );
      }
    case DshUiChartKind.waterfall:
      final bars = dshUiWaterfallBars(chart);
      for (final (i, (_, total)) in bars.indexed) {
        yield row(
          () => category(i),
          () => [
            if (_isTotal(chart, i))
              field(l10n.viewChartTotal, value(total, chart.unit))
            else ...[
              field(l10n.viewChartChange, value(chart.series.first.values[i], chart.unit)),
              field(l10n.viewChartRunningTotal, dshUiWithUnit(total, chart.unit)),
            ],
          ],
        );
      }
    case DshUiChartKind.boxplot:
      for (final (i, box) in chart.boxplot!.boxes.indexed) {
        yield row(
          () => category(i),
          () => [
            field(l10n.viewChartMin, value(box.min, chart.unit)),
            field(l10n.viewChartQ1, value(box.q1, chart.unit)),
            field(l10n.viewChartMedian, value(box.median, chart.unit)),
            field(l10n.viewChartQ3, value(box.q3, chart.unit)),
            field(l10n.viewChartMax, value(box.max, chart.unit)),
            if (box.count case final count?) l10n.viewChartSampleCount(count),
            if (box.outlierCount > 0) l10n.viewChartOutliers(box.outlierCount),
          ],
        );
        // A box can have 200 plotted outliers. Keep each stop short enough
        // to read instead of cramming them all into the summary node.
        for (var start = 0; start < box.outliers.length; start += 10) {
          final from = start;
          final to = math.min(from + 10, box.outliers.length);
          yield row(
            () => '${category(i)}. ${l10n.viewChartOutliersName} ${from + 1}–$to',
            () => [for (final v in box.outliers.getRange(from, to)) value(v, chart.unit)],
          );
        }
      }
    case DshUiChartKind.candlestick:
      final candles = chart.candles!;
      for (final (i, candle) in candles.candles.indexed) {
        yield row(
          () => category(i),
          () => [
            field(l10n.viewChartOpen, value(candle.open, chart.unit)),
            field(l10n.viewChartHigh, value(candle.high, chart.unit)),
            field(l10n.viewChartLow, value(candle.low, chart.unit)),
            field(l10n.viewChartClose, value(candle.close, chart.unit)),
            field(l10n.viewChartChange, dshUiSignedPercent(dshUiCandleChange(candles, i))),
            if (candle.volume != null) field(l10n.viewChartVolume, value(candle.volume)),
          ],
        );
      }
  }
}
