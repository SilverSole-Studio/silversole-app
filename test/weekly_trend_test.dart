import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_trend.dart';

import 'helpers/gait_weeks.dart';

TrendCard _card(List<TrendCard> cards, TrendMetric m) =>
    cards.firstWhere((c) => c.metric == m);

void main() {
  group('weeklyTrends', () {
    test('one point per week, oldest first, in display units', () {
      // Four finished weeks; today is the Sunday of week 3 (which is still
      // running, and today itself is left out of the figures).
      final cards = weeklyTrends(
        gaitUsual(4),
        today: gaitSundayOf(3),
        weeks: 4,
      );
      expect(cards.map((c) => c.metric), TrendMetric.values);
      final steps = _card(cards, TrendMetric.dailySteps);
      expect(steps.values, [3000, 3000, 3000, 3000]);
      expect(steps.weekStarts.first, gaitDateKey(gaitWeeksMonday));
      // Ratios are shown as percent.
      final sym = _card(cards, TrendMetric.symmetry);
      expect(sym.values.first, closeTo(95, 0.5));
      final cv = _card(cards, TrendMetric.strideVariation);
      expect(cv.values.first, closeTo(3, 0.5));
      // Walking minutes: 3000 steps at 100 per minute.
      expect(_card(cards, TrendMetric.walkingMinutes).values.first, 30);
    });

    test('the week still running is the open last point', () {
      final cards = weeklyTrends(
        gaitUsual(4),
        today: gaitSundayOf(3),
        weeks: 4,
      );
      expect(_card(cards, TrendMetric.dailySteps).openLast, isTrue);
      // A week later the same four weeks are all finished.
      final later = weeklyTrends(
        gaitUsual(4),
        today: gaitSundayOf(3).add(const Duration(days: 2)),
        weeks: 4,
      );
      expect(_card(later, TrendMetric.dailySteps).openLast, isFalse);
    });

    test('4 weeks and 12 weeks only change how far back the line goes', () {
      final history = gaitUsual(10);
      final today = gaitSundayOf(9);
      final four = weeklyTrends(history, today: today, weeks: 4);
      final twelve = weeklyTrends(history, today: today, weeks: 12);
      for (final m in TrendMetric.values) {
        expect(_card(four, m).values.length, 4, reason: '$m');
        expect(_card(twelve, m).values.length, 10, reason: '$m');
      }
      expect(
        _card(twelve, TrendMetric.cadence).values.last,
        _card(four, TrendMetric.cadence).values.last,
      );
    });

    test(
      'the grey band is the median of earlier weeks, one step each side',
      () {
        final cards = weeklyTrends(
          {...gaitUsual(4), ...gaitWeek(4, steps: 3900)},
          today: gaitSundayOf(4).add(const Duration(days: 1)),
          weeks: 12,
        );
        final steps = _card(cards, TrendMetric.dailySteps);
        expect(steps.usual, 3000);
        // 20% of the usual.
        expect(steps.halfBand, 600);
        expect(steps.latest, 3900);
        expect(steps.state, TrendState.better);
      },
    );

    test(
      'status words: better, same, worse follow the mobility thresholds',
      () {
        final today = gaitSundayOf(3).add(const Duration(days: 1));
        TrendState steps(int s) => _card(
          weeklyTrends(
            {...gaitUsual(3), ...gaitWeek(3, steps: s)},
            today: today,
            weeks: 4,
          ),
          TrendMetric.dailySteps,
        ).state;
        expect(steps(3900), TrendState.better);
        expect(steps(3000), TrendState.same);
        expect(steps(2100), TrendState.worse);
      },
    );

    test('lower is better for variation and double support', () {
      final today = gaitSundayOf(3).add(const Duration(days: 1));
      final steadier = weeklyTrends(
        {...gaitUsual(3), ...gaitWeek(3, cv: 0.02, doubleSupport: 0.21)},
        today: today,
        weeks: 4,
      );
      expect(
        _card(steadier, TrendMetric.strideVariation).state,
        TrendState.better,
      );
      expect(
        _card(steadier, TrendMetric.doubleSupport).state,
        TrendState.better,
      );
      final unsteadier = weeklyTrends(
        {...gaitUsual(3), ...gaitWeek(3, cv: 0.05, doubleSupport: 0.30)},
        today: today,
        weeks: 4,
      );
      expect(
        _card(unsteadier, TrendMetric.strideVariation).state,
        TrendState.worse,
      );
      expect(
        _card(unsteadier, TrendMetric.doubleSupport).state,
        TrendState.worse,
      );
    });

    test('walking minutes get a state too, with their own step', () {
      final today = gaitSundayOf(3).add(const Duration(days: 1));
      // Same steps at a slower cadence: more minutes walking.
      final cards = weeklyTrends(
        {...gaitUsual(3), ...gaitWeek(3, cadence: 70)},
        today: today,
        weeks: 4,
      );
      final minutes = _card(cards, TrendMetric.walkingMinutes);
      expect(minutes.state, TrendState.better);
      expect(minutes.usual, closeTo(30, 0.01));
    });

    test('too few earlier weeks: a line but no band, status pending', () {
      final cards = weeklyTrends(
        gaitUsual(2),
        today: gaitSundayOf(1).add(const Duration(days: 1)),
        weeks: 4,
      );
      final steps = _card(cards, TrendMetric.dailySteps);
      expect(steps.values.length, 2);
      expect(steps.hasLine, isTrue);
      expect(steps.usual, isNull);
      expect(steps.state, TrendState.pending);
    });

    test('a week with fewer than three worn days has no status word', () {
      final cards = weeklyTrends(
        {...gaitUsual(3), ...gaitWeek(3, days: 2, steps: 3900)},
        today: gaitSundayOf(3).add(const Duration(days: 1)),
        weeks: 4,
      );
      expect(_card(cards, TrendMetric.dailySteps).state, TrendState.pending);
    });

    test('one sole: no left-right balance line at all', () {
      final cards = weeklyTrends(
        {for (var w = 0; w < 4; w++) ...gaitWeek(w, twoSoles: false)},
        today: gaitSundayOf(3).add(const Duration(days: 1)),
        weeks: 4,
      );
      expect(_card(cards, TrendMetric.symmetry).values, isEmpty);
      expect(_card(cards, TrendMetric.symmetry).latest, isNull);
      // Today is the Monday of week 4: the window is weeks 1 to 4, week 4 empty.
      expect(_card(cards, TrendMetric.dailySteps).values.length, 3);
    });

    test('empty history draws nothing', () {
      final cards = weeklyTrends(
        const <String, DailyGait>{},
        today: gaitSundayOf(3),
        weeks: 12,
      );
      expect(cards.length, 6);
      for (final c in cards) {
        expect(c.values, isEmpty);
        expect(c.hasLine, isFalse);
        expect(c.state, TrendState.pending);
      }
    });
  });
}
