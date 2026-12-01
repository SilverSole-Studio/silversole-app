import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/game_effect.dart';
import 'package:silversole/core/coach/training_map.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/missions/rule_planner.dart';
import 'package:silversole/core/utils/foot_check_rating.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// How often [chooseGame] picks each candidate over [n] seeded draws.
Map<String, int> _freq(
  FocusArea area,
  GameEffectBook book, {
  int n = 2000,
  int seed = 7,
}) {
  final rng = math.Random(seed);
  final counts = <String, int>{};
  for (var i = 0; i < n; i++) {
    final g = chooseGame(
      area: area,
      candidates: gamesFor(area),
      book: book,
      rng: rng,
    )!;
    counts[g] = (counts[g] ?? 0) + 1;
  }
  return counts;
}

GameEffectBook _book(FocusArea area, Map<String, GameEffect> m) =>
    GameEffectBook(effects: {area: m});

GameActivityLog _plays(Map<String, List<String>> byDay) => GameActivityLog({
  for (final e in byDay.entries)
    e.key: [
      for (final slug in e.value)
        GameActivity(
          slug: slug,
          seconds: 60,
          at: DateTime.parse('${e.key}T10:00:00'),
        ),
    ],
});

FocusProgress _progress(FocusArea area, String startedOn, {bool improved = false}) =>
    FocusProgress({
      area: FocusPractice(
        area: area,
        startedOn: startedOn,
        startedWeek: startedOn,
        status: improved ? FocusStatus.improved : FocusStatus.practicing,
        improvedWeek: improved ? '2026-11-23' : null,
      ),
    });

void main() {
  group('chooseGame', () {
    test('no results: always the training_map order', () {
      for (final area in FocusArea.values) {
        final counts = _freq(area, GameEffectBook.empty, n: 50);
        expect(counts.keys.single, gamesFor(area).first, reason: area.name);
      }
      // Only picks and plays recorded, no judged period yet: still the order.
      final book = _book(FocusArea.rhythm, {
        'bike': const GameEffect(picks: 9, plays: 5),
      });
      expect(_freq(FocusArea.rhythm, book, n: 50).keys.single, 'rhythm');
    });

    test('a candidate list of one is that one', () {
      expect(
        chooseGame(
          area: FocusArea.walkMore,
          candidates: const ['walkgroup'],
          book: _book(FocusArea.walkMore, {
            'walkgroup': const GameEffect(losses: 3),
          }),
          rng: math.Random(1),
        ),
        'walkgroup',
      );
    });

    test('a game that worked is picked more than before', () {
      // leftRight: canoe, fish, ski. Fish worked twice.
      final base = _freq(
        FocusArea.leftRight,
        _book(FocusArea.leftRight, {'canoe': const GameEffect(wins: 0, losses: 1)}),
      );
      final after = _freq(
        FocusArea.leftRight,
        _book(FocusArea.leftRight, {
          'canoe': const GameEffect(losses: 1),
          'fish': const GameEffect(wins: 2),
        }),
      );
      expect(after['fish']!, greaterThan(base['fish'] ?? 0));
      expect(after['fish']!, greaterThan(after['canoe'] ?? 0));
      expect(after['fish']!, greaterThan(after['ski'] ?? 0));
    });

    test('a game that did not help is picked less than before', () {
      final worked = _book(FocusArea.rhythm, {
        'rhythm': const GameEffect(wins: 1),
      });
      final failed = _book(FocusArea.rhythm, {
        'rhythm': const GameEffect(losses: 2),
      });
      final before = _freq(FocusArea.rhythm, worked);
      final after = _freq(FocusArea.rhythm, failed);
      expect(after['rhythm'] ?? 0, lessThan(before['rhythm']!));
      // ...and the other game takes over, while the first still comes up now and then.
      expect(after['bike']!, greaterThan(after['rhythm'] ?? 0));
    });

    test('an untried game still gets its turn beside one that worked', () {
      final counts = _freq(
        FocusArea.rhythm,
        _book(FocusArea.rhythm, {'rhythm': const GameEffect(wins: 1)}),
      );
      expect(counts['bike'] ?? 0, greaterThan(0));
      expect(counts['rhythm']!, greaterThan(counts['bike']!));
    });

    test('areas do not affect each other', () {
      // ski is in both leftRight and steadiness; a loss under leftRight only.
      final book = _book(FocusArea.leftRight, {
        'ski': const GameEffect(losses: 5),
      });
      expect(book.noResults(FocusArea.steadiness), isTrue);
      expect(_freq(FocusArea.steadiness, book, n: 50).keys.single, 'ski');
      expect(book.of(FocusArea.steadiness, 'ski'), const GameEffect());
    });

    test('the same seed gives the same choices', () {
      final book = _book(FocusArea.leftRight, {
        'fish': const GameEffect(wins: 1),
      });
      expect(_freq(FocusArea.leftRight, book), _freq(FocusArea.leftRight, book));
    });
  });

  group('updateGameEffects', () {
    final today = DateTime(2026, 12, 2);

    test('improved with enough plays: a win for that game only', () {
      final book = updateGameEffects(
        book: GameEffectBook.empty,
        progress: _progress(FocusArea.rhythm, '2026-11-16', improved: true),
        activity: _plays({
          '2026-11-18': ['rhythm'],
          '2026-11-20': ['rhythm', 'bike'],
        }),
        today: today,
      );
      expect(book.of(FocusArea.rhythm, 'rhythm').wins, 1);
      expect(book.of(FocusArea.rhythm, 'rhythm').plays, 2);
      expect(book.of(FocusArea.rhythm, 'bike'), const GameEffect()); // one round
      expect(book.of(FocusArea.leftRight, 'rhythm'), const GameEffect());
    });

    test('three weeks without improvement: a loss, counted once', () {
      final plays = _plays({
        '2026-11-10': ['canoe', 'canoe', 'canoe'],
      });
      final progress = _progress(FocusArea.leftRight, '2026-11-09');
      final once = updateGameEffects(
        book: GameEffectBook.empty,
        progress: progress,
        activity: plays,
        today: today,
      );
      expect(once.of(FocusArea.leftRight, 'canoe').losses, 1);
      final twice = updateGameEffects(
        book: once,
        progress: progress,
        activity: plays,
        today: today.add(const Duration(days: 7)),
      );
      expect(twice.of(FocusArea.leftRight, 'canoe').losses, 1);
    });

    test('too early, or not enough rounds: nothing is judged', () {
      final early = updateGameEffects(
        book: GameEffectBook.empty,
        progress: _progress(FocusArea.rhythm, '2026-11-25'),
        activity: _plays({'2026-11-26': ['rhythm', 'rhythm']}),
        today: today,
      );
      expect(early, same(early));
      expect(early.of(FocusArea.rhythm, 'rhythm').losses, 0);
      final few = updateGameEffects(
        book: GameEffectBook.empty,
        progress: _progress(FocusArea.rhythm, '2026-11-01'),
        activity: _plays({'2026-11-02': ['rhythm']}),
        today: today,
      );
      expect(few.of(FocusArea.rhythm, 'rhythm').losses, 0);
    });

    test('a period improving after it was judged is not counted again', () {
      final plays = _plays({'2026-11-02': ['rhythm', 'rhythm']});
      final judged = updateGameEffects(
        book: GameEffectBook.empty,
        progress: _progress(FocusArea.rhythm, '2026-11-01'),
        activity: plays,
        today: today,
      );
      expect(judged.of(FocusArea.rhythm, 'rhythm').losses, 1);
      final later = updateGameEffects(
        book: judged,
        progress: _progress(FocusArea.rhythm, '2026-11-01', improved: true),
        activity: plays,
        today: today,
      );
      expect(later.of(FocusArea.rhythm, 'rhythm').wins, 0);
    });

    test('the book survives encode and decode; garbage decodes to empty', () {
      final book = updateGameEffects(
        book: GameEffectBook.empty,
        progress: _progress(FocusArea.rhythm, '2026-11-16', improved: true),
        activity: _plays({'2026-11-18': ['rhythm', 'rhythm']}),
        today: today,
      ).withPick(FocusArea.rhythm, 'bike');
      final back = GameEffectBook.tryDecode(book.encode());
      expect(back.of(FocusArea.rhythm, 'rhythm'), book.of(FocusArea.rhythm, 'rhythm'));
      expect(back.of(FocusArea.rhythm, 'bike').picks, 1);
      expect(back.judgedStart, book.judgedStart);
      expect(GameEffectBook.tryDecode('nope').effects, isEmpty);
      expect(GameEffectBook.tryDecode(null).effects, isEmpty);
    });
  });

  group('planByRules with effects', () {
    WeekMobility slowWeek() => const WeekMobility(
      weekStart: '2026-10-26',
      wornDays: 5,
      values: {},
      metrics: {
        MobilityMetric.cadence: MetricScore(
          metric: MobilityMetric.cadence,
          value: 90,
          baseline: 100,
          score: -0.8,
          grade: MobilityGrade.d,
        ),
      },
      score: 0,
      grade: MobilityGrade.d,
    );
    final checked = FootCheckRecord(
      rating: FootCheckRating.good,
      takenAt: DateTime(2026, 11, 20, 8),
    );

    MissionPlan planOn(int day, GameEffectBook book) => planByRules(
      today: DateTime(2026, 12, day, 9),
      activity: const GameActivityLog(),
      lastFootCheck: DateTime(2026, 12, day).difference(DateTime(2026, 11, 20)).inDays < 3
          ? checked
          : FootCheckRecord(
              rating: FootCheckRating.good,
              takenAt: DateTime(2026, 12, day, 8),
            ),
      gaitHistory: const {},
      mobility: [slowWeek()],
      effects: book,
    );

    test('no results: the rhythm finding gets the first game, as before', () {
      for (var d = 1; d <= 20; d++) {
        final p = planOn(d, GameEffectBook.empty);
        final item = p.items.firstWhere((i) => i.focus == FocusArea.rhythm);
        expect(item.id, 'rhythm', reason: 'day $d');
        expect(item.proven, isFalse);
      }
    });

    test('after results the other game is chosen and marked as having worked', () {
      final book = _book(FocusArea.rhythm, {
        'rhythm': const GameEffect(losses: 3),
        'bike': const GameEffect(wins: 3),
      });
      var bike = 0;
      for (var d = 1; d <= 20; d++) {
        final p = planOn(d, book);
        final item = p.items.firstWhere((i) => i.focus == FocusArea.rhythm);
        if (item.id == 'bike') {
          bike++;
          expect(item.proven, isTrue);
        } else {
          expect(item.proven, isFalse);
        }
        // The same inputs give the same plan.
        expect(planOn(d, book), p);
      }
      expect(bike, greaterThan(14));
    });
  });
}
