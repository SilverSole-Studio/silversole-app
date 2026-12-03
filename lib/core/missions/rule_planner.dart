import 'dart:math' as math;

import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/game_effect.dart';
import 'package:silversole/core/coach/training_map.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// Missions in a day: the health check (公園晨操) and [gamesPerDay] games
/// (user 2026-12-03：每日任務就三個遊戲加一個健檢).
const missionsPerDay = gamesPerDay + 1;

/// Games in a day, next to the health check.
const gamesPerDay = 3;

/// Which games count as played lately: played within this many days (today
/// included).
const _recentDays = 3;

/// How many practice findings (G2) may put a game in the plan.
const _maxFocusMissions = 2;

/// Earlier days with data needed before yesterday's steps are compared.
const _minBaselineDays = 3;

/// Picks [missionsPerDay] distinct missions for [today] from the wearer's own
/// record. A pure function: the same inputs always give the same plan.
///
/// In order:
/// 1. the health check ([MissionCatalog.checkup], 公園晨操), every day;
/// 2. only with [gaitHistory] (null while step tracking is off): yesterday's
///    steps well under the week before → `walkgroup`; then the first two
///    findings of [detectWeaknesses] (what the weekly grades and the last
///    foot check say could use practice), each giving the first game of its
///    [trainingMap] entry that is not in the plan yet;
/// 3. the rest from the games (nine plus 踩進老街): those not played in the last
///    three days first, the rotation start moving a place every day of the
///    year; when too few are left, the ones played longest ago.
///
/// The game for a finding is the first of its [trainingMap] entry until
/// [effects] has results for that area; then [chooseGame] favours what worked
/// for this wearer. A game a finding put in the plan carries its [FocusArea] and the fixed
/// "main basis" sentence ([explainFinding]: the wearer's own numbers, no
/// language model). The gait rules only add missions and say nothing about
/// health.
///
/// [mobility] stands in for the grades worked out from [gaitHistory], for
/// callers (and tests) that already have them.
MissionPlan planByRules({
  required DateTime today,
  required GameActivityLog activity,
  required FootCheckRecord? lastFootCheck,
  Map<String, DailyGait>? gaitHistory,
  List<WeekMobility>? mobility,
  GameEffectBook effects = GameEffectBook.empty,
}) {
  final picks = <String>[];
  // The weak spot and its basis for the games a finding put in the plan.
  final focusOf = <String, (FocusArea, FindingExplanation?)>{};
  void pick(String id) {
    if (picks.length < missionsPerDay && !picks.contains(id)) picks.add(id);
  }

  // The health check is on the list every day; the three games come after it.
  pick(MissionCatalog.checkup);

  if (gaitHistory != null) {
    if (_stepsLow(gaitHistory, today)) pick('walkgroup');
    final weeks = mobility ?? gradeMobility(gaitHistory, today: today);
    final findings = detectWeaknesses(
      weeks: weeks,
      footCheck: lastFootCheck,
      today: today,
    );
    for (final finding in findings.take(_maxFocusMissions)) {
      final game = chooseGame(
        area: finding.area,
        candidates: [
          for (final id in gamesFor(finding.area))
            if (!picks.contains(id)) id,
        ],
        book: effects,
        // Seeded from the date and the area: the same inputs, the same plan.
        rng: math.Random(dayOfYear(today) * 31 + finding.area.index),
      );
      if (game == null || picks.length >= missionsPerDay) continue;
      pick(game);
      focusOf[game] = (
        finding.area,
        explainFinding(finding, footCheck: lastFootCheck),
      );
    }
  }

  final games = MissionCatalog.gameIds;
  final start = dayOfYear(today) % games.length;
  final rotated = [...games.skip(start), ...games.take(start)];
  bool playedLately(String id) {
    final last = activity.lastPlayed(id);
    return last != null && calendarDaysBetween(last, today) < _recentDays;
  }

  for (final id in rotated.where((id) => !playedLately(id))) {
    pick(id);
  }
  // Everything left was played lately: the one played longest ago first, the
  // rotation breaking ties (sort is not stable, so the index is in the key).
  final rest = [...rotated.where(playedLately)];
  final order = {for (var i = 0; i < rotated.length; i++) rotated[i]: i};
  rest.sort((a, b) {
    final byDay = activity.lastPlayed(a)!.compareTo(activity.lastPlayed(b)!);
    return byDay != 0 ? byDay : order[a]!.compareTo(order[b]!);
  });
  rest.forEach(pick);

  return MissionPlan(
    day: gaitDateKey(today),
    source: MissionPlanSource.rule,
    items: [
      for (final id in picks)
        MissionPlanItem(
          id,
          focus: focusOf[id]?.$1,
          why: focusOf[id]?.$2,
          proven:
              focusOf[id] != null &&
              effects.of(focusOf[id]!.$1, id).isEffective,
        ),
    ],
  );
}

/// G1: yesterday has data, at least [_minBaselineDays] of the seven days
/// before it do too, and yesterday's steps are under 0.7 times
/// their mean. Whole numbers all the way, so exactly 0.7 times does not count.
bool _stepsLow(Map<String, DailyGait> history, DateTime today) {
  DailyGait? on(int daysAgo) =>
      history[gaitDateKey(
        DateTime(today.year, today.month, today.day - daysAgo),
      )];
  final yesterday = on(1);
  if (yesterday == null || !yesterday.hasData) return false;
  var days = 0, total = 0;
  for (var back = 2; back <= 8; back++) {
    final day = on(back);
    if (day != null && day.hasData) {
      days++;
      total += day.steps;
    }
  }
  if (days < _minBaselineDays) return false;
  // steps < 0.7 × (total / days)
  return yesterday.steps * days * 10 < total * 7;
}
