import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';

/// The time ranges of the report overview (user 2026-12-03：總覽要有週／月／
/// 90 天／年).
enum OverviewRange {
  week(7, 'range_week'),
  month(30, 'range_month'),
  quarter(90, 'range_quarter'),
  year(365, 'range_year');

  const OverviewRange(this.days, this.labelKey);

  /// Days the range covers, today included.
  final int days;

  /// Key in `strings.csv`.
  final String labelKey;
}

/// How a figure moved against the range before it, already turned the right
/// way round: [better] is good news whether the number went up or down.
enum OverviewMove { better, same, worse }

/// One bar of the steps chart: average daily steps over the worn days it
/// covers (a day, a week or a month), null when none was worn.
class OverviewBar {
  const OverviewBar({
    required this.start,
    required this.label,
    required this.steps,
  });

  final DateTime start;

  /// Short axis label, already formatted ("一", "12/1", "3月"...). Empty for
  /// the bars that go unlabeled to keep the axis readable.
  final String label;
  final int? steps;
}

/// One line under the chart: a metric's value over the range, and how it
/// moved against the range before.
class OverviewMetric {
  const OverviewMetric({
    required this.metric,
    required this.value,
    required this.move,
  });

  final MobilityMetric metric;
  final double value;

  /// Null when the range before has no value to compare with.
  final OverviewMove? move;
}

class OverviewSummary {
  const OverviewSummary({
    required this.range,
    required this.wornDays,
    required this.avgSteps,
    required this.prevAvgSteps,
    required this.bars,
    required this.metrics,
  });

  final OverviewRange range;
  final int wornDays;

  /// Average steps per worn day; null without a worn day.
  final int? avgSteps;
  final int? prevAvgSteps;
  final List<OverviewBar> bars;
  final List<OverviewMetric> metrics;

  /// Steps change against the range before, as a whole percentage.
  int? get stepsChangePct {
    if (avgSteps == null || prevAvgSteps == null || prevAvgSteps == 0) {
      return null;
    }
    return ((avgSteps! - prevAvgSteps!) * 100 / prevAvgSteps!).round();
  }
}

/// Below this share of a metric's grading step a change reads as "about the
/// same". The steps are [MobilityGradeConfig]'s own.
const _sameBelow = 0.5;

/// [d] moved by [days] calendar days. Date arithmetic, not a [Duration]: a
/// day is not always 24 hours where clocks change.
DateTime _shift(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

/// The overview for [range] ending [today], from the wearer's days.
OverviewSummary overviewSummary(
  Map<String, DailyGait> history, {
  required DateTime today,
  required OverviewRange range,
  MobilityGradeConfig config = const MobilityGradeConfig(),
}) {
  final day0 = DateTime(today.year, today.month, today.day);
  final first = _shift(day0, -(range.days - 1));
  final prevFirst = _shift(first, -range.days);

  List<DailyGait> between(DateTime from, DateTime to) => [
    for (var d = from; !d.isAfter(to); d = _shift(d, 1))
      if (history[gaitDateKey(d)] case final g? when g.hasData) g,
  ];

  final now = between(first, day0);
  final before = between(prevFirst, _shift(first, -1));

  int? avg(List<DailyGait> days) => days.isEmpty
      ? null
      : (days.fold(0, (n, d) => n + d.steps) / days.length).round();

  final valuesNow = _values(now);
  final valuesBefore = _values(before);
  final metrics = <OverviewMetric>[
    for (final m in const [
      MobilityMetric.cadence,
      MobilityMetric.symmetry,
      MobilityMetric.strideVariation,
      MobilityMetric.doubleSupport,
    ])
      if (valuesNow[m] case final v?)
        OverviewMetric(
          metric: m,
          value: v,
          move: _move(m, v, valuesBefore[m], config),
        ),
  ];

  return OverviewSummary(
    range: range,
    wornDays: now.length,
    avgSteps: avg(now),
    prevAvgSteps: avg(before),
    bars: _bars(range, first, day0, between, avg),
    metrics: metrics,
  );
}

List<OverviewBar> _bars(
  OverviewRange range,
  DateTime first,
  DateTime last,
  List<DailyGait> Function(DateTime, DateTime) between,
  int? Function(List<DailyGait>) avg,
) {
  switch (range) {
    case OverviewRange.week:
      return [
        for (var d = first; !d.isAfter(last); d = _shift(d, 1))
          OverviewBar(
            start: d,
            label: _weekdays[d.weekday - 1],
            steps: avg(between(d, d)),
          ),
      ];
    case OverviewRange.month:
      // Thirty bars; a date under every seventh, counted back from today so
      // today is always labeled.
      return [
        for (var i = 0; i < range.days; i++)
          () {
            final d = _shift(first, i);
            return OverviewBar(
              start: d,
              label: (range.days - 1 - i) % 7 == 0 ? '${d.month}/${d.day}' : '',
              steps: avg(between(d, d)),
            );
          }(),
      ];
    case OverviewRange.quarter:
      // Weeks of seven days ending today; the oldest takes the remainder.
      final bars = <OverviewBar>[];
      var end = last;
      var i = 0;
      while (!end.isBefore(first)) {
        var start = _shift(end, -6);
        if (start.isBefore(first)) start = first;
        bars.add(
          OverviewBar(
            start: start,
            label: i % 3 == 0 ? '${start.month}/${start.day}' : '',
            steps: avg(between(start, end)),
          ),
        );
        end = _shift(start, -1);
        i++;
      }
      return bars.reversed.toList();
    case OverviewRange.year:
      // Twelve calendar months, this one last (so far this month).
      return [
        for (var k = 11; k >= 0; k--)
          () {
            final start = DateTime(last.year, last.month - k);
            final next = DateTime(last.year, last.month - k + 1);
            final end = k == 0 ? last : _shift(next, -1);
            return OverviewBar(
              start: start,
              // Every third month, this one included, so the axis stays readable.
              label: k % 3 == 0 ? '${start.month}月' : '',
              steps: avg(between(start, end)),
            );
          }(),
      ];
  }
}

Map<MobilityMetric, double> _values(List<DailyGait> days) {
  if (days.isEmpty) return const {};
  final all = days.skip(1).fold(days.first, (w, d) => w.merge(d));
  final values = <MobilityMetric, double?>{
    MobilityMetric.cadence: finiteOrNull(all.cadence),
    MobilityMetric.symmetry: finiteOrNull(all.symmetry),
    MobilityMetric.strideVariation: meanDailyStrideCv(days),
    MobilityMetric.doubleSupport: finiteOrNull(all.doubleSupportRatio),
  };
  return {
    for (final e in values.entries)
      if (e.value != null) e.key: e.value!,
  };
}

OverviewMove? _move(
  MobilityMetric metric,
  double value,
  double? before,
  MobilityGradeConfig config,
) {
  if (before == null) return null;
  final relative = config.relativeStep[metric];
  final step = relative != null
      ? relative * before
      : config.absoluteStep[metric];
  if (step == null || step <= 0) return null;
  var change = (value - before) / step;
  if (metric == MobilityMetric.strideVariation ||
      metric == MobilityMetric.doubleSupport) {
    change = -change;
  }
  if (change.abs() < _sameBelow) return OverviewMove.same;
  return change > 0 ? OverviewMove.better : OverviewMove.worse;
}
