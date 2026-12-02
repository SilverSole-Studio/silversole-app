import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/utils/foot_check_rating.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// Monday of the week [n] weeks after 2026-09-07 (a Monday), as a
/// [gaitDateKey].
String monday(int n) => gaitDateKey(DateTime(2026, 9, 7 + 7 * n));

MetricScore metric(
  MobilityMetric m,
  MobilityGrade grade, {
  double score = -0.5,
}) => MetricScore(metric: m, value: 1, baseline: 1, score: score, grade: grade);

/// Week number [n] (see [monday]) with the given metric grades. [grade] is the
/// week's main grade (null: not graded).
WeekMobility week(
  int n, {
  MobilityGrade? grade = MobilityGrade.c,
  Map<MobilityMetric, MobilityGrade> metrics = const {},
  Map<MobilityMetric, double> scores = const {},
}) => WeekMobility(
  weekStart: monday(n),
  wornDays: 5,
  values: const {},
  metrics: {
    for (final e in metrics.entries)
      e.key: metric(e.key, e.value, score: scores[e.key] ?? -0.5),
  },
  score: 0,
  grade: grade,
);

/// A foot check with the given forefoot share, taken [daysAgo] days before
/// [today].
FootCheckRecord footCheck(
  double? fore,
  DateTime today, {
  int daysAgo = 0,
  double? medial = 0.5,
}) => FootCheckRecord(
  rating: FootCheckRating.good,
  takenAt: DateTime(today.year, today.month, today.day - daysAgo, 8),
  foreRatio: fore,
  medialRatio: medial,
);

/// A two-sole gait day with the given steps, cadence (steps per minute),
/// symmetry, stride variation and double-support share.
DailyGait gaitDay(
  DateTime date, {
  int steps = 3000,
  double cadence = 100,
  double symmetry = 0.95,
  double cv = 0.03,
  double doubleSupport = 0.25,
}) {
  const strideMs = 1200;
  final walkingMs = (steps / cadence * 60000).round();
  final contacts = steps ~/ 2;
  final strides = contacts - 1;
  final sd = cv * strideMs;
  FootGaitStats foot(double stanceMs) => FootGaitStats(
    contacts: contacts,
    walkingMs: walkingMs,
    stanceMs: (stanceMs * contacts).round(),
    swingMs: 450 * strides,
    strides: strides,
    strideMs: strideMs * strides,
    strideSqMs: (strides * (strideMs * strideMs + sd * sd)).round(),
  );
  return DailyGait(
    date: gaitDateKey(date),
    steps: steps,
    feet: {GaitFoot.left: foot(700), GaitFoot.right: foot(700 * symmetry)},
    doubleSupportMs: (doubleSupport * walkingMs).round(),
    bothFeetWalkingMs: walkingMs,
  );
}

/// Five worn days from [start] (a Monday), all alike.
Map<String, DailyGait> gaitWeek(
  DateTime start, {
  int steps = 3000,
  double cadence = 100,
  double symmetry = 0.95,
  double cv = 0.03,
  double doubleSupport = 0.25,
}) => {
  for (var i = 0; i < 5; i++)
    gaitDateKey(DateTime(start.year, start.month, start.day + i)): gaitDay(
      DateTime(start.year, start.month, start.day + i),
      steps: steps,
      cadence: cadence,
      symmetry: symmetry,
      cv: cv,
      doubleSupport: doubleSupport,
    ),
};

/// Three usual weeks from [firstMonday], then one week where every measure
/// is clearly lower than usual (graded D, never E: it is a single week).
Map<String, DailyGait> usualThenAllLow(DateTime firstMonday) {
  DateTime at(int w) =>
      DateTime(firstMonday.year, firstMonday.month, firstMonday.day + 7 * w);
  return {
    for (var w = 0; w < 3; w++) ...gaitWeek(at(w)),
    ...gaitWeek(
      at(3),
      steps: 2100,
      cadence: 92,
      symmetry: 0.88,
      cv: 0.05,
      doubleSupport: 0.31,
    ),
  };
}
