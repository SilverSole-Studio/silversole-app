import 'package:collection/collection.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/utils/foot_load_balance.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// A foot check this many days old (today counted as day 0) or older is not
/// used.
const footCheckFreshDays = 30;

/// One thing worth practising, and what it was judged from.
class FocusFinding {
  const FocusFinding({
    required this.area,
    this.metric,
    this.score,
    this.grade,
    this.value,
    this.baseline,
    this.weeksLow = 1,
  });

  final FocusArea area;

  /// The weekly measure that tripped it; null for [FocusArea.rearfootHeavy].
  final MobilityMetric? metric;

  /// That measure's score in the latest graded week (negative is worse than
  /// the wearer's usual); null for [FocusArea.rearfootHeavy].
  final double? score;

  /// That measure's grade in the latest graded week (D or E); null for
  /// [FocusArea.rearfootHeavy].
  final MobilityGrade? grade;

  /// That measure's value in the latest graded week, in the measure's own
  /// units (see [MetricScore.value]); null for [FocusArea.rearfootHeavy].
  final double? value;

  /// The wearer's usual for that measure, the baseline that week was compared
  /// with (see [MetricScore.baseline]); null for [FocusArea.rearfootHeavy].
  final double? baseline;

  /// How many graded weeks in a row, the latest included, the measure was D
  /// or E. 1 for [FocusArea.rearfootHeavy].
  final int weeksLow;

  /// Graded E, or D for two weeks or more: listed before the rest.
  bool get isPersistent => grade == MobilityGrade.e || weeksLow >= 2;

  @override
  String toString() =>
      'FocusFinding($area, $metric, score: $score, weeksLow: $weeksLow)';
}

bool _isLow(MobilityGrade grade) =>
    grade == MobilityGrade.d || grade == MobilityGrade.e;

/// What this wearer could practise more, most pressing first. A pure function.
///
/// - Weekly measures: only the latest week that has a grade is read, and a
///   measure counts when it is graded D or E there (the grader's own cut-off,
///   nothing added here). [FocusArea.rhythm] has two measures; the lower
///   scoring one stands for it.
/// - Foot check: [footCheck] counts when it is under [footCheckFreshDays]
///   days old and its forefoot share falls in [ForeAftBias.rearfoot] — the
///   same band the foot check result page uses.
///
/// Order: persistent ones first (graded E, or D for two or more weeks in a
/// row), then by lower score, then a foot check finding (it has no score),
/// then the order of [FocusArea]. Too little data gives an empty list.
List<FocusFinding> detectWeaknesses({
  required List<WeekMobility> weeks,
  required FootCheckRecord? footCheck,
  required DateTime today,
}) {
  final graded = weeks.where((w) => w.grade != null).toList();
  final found = <FocusArea, FocusFinding>{};

  final latest = graded.lastOrNull;
  if (latest != null) {
    for (final score in latest.metrics.values) {
      if (!_isLow(score.grade)) continue;
      final area = FocusArea.forMetric(score.metric);
      final finding = FocusFinding(
        area: area,
        metric: score.metric,
        score: score.score,
        grade: score.grade,
        value: score.value,
        baseline: score.baseline,
        weeksLow: _weeksLow(graded, score.metric),
      );
      final other = found[area];
      if (other == null || finding.score! < other.score!) {
        found[area] = finding;
      }
    }
  }

  if (_rearfootHeavy(footCheck, today)) {
    found[FocusArea.rearfootHeavy] = const FocusFinding(
      area: FocusArea.rearfootHeavy,
    );
  }

  final list = found.values.toList();
  list.sort((a, b) {
    final byPersistent = (b.isPersistent ? 1 : 0).compareTo(
      a.isPersistent ? 1 : 0,
    );
    if (byPersistent != 0) return byPersistent;
    if (a.score != null && b.score != null) {
      final byScore = a.score!.compareTo(b.score!);
      if (byScore != 0) return byScore;
    } else if (a.score != null || b.score != null) {
      return a.score != null ? -1 : 1;
    }
    return a.area.index.compareTo(b.area.index);
  });
  return list;
}

/// Graded weeks in a row, counting back from the latest, where [metric] was D
/// or E. A gap of more than a week between two graded weeks ends the run.
int _weeksLow(List<WeekMobility> graded, MobilityMetric metric) {
  var count = 0;
  String? next;
  for (final week in graded.reversed) {
    if (next != null && _addDays(week.weekStart, 7) != next) break;
    final grade = week.metrics[metric]?.grade;
    if (grade == null || !_isLow(grade)) break;
    count++;
    next = week.weekStart;
  }
  return count;
}

String _addDays(String key, int days) {
  final d = DateTime.parse(key);
  return gaitDateKey(DateTime(d.year, d.month, d.day + days));
}

bool _rearfootHeavy(FootCheckRecord? check, DateTime today) {
  final fore = check?.foreRatio;
  if (check == null || fore == null) return false;
  final age = calendarDaysBetween(check.takenAt, today);
  if (age < 0 || age >= footCheckFreshDays) return false;
  return FootLoadBalance(
        foreRatio: fore,
        medialRatio: check.medialRatio ?? FootLoadBalance.medialTarget,
      ).foreAft ==
      ForeAftBias.rearfoot;
}
