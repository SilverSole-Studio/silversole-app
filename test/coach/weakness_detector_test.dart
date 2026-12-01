import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

import 'coach_test_support.dart';

void main() {
  final today = DateTime(2026, 11, 29, 10);
  const d = MobilityGrade.d, e = MobilityGrade.e, c = MobilityGrade.c;

  List<FocusFinding> detect(
    List<WeekMobility> weeks, {
    FootCheckRecord? foot,
  }) => detectWeaknesses(weeks: weeks, footCheck: foot, today: today);

  List<FocusArea> areas(List<FocusFinding> f) => [for (final x in f) x.area];

  group('weekly measures', () {
    test('no weeks, no graded week, or nothing low gives an empty list', () {
      expect(detect(const []), isEmpty);
      expect(
        detect([
          week(0, grade: null, metrics: {MobilityMetric.cadence: e}),
        ]),
        isEmpty,
      );
      expect(
        detect([
          week(0, metrics: {MobilityMetric.cadence: c}),
        ]),
        isEmpty,
      );
    });

    test('each measure maps to its area, and D and E both count', () {
      final cases = {
        MobilityMetric.dailySteps: FocusArea.walkMore,
        MobilityMetric.cadence: FocusArea.rhythm,
        MobilityMetric.strideVariation: FocusArea.rhythm,
        MobilityMetric.symmetry: FocusArea.leftRight,
        MobilityMetric.doubleSupport: FocusArea.steadiness,
      };
      for (final entry in cases.entries) {
        for (final g in [d, e]) {
          final found = detect([
            week(1, metrics: {entry.key: g}),
          ]);
          expect(areas(found), [entry.value], reason: '${entry.key} $g');
          expect(found.single.metric, entry.key);
          expect(found.single.grade, g);
        }
      }
    });

    test('A, B and C never count', () {
      for (final g in [MobilityGrade.a, MobilityGrade.b, c]) {
        expect(
          detect([
            week(1, metrics: {MobilityMetric.symmetry: g}),
          ]),
          isEmpty,
        );
      }
    });

    test(
      'only the latest graded week is read; an ungraded newer one is skipped',
      () {
        expect(
          detect([
            week(0, metrics: {MobilityMetric.symmetry: d}),
            week(1, metrics: {MobilityMetric.symmetry: c}),
          ]),
          isEmpty,
        );
        expect(
          areas(
            detect([
              week(0, metrics: {MobilityMetric.symmetry: d}),
              week(1, grade: null, metrics: {MobilityMetric.symmetry: c}),
            ]),
          ),
          [FocusArea.leftRight],
        );
      },
    );

    test('rhythm has two measures: the lower score stands for it', () {
      final found = detect([
        week(
          1,
          metrics: {
            MobilityMetric.cadence: d,
            MobilityMetric.strideVariation: d,
          },
          scores: {
            MobilityMetric.cadence: -0.6,
            MobilityMetric.strideVariation: -1.4,
          },
        ),
      ]);
      expect(found, hasLength(1));
      expect(found.single.metric, MobilityMetric.strideVariation);
      expect(found.single.score, -1.4);
    });

    test('weeksLow counts graded weeks in a row, and a gap ends the run', () {
      final run = detect([
        week(0, metrics: {MobilityMetric.symmetry: c}),
        week(1, metrics: {MobilityMetric.symmetry: d}),
        week(2, metrics: {MobilityMetric.symmetry: d}),
        week(3, metrics: {MobilityMetric.symmetry: d}),
      ]);
      expect(run.single.weeksLow, 3);
      final gap = detect([
        week(1, metrics: {MobilityMetric.symmetry: d}),
        week(3, metrics: {MobilityMetric.symmetry: d}),
      ]);
      expect(gap.single.weeksLow, 1);
      // An ungraded week in between breaks the run too.
      final ungraded = detect([
        week(1, metrics: {MobilityMetric.symmetry: d}),
        week(2, grade: null, metrics: {MobilityMetric.symmetry: d}),
        week(3, metrics: {MobilityMetric.symmetry: d}),
      ]);
      expect(ungraded.single.weeksLow, 1);
    });

    test(
      'E, or D for two weeks, comes before a single D with a lower score',
      () {
        final found = detect([
          week(
            1,
            metrics: {MobilityMetric.dailySteps: c, MobilityMetric.symmetry: d},
          ),
          week(
            2,
            metrics: {
              MobilityMetric.dailySteps: e,
              MobilityMetric.symmetry: d,
              MobilityMetric.doubleSupport: c,
              MobilityMetric.cadence: d,
            },
            scores: {
              MobilityMetric.dailySteps: -0.5,
              MobilityMetric.symmetry: -0.5,
              MobilityMetric.cadence: -1.8,
            },
          ),
        ]);
        // walkMore: E. leftRight: D two weeks running. rhythm: one D with the
        // lowest score, but not persistent, so it is last.
        expect(areas(found), [
          FocusArea.walkMore,
          FocusArea.leftRight,
          FocusArea.rhythm,
        ]);
        expect(found[0].isPersistent, isTrue);
        expect(found[1].weeksLow, 2);
        expect(found[2].isPersistent, isFalse);
      },
    );

    test('among equals the lower score goes first, then the area order', () {
      final found = detect([
        week(
          1,
          metrics: {
            MobilityMetric.symmetry: d,
            MobilityMetric.doubleSupport: d,
            MobilityMetric.dailySteps: d,
          },
          scores: {
            MobilityMetric.symmetry: -0.9,
            MobilityMetric.doubleSupport: -0.9,
            MobilityMetric.dailySteps: -0.5,
          },
        ),
      ]);
      expect(areas(found), [
        FocusArea.leftRight,
        FocusArea.steadiness,
        FocusArea.walkMore,
      ]);
    });
  });

  group('foot check', () {
    test(
      'rear-heavy counts: 0.30 is the edge of the band, 0.29 is over it',
      () {
        final found = detect(const [], foot: footCheck(0.29, today));
        expect(areas(found), [FocusArea.rearfootHeavy]);
        expect(detect(const [], foot: footCheck(0.30, today)), isEmpty);
      },
    );

    test(
      'balanced, forefoot-heavy and records without shares do not count',
      () {
        expect(detect(const [], foot: footCheck(0.40, today)), isEmpty);
        expect(detect(const [], foot: footCheck(0.70, today)), isEmpty);
        expect(detect(const [], foot: footCheck(null, today)), isEmpty);
      },
    );

    test('29 days old counts, 30 days old does not', () {
      expect(
        detect(const [], foot: footCheck(0.2, today, daysAgo: 29)),
        hasLength(1),
      );
      expect(
        detect(const [], foot: footCheck(0.2, today, daysAgo: 30)),
        isEmpty,
      );
      // A phone clock that was ahead when it was taken.
      expect(
        detect(const [], foot: footCheck(0.2, today, daysAgo: -1)),
        isEmpty,
      );
    });

    test('a missing inner share does not stop the fore-aft reading', () {
      expect(
        detect(const [], foot: footCheck(0.2, today, medial: null)),
        hasLength(1),
      );
    });

    test('it goes after weekly findings that have a score', () {
      final found = detect([
        week(1, metrics: {MobilityMetric.doubleSupport: d}),
      ], foot: footCheck(0.2, today));
      expect(areas(found), [FocusArea.steadiness, FocusArea.rearfootHeavy]);
      expect(found.last.metric, isNull);
      expect(found.last.score, isNull);
    });

    test('a persistent weekly finding still comes before it', () {
      final found = detect([
        week(1, metrics: {MobilityMetric.symmetry: e}),
      ], foot: footCheck(0.2, today));
      expect(areas(found), [FocusArea.leftRight, FocusArea.rearfootHeavy]);
    });
  });

  test('the same inputs give the same list', () {
    final weeks = [
      week(1, metrics: {MobilityMetric.cadence: d, MobilityMetric.symmetry: d}),
    ];
    final a = detect(weeks, foot: footCheck(0.2, today));
    final b = detect(weeks, foot: footCheck(0.2, today));
    expect(areas(a), areas(b));
  });
}
