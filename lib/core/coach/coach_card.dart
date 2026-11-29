import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/training_map.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// Most things the "this week's practice" card lists.
const coachCardMaxPicks = 2;

/// An improvement is mentioned for this many weeks after it was seen.
const coachImprovedShownWeeks = 8;

/// One thing to practise this week, the game to do it with and why.
class CoachPick {
  const CoachPick({required this.area, required this.gameId, this.why});

  final FocusArea area;

  /// First game of [gamesFor] for [area] (a `MissionCatalog.gameIds` id).
  final String gameId;

  /// What it was judged from; null when the numbers are missing.
  final FindingExplanation? why;
}

/// A focus that came back to the wearer's usual range.
class CoachImproved {
  const CoachImproved({required this.area, required this.weeks});

  final FocusArea area;

  /// Whole weeks practised, at least 1.
  final int weeks;
}

/// What the "this week's practice" card shows.
class CoachCardData {
  const CoachCardData({this.picks = const [], this.improved = const []});

  /// At most [coachCardMaxPicks]; empty when nothing stands out this week.
  final List<CoachPick> picks;

  /// Improved within [coachImprovedShownWeeks] weeks.
  final List<CoachImproved> improved;
}

/// The card's content, or null when there is too little to say anything: no
/// graded week and nothing from the foot check. A pure function.
///
/// [progress] is the saved practice record as it stands after the same
/// [weeks] and [footCheck] were applied to it (see `refreshFocusProgress`).
CoachCardData? buildCoachCard({
  required List<WeekMobility> weeks,
  required FootCheckRecord? footCheck,
  required FocusProgress progress,
  required DateTime today,
}) {
  final findings = detectWeaknesses(
    weeks: weeks,
    footCheck: footCheck,
    today: today,
  );
  final anyGraded = weeks.any((w) => w.grade != null);
  if (!anyGraded && findings.isEmpty) return null;

  final picks = [
    for (final f in findings.take(coachCardMaxPicks))
      if (gamesFor(f.area).isNotEmpty)
        CoachPick(
          area: f.area,
          gameId: gamesFor(f.area).first,
          why: explainFinding(f, footCheck: footCheck),
        ),
  ];
  final picked = {for (final p in picks) p.area};

  final todayWeek = _mondayKey(today);
  final improved = <CoachImproved>[
    for (final p in progress.improved)
      if (!picked.contains(p.area) &&
          p.improvedWeek != null &&
          _weeksBetween(p.improvedWeek!, todayWeek) <= coachImprovedShownWeeks)
        CoachImproved(
          area: p.area,
          weeks: _weeksBetween(p.startedWeek, p.improvedWeek!).clamp(1, 999),
        ),
  ];
  return CoachCardData(picks: picks, improved: improved);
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
