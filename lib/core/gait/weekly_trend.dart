import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';

/// The six lines the weekly trend page draws, in the order it draws them.
enum TrendMetric {
  dailySteps,
  cadence,
  walkingMinutes,
  strideVariation,
  symmetry,
  doubleSupport;

  /// Whether a bigger figure is the better one.
  bool get higherIsBetter => switch (this) {
    strideVariation || doubleSupport => false,
    _ => true,
  };

  /// Ratios kept as 0–1 are shown as percentages.
  double get displayFactor => switch (this) {
    strideVariation || symmetry || doubleSupport => 100,
    _ => 1,
  };

  /// The [MobilityMetric] this line is graded as, when it has one. Walking
  /// minutes is not one of the five the A–E grade is built from.
  MobilityMetric? get mobility => switch (this) {
    dailySteps => MobilityMetric.dailySteps,
    cadence => MobilityMetric.cadence,
    walkingMinutes => null,
    strideVariation => MobilityMetric.strideVariation,
    symmetry => MobilityMetric.symmetry,
    doubleSupport => MobilityMetric.doubleSupport,
  };
}

/// How a week stands against the wearer's own usual, for one metric. Only a
/// three-way split — the A/B and D/E halves of the mobility grade are merged —
/// because that is all a status word or a sentence says.
enum TrendState {
  better,
  same,
  worse,

  /// Not enough weeks behind it (or this week too short) to compare.
  pending;

  /// The same split from a mobility grade.
  static TrendState of(MobilityGrade grade) => switch (grade) {
    MobilityGrade.a || MobilityGrade.b => better,
    MobilityGrade.c => same,
    MobilityGrade.d || MobilityGrade.e => worse,
  };
}

/// Walking minutes is not graded by [MobilityGradeConfig]; it borrows the
/// daily-steps step (a fifth of the usual), the same kind of quantity.
const walkingMinutesRelativeStep = 0.20;

/// One week of every trend metric, oldest first when listed.
class WeekRow {
  const WeekRow({
    required this.weekStart,
    required this.wornDays,
    required this.values,
  });

  /// [gaitDateKey] of the Monday.
  final String weekStart;
  final int wornDays;

  /// Raw figures: ratios as 0–1, steps per worn day, walking minutes per worn
  /// day.
  final Map<TrendMetric, double> values;
}

/// A week's figure for one metric against its own baseline.
class MetricStanding {
  const MetricStanding({
    required this.value,
    required this.baseline,
    required this.step,
    required this.state,
    required this.baselineWeeks,
  });

  final double value;

  /// Median of the earlier weeks, raw units.
  final double baseline;

  /// What counts as a meaningful change, raw units — half the grey band.
  final double step;
  final TrendState state;

  /// Earlier weeks the baseline was taken from.
  final int baselineWeeks;
}

/// Every week in [history], oldest first, with the walking minutes the A–E
/// grade does not carry. The day in progress is left out, as in
/// [gradeMobility].
List<WeekRow> weekRows(Map<String, DailyGait> history, {DateTime? today}) {
  final graded = gradeMobility(history, today: today);
  final todayKey = today == null ? null : gaitDateKey(today);
  final walking = <String, List<DailyGait>>{};
  for (final day in history.values) {
    if (!day.hasData || day.date == todayKey) continue;
    walking.putIfAbsent(weekStartOf(day.date), () => []).add(day);
  }
  return [
    for (final week in graded)
      WeekRow(
        weekStart: week.weekStart,
        wornDays: week.wornDays,
        values: {
          for (final metric in TrendMetric.values)
            if (metric.mobility case final m?)
              if (week.values[m] case final v?) metric: v,
          if (walking[week.weekStart] case final days?)
            TrendMetric.walkingMinutes:
                days.fold(0, (n, d) => n + d.walkingMs) / 60000 / days.length,
        },
      ),
  ];
}

/// How [rows]`[index]` stands on [metric] against the median of the up to
/// [MobilityGradeConfig.maxBaselineWeeks] worn-enough weeks before it. Null
/// when the week has no figure, too few worn days, or too few earlier weeks.
///
/// The baseline and the thresholds are the ones [gradeMobility] uses, so a
/// state here is the same split the mobility card's grade makes.
MetricStanding? standingOf(
  List<WeekRow> rows,
  int index,
  TrendMetric metric, {
  MobilityGradeConfig config = const MobilityGradeConfig(),
}) {
  final row = rows[index];
  final value = row.values[metric];
  if (value == null || row.wornDays < config.minWornDays) return null;

  final eligible = <int>[
    for (var i = index - 1; i >= 0; i--)
      if (rows[i].wornDays >= config.minWornDays) i,
  ].take(config.maxBaselineWeeks);
  if (eligible.length < config.minBaselineWeeks) return null;
  final past = [
    for (final i in eligible)
      if (rows[i].values[metric] case final v?) v,
  ];
  if (past.length < config.minBaselineWeeks) return null;
  final baseline = _median(past);

  final mobility = metric.mobility;
  final relative = mobility == null
      ? walkingMinutesRelativeStep
      : config.relativeStep[mobility];
  final step = relative != null
      ? relative * baseline
      : config.absoluteStep[mobility];
  if (step == null || step <= 0) return null;

  var change = (value - baseline) / step;
  if (!metric.higherIsBetter) change = -change;
  final score = change.clamp(-2.0, 2.0);
  final state = score >= config.bFrom
      ? TrendState.better
      : score > -config.bFrom
      ? TrendState.same
      : TrendState.worse;
  return MetricStanding(
    value: value,
    baseline: baseline,
    step: step,
    state: state,
    baselineWeeks: eligible.length,
  );
}

/// What one trend card draws.
class TrendCard {
  const TrendCard({
    required this.metric,
    required this.values,
    required this.weekStarts,
    required this.openLast,
    required this.usual,
    required this.halfBand,
    required this.latest,
    required this.state,
  });

  final TrendMetric metric;

  /// One figure per week that has data, oldest first, in display units
  /// (percent for the ratios).
  final List<double> values;
  final List<String> weekStarts;

  /// The last point is the week still running.
  final bool openLast;

  /// Centre and half-width of the grey "usual" band, display units; null
  /// with no baseline.
  final double? usual;
  final double? halfBand;

  /// The newest point, display units.
  final double? latest;
  final TrendState state;

  /// A line needs two points.
  bool get hasLine => values.length >= 2;
}

/// The six cards for the last [weeks] calendar weeks (this one included).
///
/// Each point is one whole week. The grey band is the median of the weeks
/// before the newest point, one step either side — "usual" against the same
/// thresholds the status words use. The status word is the newest point's.
List<TrendCard> weeklyTrends(
  Map<String, DailyGait> history, {
  required DateTime today,
  required int weeks,
  MobilityGradeConfig config = const MobilityGradeConfig(),
}) {
  final rows = weekRows(history, today: today);
  final thisMonday = weekStartOf(gaitDateKey(today));
  final first = _shiftWeeks(thisMonday, -(weeks - 1));
  final cards = <TrendCard>[];
  for (final metric in TrendMetric.values) {
    final indexes = [
      for (var i = 0; i < rows.length; i++)
        if (rows[i].weekStart.compareTo(first) >= 0 &&
            rows[i].weekStart.compareTo(thisMonday) <= 0 &&
            rows[i].values[metric] != null)
          i,
    ];
    final f = metric.displayFactor;
    final newest = indexes.isEmpty ? null : indexes.last;
    final standing = newest == null
        ? null
        : standingOf(rows, newest, metric, config: config);
    cards.add(
      TrendCard(
        metric: metric,
        values: [for (final i in indexes) rows[i].values[metric]! * f],
        weekStarts: [for (final i in indexes) rows[i].weekStart],
        openLast: newest != null && rows[newest].weekStart == thisMonday,
        usual: standing == null ? null : standing.baseline * f,
        halfBand: standing == null ? null : standing.step * f,
        latest: newest == null ? null : rows[newest].values[metric]! * f,
        state: standing?.state ?? TrendState.pending,
      ),
    );
  }
  return cards;
}

/// [gaitDateKey] of the Monday of the week [date] falls in.
String weekStartOf(String date) {
  final day = DateTime.parse(date);
  return gaitDateKey(
    DateTime(day.year, day.month, day.day - (day.weekday - 1)),
  );
}

String _shiftWeeks(String weekStart, int weeks) {
  final day = DateTime.parse(weekStart);
  return gaitDateKey(DateTime(day.year, day.month, day.day + 7 * weeks));
}

double _median(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}
