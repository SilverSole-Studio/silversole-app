import 'dart:convert';

import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/utils/foot_load_balance.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// Whole weeks after which a focus that has not come back to normal is marked
/// [FocusStatus.persisting].
const focusPersistingWeeks = 8;

/// Where one focus stands.
enum FocusStatus {
  /// Found, and still being practised.
  practicing,

  /// The measure is back to C or better (or the foot check is no longer
  /// rear-heavy).
  improved,

  /// [focusPersistingWeeks] weeks on and not improved.
  persisting,
}

/// One "practice period": the week a focus was found and how it has gone
/// since. Only the wearer's own numbers; no judgement about health.
class FocusPractice {
  const FocusPractice({
    required this.area,
    required this.startedOn,
    required this.startedWeek,
    this.startScore,
    this.status = FocusStatus.practicing,
    this.improvedWeek,
  });

  final FocusArea area;

  /// [gaitDateKey] of the day it was found.
  final String startedOn;

  /// [gaitDateKey] of the Monday of the week it was found: the graded week
  /// for a weekly measure, the week of the day for the foot check.
  final String startedWeek;

  /// The measure's score that week; null for [FocusArea.rearfootHeavy].
  final double? startScore;

  final FocusStatus status;

  /// Monday of the week it was first back to normal; set with
  /// [FocusStatus.improved].
  final String? improvedWeek;

  bool get isImproved => status == FocusStatus.improved;

  FocusPractice _with({FocusStatus? status, String? improvedWeek}) =>
      FocusPractice(
        area: area,
        startedOn: startedOn,
        startedWeek: startedWeek,
        startScore: startScore,
        status: status ?? this.status,
        improvedWeek: improvedWeek ?? this.improvedWeek,
      );

  Map<String, Object?> toJson() => {
    'area': area.name,
    'started_on': startedOn,
    'started_week': startedWeek,
    'start_score': ?startScore,
    'status': status.name,
    'improved_week': ?improvedWeek,
  };

  /// Null for anything that is not a practice this app wrote.
  static FocusPractice? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final area = FocusArea.values.asNameMap()[json['area']];
    final status = FocusStatus.values.asNameMap()[json['status']];
    final on = json['started_on'], week = json['started_week'];
    if (area == null || status == null || on is! String || week is! String) {
      return null;
    }
    if (DateTime.tryParse(on) == null || DateTime.tryParse(week) == null) {
      return null;
    }
    final score = json['start_score'];
    final improved = json['improved_week'];
    return FocusPractice(
      area: area,
      startedOn: on,
      startedWeek: week,
      startScore: score is num && score.isFinite ? score.toDouble() : null,
      status: status,
      improvedWeek: improved is String ? improved : null,
    );
  }
}

/// Every focus's latest practice period, at most one per [FocusArea]. What the
/// screens and the weekly AI report read.
class FocusProgress {
  const FocusProgress([this.practices = const {}]);

  static const empty = FocusProgress();

  final Map<FocusArea, FocusPractice> practices;

  FocusPractice? of(FocusArea area) => practices[area];

  /// Found and not yet improved ([FocusStatus.practicing] or
  /// [FocusStatus.persisting]), in the order of [FocusArea].
  List<FocusPractice> get active => [
    for (final area in FocusArea.values)
      if (practices[area] case final p? when !p.isImproved) p,
  ];

  /// Back to normal, in the order of [FocusArea].
  List<FocusPractice> get improved => [
    for (final area in FocusArea.values)
      if (practices[area] case final p? when p.isImproved) p,
  ];

  String encode() => jsonEncode({
    'v': 1,
    'items': [for (final p in practices.values) p.toJson()],
  });

  /// An empty record for anything that is not one this app wrote.
  static FocusProgress tryDecode(String? raw) {
    if (raw == null) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['items'] is! List) return empty;
      final map = <FocusArea, FocusPractice>{};
      for (final item in json['items'] as List) {
        final p = FocusPractice.tryFromJson(item);
        if (p != null) map[p.area] = p;
      }
      return FocusProgress(map);
    } on FormatException {
      return empty;
    }
  }
}

/// Moves [current] forward with what the wearer's record now says. A pure
/// function: the same inputs always give the same result.
///
/// - A focus not yet improved is checked against every graded week after the
///   one it was found in: when its measures (all that have a value that week)
///   are graded C or better, it is [FocusStatus.improved] and that week is
///   kept. [FocusArea.rearfootHeavy] has no weekly measure: a foot check taken
///   on a later day that is no longer rear-heavy counts.
/// - Otherwise, once [focusPersistingWeeks] weeks have passed since it was
///   found (up to the latest graded week; up to today for the foot check),
///   it is [FocusStatus.persisting].
/// - Each of [findings] with no practice, or whose practice is already
///   improved, starts a new one: the latest graded week and its score are
///   kept as the starting point.
FocusProgress updateFocusProgress({
  required FocusProgress current,
  required List<FocusFinding> findings,
  required List<WeekMobility> weeks,
  required FootCheckRecord? footCheck,
  required DateTime today,
}) {
  final graded = weeks.where((w) => w.grade != null).toList();
  final latestWeek = graded.isEmpty ? null : graded.last.weekStart;
  final todayWeek = _mondayKey(today);
  final next = {...current.practices};

  for (final entry in current.practices.entries) {
    final p = entry.value;
    if (p.isImproved) continue;
    final improvedWeek = p.area == FocusArea.rearfootHeavy
        ? _footImprovedWeek(p, footCheck)
        : _weekImproved(p, graded);
    if (improvedWeek != null) {
      next[entry.key] = p._with(
        status: FocusStatus.improved,
        improvedWeek: improvedWeek,
      );
      continue;
    }
    final until = p.area == FocusArea.rearfootHeavy ? todayWeek : latestWeek;
    final persisting =
        until != null &&
        _weeksBetween(p.startedWeek, until) >= focusPersistingWeeks;
    next[entry.key] = p._with(
      status: persisting ? FocusStatus.persisting : FocusStatus.practicing,
    );
  }

  for (final finding in findings) {
    final existing = next[finding.area];
    if (existing != null && !existing.isImproved) continue;
    final week = finding.metric == null ? todayWeek : latestWeek;
    if (week == null) continue;
    next[finding.area] = FocusPractice(
      area: finding.area,
      startedOn: gaitDateKey(today),
      startedWeek: week,
      startScore: finding.score,
    );
  }
  return FocusProgress(next);
}

String? _weekImproved(FocusPractice p, List<WeekMobility> graded) {
  for (final week in graded) {
    if (week.weekStart.compareTo(p.startedWeek) <= 0) continue;
    final scores = [
      for (final m in p.area.metrics)
        if (week.metrics[m] case final s?) s,
    ];
    if (scores.isNotEmpty && scores.every((s) => s.grade.index <= 2)) {
      return week.weekStart;
    }
  }
  return null;
}

String? _footImprovedWeek(FocusPractice p, FootCheckRecord? check) {
  final fore = check?.foreRatio;
  if (check == null || fore == null) return null;
  if (gaitDateKey(check.takenAt).compareTo(p.startedOn) <= 0) return null;
  final bias = FootLoadBalance(
    foreRatio: fore,
    medialRatio: check.medialRatio ?? FootLoadBalance.medialTarget,
  ).foreAft;
  return bias == ForeAftBias.rearfoot ? null : _mondayKey(check.takenAt);
}

String _mondayKey(DateTime day) =>
    gaitDateKey(DateTime(day.year, day.month, day.day - (day.weekday - 1)));

int _weeksBetween(String from, String to) {
  final a = DateTime.parse(from), b = DateTime.parse(to);
  return DateTime.utc(
        b.year,
        b.month,
        b.day,
      ).difference(DateTime.utc(a.year, a.month, a.day)).inDays ~/
      7;
}
