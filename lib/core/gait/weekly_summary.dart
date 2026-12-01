import 'dart:convert';
import 'dart:math' as math;

import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/gait/weekly_trend.dart';

/// A status word of one of the three gait cards, as the server takes it.
enum SummaryState {
  better,
  same,
  worse,
  pending,

  /// Left-right balance with only one sole worn: there is no such figure.
  oneFoot;

  String get wire => switch (this) {
    oneFoot => 'one_foot',
    _ => name,
  };

  static SummaryState of(TrendState state) => switch (state) {
    TrendState.better => better,
    TrendState.same => same,
    TrendState.worse => worse,
    TrendState.pending => pending,
  };
}

/// The one week the sentence is about: its three status words, and the raw
/// figures the server checks the words against. Nothing else about the wearer
/// is in it — no name, no account, no raw sensor data.
class WeeklySummary {
  const WeeklySummary({
    required this.weekStart,
    required this.isCurrent,
    required this.wornDays,
    required this.baselineWeeks,
    required this.steps,
    required this.rhythm,
    required this.balance,
    required this.metrics,
  });

  /// [gaitDateKey] of the Monday of the week.
  final String weekStart;

  /// The week still running, as against the one before it.
  final bool isCurrent;
  final int wornDays;
  final int baselineWeeks;
  final SummaryState steps;
  final SummaryState rhythm;
  final SummaryState balance;

  /// Wire key → this week's figure and the usual one, either null when it
  /// does not exist.
  final Map<String, ({double? week, double? usual})> metrics;

  /// Every status word is the same as usual.
  bool get allSame => [steps, rhythm, balance].every(
    (s) =>
        s == SummaryState.same ||
        s == SummaryState.pending ||
        s == SummaryState.oneFoot,
  );

  /// The request body for `weekly-gait-summary`: exactly the fields the server
  /// accepts and nothing else.
  Map<String, Object?> toBody() => {
    'week': weekStart,
    'is_current': isCurrent,
    'wear_days': wornDays.clamp(0, 7),
    'baseline_weeks': baselineWeeks.clamp(0, 8),
    'steps': steps.wire,
    'rhythm': rhythm.wire,
    'balance': balance.wire,
    'metrics': [
      for (final e in metrics.entries)
        {'key': e.key, 'week': e.value.week, 'usual': e.value.usual},
    ],
  };
}

const _wireKeys = {
  TrendMetric.dailySteps: 'daily_steps',
  TrendMetric.cadence: 'cadence',
  TrendMetric.walkingMinutes: 'walking_min',
  TrendMetric.strideVariation: 'stride_cv_pct',
  TrendMetric.symmetry: 'symmetry_pct',
  TrendMetric.doubleSupport: 'double_support_pct',
};

const _maxWire = {
  TrendMetric.dailySteps: 100000.0,
  TrendMetric.cadence: 250.0,
  TrendMetric.walkingMinutes: 1440.0,
  TrendMetric.strideVariation: 100.0,
  TrendMetric.symmetry: 100.0,
  TrendMetric.doubleSupport: 100.0,
};

/// One figure the way the server takes it: display units, one decimal, inside
/// its range, or null.
double? _wire(TrendMetric metric, double? raw) {
  if (raw == null || !raw.isFinite) return null;
  final v = raw * metric.displayFactor;
  return (v.clamp(0.0, _maxWire[metric]!) * 10).round() / 10;
}

/// The week the sentence is about, or null when no week has a grade yet.
///
/// The same week the mobility card shows: this week once it has a grade,
/// otherwise the latest graded one. A week older than the one before this
/// week is left out — the sentence says "this week" or "last week", and the
/// server accepts no other.
WeeklySummary? buildWeeklySummary(
  Map<String, DailyGait> history, {
  required DateTime today,
}) {
  final graded = gradeMobility(history, today: today);
  final shown = graded.lastIndexWhere((w) => w.grade != null);
  if (shown < 0) return null;

  final thisMonday = weekStartOf(gaitDateKey(today));
  final week = graded[shown];
  final isCurrent = week.weekStart == thisMonday;
  final previous = gaitDateKey(
    DateTime(today.year, today.month, today.day - (today.weekday - 1) - 7),
  );
  if (!isCurrent && week.weekStart != previous) return null;

  final rows = weekRows(history, today: today);
  final index = rows.indexWhere((r) => r.weekStart == week.weekStart);
  if (index < 0) return null;
  final row = rows[index];

  MetricStanding? standing(TrendMetric m) => standingOf(rows, index, m);
  SummaryState stateOf(TrendMetric m) {
    final s = standing(m);
    return s == null ? SummaryState.pending : SummaryState.of(s.state);
  }

  // No left-right figure at all (not just no baseline yet) means one sole.
  final balance = row.values[TrendMetric.symmetry] == null
      ? SummaryState.oneFoot
      : stateOf(TrendMetric.symmetry);

  final steps = standing(TrendMetric.dailySteps);
  return WeeklySummary(
    weekStart: week.weekStart,
    isCurrent: isCurrent,
    wornDays: week.wornDays,
    baselineWeeks: steps?.baselineWeeks ?? 0,
    steps: stateOf(TrendMetric.dailySteps),
    rhythm: stateOf(TrendMetric.strideVariation),
    balance: balance,
    metrics: {
      for (final m in TrendMetric.values)
        if (row.values[m] != null || standing(m) != null)
          _wireKeys[m]!: (
            week: _wire(m, row.values[m]),
            usual: _wire(m, standing(m)?.baseline),
          ),
    },
  );
}

/// What was last written for a week, kept on the phone so the same week is
/// never asked for twice.
class WeeklyCache {
  const WeeklyCache({
    required this.week,
    required this.refused,
    this.headline,
    this.lines = const [],
  });

  /// [WeeklySummary.weekStart] it was written for.
  final String week;

  /// The server answered without a sentence; the app's own is used for the
  /// rest of the week.
  final bool refused;
  final String? headline;
  final List<String> lines;

  String encode() => jsonEncode({
    'week': week,
    'refused': refused,
    'headline': headline,
    'lines': lines,
  });

  /// Null for nothing or anything this app did not write.
  static WeeklyCache? tryDecode(String? raw) {
    if (raw == null) return null;
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final week = json['week'];
    final refused = json['refused'];
    final headline = json['headline'];
    final lines = json['lines'];
    if (week is! String || refused is! bool) return null;
    if (refused) return WeeklyCache(week: week, refused: true);
    if (headline is! String || headline.trim().isEmpty) return null;
    if (lines is! List || lines.length != 3 || lines.any((l) => l is! String)) {
      return null;
    }
    return WeeklyCache(
      week: week,
      refused: false,
      headline: headline,
      lines: lines.cast<String>(),
    );
  }
}

/// How the server answered.
sealed class WeeklyAiResult {
  const WeeklyAiResult();
}

class WeeklyAiWritten extends WeeklyAiResult {
  const WeeklyAiWritten({required this.headline, required this.lines});

  final String headline;
  final List<String> lines;
}

/// The server answered without a sentence (`fallback: true`, or something the
/// app cannot read). Asking again the same week would get the same.
class WeeklyAiRefused extends WeeklyAiResult {
  const WeeklyAiRefused();
}

/// No answer: offline, too slow, signed out, or an HTTP error. Worth asking
/// again the next time the tab opens.
class WeeklyAiUnreachable extends WeeklyAiResult {
  const WeeklyAiUnreachable();
}

/// The server's JSON as a result: written only for `fallback: false` with a
/// headline and exactly three lines, all text. The server already checked the
/// wording; this only checks the shape, plus a length sanity bound.
WeeklyAiResult parseWeeklyResponse(Object? data) {
  if (data is! Map || data['fallback'] != false) return const WeeklyAiRefused();
  final headline = data['headline'];
  final lines = data['lines'];
  if (headline is! String || headline.trim().isEmpty) {
    return const WeeklyAiRefused();
  }
  if (lines is! List || lines.length != 3) return const WeeklyAiRefused();
  final cleaned = <String>[];
  for (final l in lines) {
    if (l is! String || l.trim().isEmpty) return const WeeklyAiRefused();
    cleaned.add(l.trim());
  }
  final head = headline.trim();
  if (math.max(
        head.runes.length,
        cleaned.map((l) => l.runes.length).reduce(math.max),
      ) >
      80) {
    return const WeeklyAiRefused();
  }
  return WeeklyAiWritten(headline: head, lines: cleaned);
}
