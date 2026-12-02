import 'dart:convert';
import 'dart:math' as math;

import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/training_map.dart';
import 'package:silversole/core/missions/game_activity_store.dart';

/// Whole weeks after a practice period began at which the games played in it
/// are judged when it has not improved by then.
const gameEffectJudgeWeeks = 3;

/// Rounds of a game within one practice period for it to count as "practised
/// with this game" (one stray round says nothing either way).
const gameEffectMinPlays = 2;

/// What one game has done for one [FocusArea] for this wearer: how often the
/// plan chose it, and how the practice periods it was played in ended.
class GameEffect {
  const GameEffect({
    this.picks = 0,
    this.plays = 0,
    this.wins = 0,
    this.losses = 0,
  });

  /// Days the plan put this game in for the area.
  final int picks;

  /// Rounds played in the periods that were judged.
  final int plays;

  /// Judged periods in which the area came back to the wearer's usual range.
  final int wins;

  /// Judged periods that ran [gameEffectJudgeWeeks] weeks without that.
  final int losses;

  GameEffect copyWith({int? picks, int? plays, int? wins, int? losses}) =>
      GameEffect(
        picks: picks ?? this.picks,
        plays: plays ?? this.plays,
        wins: wins ?? this.wins,
        losses: losses ?? this.losses,
      );

  /// Judged at least once.
  bool get hasResult => wins + losses > 0;

  /// Worked better than not for this wearer: more wins than losses.
  bool get isEffective => wins > losses;

  Map<String, Object?> toJson() => {
    'picks': picks,
    'plays': plays,
    'wins': wins,
    'losses': losses,
  };

  static GameEffect? tryFromJson(Object? j) {
    if (j is! Map) return null;
    int n(String k) {
      final v = j[k];
      return v is int && v >= 0 && v < 100000 ? v : 0;
    }

    return GameEffect(
      picks: n('picks'),
      plays: n('plays'),
      wins: n('wins'),
      losses: n('losses'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is GameEffect &&
      other.picks == picks &&
      other.plays == plays &&
      other.wins == wins &&
      other.losses == losses;

  @override
  int get hashCode => Object.hash(picks, plays, wins, losses);
}

/// The per-wearer record of [GameEffect]s, kept on the phone only, plus which
/// practice period of each area has been judged already (by its start day) so
/// a period is never counted twice.
class GameEffectBook {
  const GameEffectBook({
    this.effects = const {},
    this.judgedStart = const {},
  });

  static const empty = GameEffectBook();

  final Map<FocusArea, Map<String, GameEffect>> effects;

  /// [FocusPractice.startedOn] of the last judged period, per area.
  final Map<FocusArea, String> judgedStart;

  GameEffect of(FocusArea area, String game) =>
      effects[area]?[game] ?? const GameEffect();

  /// No game of [area] has a result yet.
  bool noResults(FocusArea area) =>
      !gamesFor(area).any((g) => of(area, g).hasResult);

  GameEffectBook _set(FocusArea area, String game, GameEffect e) =>
      GameEffectBook(
        effects: {
          ...effects,
          area: {...?effects[area], game: e},
        },
        judgedStart: judgedStart,
      );

  /// [game] was put in the plan for [area].
  GameEffectBook withPick(FocusArea area, String game) =>
      _set(area, game, of(area, game).copyWith(picks: of(area, game).picks + 1));

  String encode() => jsonEncode({
    'v': 1,
    'items': [
      for (final a in effects.entries)
        for (final g in a.value.entries)
          {'area': a.key.name, 'game': g.key, ...g.value.toJson()},
    ],
    'judged': {for (final e in judgedStart.entries) e.key.name: e.value},
  });

  /// An empty book for anything that is not one this app wrote.
  static GameEffectBook tryDecode(String? raw) {
    if (raw == null) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['items'] is! List) return empty;
      final map = <FocusArea, Map<String, GameEffect>>{};
      for (final item in json['items'] as List) {
        if (item is! Map) continue;
        final area = FocusArea.values.asNameMap()[item['area']];
        final game = item['game'];
        final e = GameEffect.tryFromJson(item);
        if (area == null || game is! String || e == null) continue;
        if (!gamesFor(area).contains(game)) continue;
        (map[area] ??= {})[game] = e;
      }
      final judged = <FocusArea, String>{};
      final rawJudged = json['judged'];
      if (rawJudged is Map) {
        for (final e in rawJudged.entries) {
          final area = FocusArea.values.asNameMap()[e.key];
          if (area != null && e.value is String) judged[area] = e.value as String;
        }
      }
      return GameEffectBook(effects: map, judgedStart: judged);
    } on FormatException {
      return empty;
    }
  }
}

/// Judges the practice periods in [progress] against what was played, once
/// each, and returns the book with the results added. A pure function.
///
/// For each area's current period (see `updateFocusProgress`, which owns the
/// meaning of "improved" and of the weeks; nothing new is decided here):
/// - the games of its [trainingMap] entry played at least
///   [gameEffectMinPlays] times since the period began are the ones judged;
/// - the period is judged at the first of: it is improved (those games get a
///   win), or [gameEffectJudgeWeeks] whole weeks have passed without
///   (a loss). A period that improves only after that was already judged and
///   is not counted again.
GameEffectBook updateGameEffects({
  required GameEffectBook book,
  required FocusProgress progress,
  required GameActivityLog activity,
  required DateTime today,
}) {
  var next = book;
  final todayDay = DateTime.utc(today.year, today.month, today.day);
  for (final p in progress.practices.values) {
    if (book.judgedStart[p.area] == p.startedOn) continue;
    final started = DateTime.tryParse(p.startedOn);
    if (started == null) continue;
    final weeks =
        todayDay
            .difference(DateTime.utc(started.year, started.month, started.day))
            .inDays ~/
        7;
    final win = p.isImproved;
    if (!win && weeks < gameEffectJudgeWeeks) continue;

    final plays = <String, int>{};
    for (final e in activity.byDay.entries) {
      if (e.key.compareTo(p.startedOn) < 0) continue;
      for (final a in e.value) {
        if (gamesFor(p.area).contains(a.slug)) {
          plays[a.slug] = (plays[a.slug] ?? 0) + 1;
        }
      }
    }
    for (final entry in plays.entries) {
      if (entry.value < gameEffectMinPlays) continue;
      final old = next.of(p.area, entry.key);
      next = next._set(
        p.area,
        entry.key,
        old.copyWith(
          plays: old.plays + entry.value,
          wins: old.wins + (win ? 1 : 0),
          losses: old.losses + (win ? 0 : 1),
        ),
      );
    }
    next = GameEffectBook(
      effects: next.effects,
      judgedStart: {...next.judgedStart, p.area: p.startedOn},
    );
  }
  return next;
}

/// Beta(a, b) sample as the ratio of two Gamma draws; a and b are whole
/// numbers of at least 1, so a Gamma is a sum of exponentials.
double _beta(math.Random rng, int a, int b) {
  double gamma(int k) {
    var sum = 0.0;
    for (var i = 0; i < k; i++) {
      sum -= math.log(1 - rng.nextDouble());
    }
    return sum;
  }

  final x = gamma(a), y = gamma(b);
  return x / (x + y);
}

/// Which of [candidates] (games for [area], best match first) to put in the
/// plan.
///
/// - No result yet for any game of the area: the first candidate, the
///   [trainingMap] order.
/// - Otherwise Thompson sampling: each candidate's chance of working is drawn
///   from Beta(1 + wins, 1 + losses) and the highest draw is chosen. A game
///   that worked is drawn high and chosen more; one that ran
///   [gameEffectJudgeWeeks] weeks without help is drawn low and chosen less;
///   one never judged has Beta(1, 1), so it still gets its turn now and then.
///
/// Each area has its own record, so what one area learns never moves another.
/// [rng] is passed in so the choice is repeatable (the planner seeds it from
/// the date).
String? chooseGame({
  required FocusArea area,
  required List<String> candidates,
  required GameEffectBook book,
  required math.Random rng,
}) {
  if (candidates.isEmpty) return null;
  if (candidates.length == 1 || book.noResults(area)) return candidates.first;
  String? best;
  var bestDraw = -1.0;
  for (final g in candidates) {
    final e = book.of(area, g);
    final draw = _beta(rng, 1 + e.wins, 1 + e.losses);
    if (draw > bestDraw) {
      bestDraw = draw;
      best = g;
    }
  }
  return best;
}
