import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/focus_progress_store.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

import 'coach_test_support.dart';

void main() {
  const d = MobilityGrade.d, e = MobilityGrade.e, c = MobilityGrade.c;
  const sym = MobilityMetric.symmetry;
  // Week n starts on monday(n); pick a "today" that lies in week `n`.
  DateTime inWeek(int n, [int plus = 2]) =>
      DateTime(2026, 9, 7 + 7 * n + plus, 10);

  FocusProgress step(
    FocusProgress current,
    List<WeekMobility> weeks, {
    FootCheckRecord? foot,
    required DateTime today,
  }) => updateFocusProgress(
    current: current,
    findings: detectWeaknesses(weeks: weeks, footCheck: foot, today: today),
    weeks: weeks,
    footCheck: foot,
    today: today,
  );

  test('nothing found, nothing recorded', () {
    final p = step(FocusProgress.empty, [
      week(0, metrics: {sym: c}),
    ], today: inWeek(0));
    expect(p.practices, isEmpty);
  });

  test('a finding opens a practice period with the week and the score', () {
    final p = step(FocusProgress.empty, [
      week(2, metrics: {sym: d}, scores: {sym: -1.2}),
    ], today: inWeek(3));
    final practice = p.of(FocusArea.leftRight)!;
    expect(practice.status, FocusStatus.practicing);
    expect(practice.startedWeek, monday(2));
    expect(practice.startedOn, '2026-09-30');
    expect(practice.startScore, -1.2);
    expect(p.active, [practice]);
    expect(p.improved, isEmpty);
  });

  test('running again on the same week keeps the original start', () {
    final weeks = [
      week(2, metrics: {sym: d}, scores: {sym: -1.2}),
    ];
    final first = step(FocusProgress.empty, weeks, today: inWeek(3));
    final again = step(first, weeks, today: inWeek(3, 4));
    expect(again.of(FocusArea.leftRight)!.startedOn, '2026-09-30');
    expect(again.of(FocusArea.leftRight)!.startScore, -1.2);
  });

  test(
    'C or better in a later graded week marks it improved, with that week',
    () {
      var p = step(FocusProgress.empty, [
        week(2, metrics: {sym: d}),
      ], today: inWeek(3));
      // Still D a week later: not improved.
      p = step(p, [
        week(2, metrics: {sym: d}),
        week(3, metrics: {sym: e}),
      ], today: inWeek(4));
      expect(p.of(FocusArea.leftRight)!.status, FocusStatus.practicing);
      // C two weeks on.
      p = step(p, [
        week(2, metrics: {sym: d}),
        week(3, metrics: {sym: e}),
        week(4, metrics: {sym: c}),
        week(5, metrics: {sym: d}),
      ], today: inWeek(6));
      // The week-5 D opens nothing while week 4 is the improvement... but the
      // finding is then new: a fresh period starts after the improved one.
      final practice = p.of(FocusArea.leftRight)!;
      expect(practice.startedWeek, monday(5));
      expect(practice.status, FocusStatus.practicing);
    },
  );

  test('improved is kept until the area is found again', () {
    var p = step(FocusProgress.empty, [
      week(2, metrics: {sym: d}),
    ], today: inWeek(3));
    p = step(p, [
      week(2, metrics: {sym: d}),
      week(3, metrics: {sym: MobilityGrade.b}),
    ], today: inWeek(4));
    final improved = p.of(FocusArea.leftRight)!;
    expect(improved.status, FocusStatus.improved);
    expect(improved.improvedWeek, monday(3));
    expect(p.improved, [improved]);
    expect(p.active, isEmpty);
    // Later weeks do not undo it.
    p = step(p, [
      week(3, metrics: {sym: MobilityGrade.b}),
      week(4, metrics: {sym: c}),
    ], today: inWeek(5));
    expect(p.of(FocusArea.leftRight)!.improvedWeek, monday(3));
  });

  test('a measure missing in a later week is skipped, not read as better', () {
    var p = step(FocusProgress.empty, [
      week(2, metrics: {sym: d}),
    ], today: inWeek(3));
    p = step(p, [
      week(2, metrics: {sym: d}),
      week(3, metrics: {MobilityMetric.cadence: c}),
    ], today: inWeek(4));
    expect(p.of(FocusArea.leftRight)!.status, FocusStatus.practicing);
  });

  test('rhythm needs both of its measures back to C', () {
    const cad = MobilityMetric.cadence, cv = MobilityMetric.strideVariation;
    var p = step(FocusProgress.empty, [
      week(2, metrics: {cad: d, cv: c}),
    ], today: inWeek(3));
    expect(p.of(FocusArea.rhythm), isNotNull);
    p = step(p, [
      week(2, metrics: {cad: d, cv: c}),
      week(3, metrics: {cad: c, cv: d}),
    ], today: inWeek(4));
    // Week 3: cadence fine, stride variation D: it is still found (and the
    // practice stays the one that began in week 2).
    expect(p.of(FocusArea.rhythm)!.startedWeek, monday(2));
    expect(p.of(FocusArea.rhythm)!.status, FocusStatus.practicing);
    p = step(p, [
      week(2, metrics: {cad: d, cv: c}),
      week(3, metrics: {cad: c, cv: d}),
      week(4, metrics: {cad: c, cv: c}),
    ], today: inWeek(5));
    expect(p.of(FocusArea.rhythm)!.status, FocusStatus.improved);
    expect(p.of(FocusArea.rhythm)!.improvedWeek, monday(4));
  });

  test('eight weeks without improving marks it persisting', () {
    List<WeekMobility> run(int lastWeek) => [
      for (var n = 2; n <= lastWeek; n++) week(n, metrics: {sym: d}),
    ];
    var p = step(FocusProgress.empty, run(2), today: inWeek(2));
    p = step(p, run(9), today: inWeek(9));
    expect(p.of(FocusArea.leftRight)!.status, FocusStatus.practicing);
    p = step(p, run(10), today: inWeek(10));
    expect(p.of(FocusArea.leftRight)!.status, FocusStatus.persisting);
    expect(p.active, hasLength(1));
    // And it can still improve afterwards.
    p = step(p, [
      ...run(10),
      week(11, metrics: {sym: c}),
    ], today: inWeek(11));
    expect(p.of(FocusArea.leftRight)!.status, FocusStatus.improved);
  });

  group('rear-heavy foot check', () {
    final day = DateTime(2026, 11, 2, 10);

    test('opens a period; a later balanced check closes it', () {
      var p = step(
        FocusProgress.empty,
        const [],
        foot: footCheck(0.2, day),
        today: day,
      );
      final start = p.of(FocusArea.rearfootHeavy)!;
      expect(start.startedOn, '2026-11-02');
      expect(start.startScore, isNull);
      // Another rear-heavy check a week later: still practising.
      final later = DateTime(2026, 11, 9, 10);
      p = step(p, const [], foot: footCheck(0.2, later), today: later);
      expect(p.of(FocusArea.rearfootHeavy)!.status, FocusStatus.practicing);
      // The same day's balanced check does not count; a later day does.
      p = step(p, const [], foot: footCheck(0.4, day), today: later);
      expect(p.of(FocusArea.rearfootHeavy)!.status, FocusStatus.practicing);
      p = step(p, const [], foot: footCheck(0.4, later), today: later);
      expect(p.of(FocusArea.rearfootHeavy)!.status, FocusStatus.improved);
      expect(p.of(FocusArea.rearfootHeavy)!.improvedWeek, '2026-11-09');
    });

    test('eight weeks on with no better check marks it persisting', () {
      var p = step(
        FocusProgress.empty,
        const [],
        foot: footCheck(0.2, day),
        today: day,
      );
      final later = DateTime(2026, 12, 28, 10);
      p = step(p, const [], foot: footCheck(0.2, later), today: later);
      expect(p.of(FocusArea.rearfootHeavy)!.status, FocusStatus.persisting);
    });
  });

  group('saving', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('encode and decode give the same practices', () {
      final p = step(
        FocusProgress.empty,
        [
          week(2, metrics: {sym: d}, scores: {sym: -1.2}),
        ],
        foot: footCheck(0.2, inWeek(3)),
        today: inWeek(3),
      );
      final back = FocusProgress.tryDecode(p.encode());
      expect(back.practices.keys, p.practices.keys);
      for (final area in p.practices.keys) {
        final a = p.of(area)!, b = back.of(area)!;
        expect(b.startedOn, a.startedOn);
        expect(b.startedWeek, a.startedWeek);
        expect(b.startScore, a.startScore);
        expect(b.status, a.status);
        expect(b.improvedWeek, a.improvedWeek);
      }
    });

    test(
      'anything that is not ours decodes to empty, and bad items are dropped',
      () {
        for (final raw in [null, '', 'nope', '[]', '{"items": 3}']) {
          expect(
            FocusProgress.tryDecode(raw).practices,
            isEmpty,
            reason: '$raw',
          );
        }
        final mixed = FocusProgress.tryDecode(
          '{"v":1,"items":[{"area":"zzz","status":"practicing",'
          '"started_on":"2026-09-01","started_week":"2026-08-31"},'
          '{"area":"steadiness","status":"practicing",'
          '"started_on":"2026-09-01","started_week":"2026-08-31"}]}',
        );
        expect(mixed.practices.keys, [FocusArea.steadiness]);
      },
    );

    test('refresh reads the saved record, moves it on and saves it', () async {
      expect((await loadFocusProgress()).practices, isEmpty);
      await refreshFocusProgress(
        weeks: [
          week(2, metrics: {sym: d}),
        ],
        footCheck: null,
        today: inWeek(3),
      );
      expect(
        (await loadFocusProgress()).of(FocusArea.leftRight)!.status,
        FocusStatus.practicing,
      );
      await refreshFocusProgress(
        weeks: [
          week(2, metrics: {sym: d}),
          week(3, metrics: {sym: c}),
        ],
        footCheck: null,
        today: inWeek(4),
      );
      expect(
        (await loadFocusProgress()).of(FocusArea.leftRight)!.status,
        FocusStatus.improved,
      );
    });
  });
}
