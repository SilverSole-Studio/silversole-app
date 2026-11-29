import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/fitness/chair_stand.dart';
import 'package:silversole/shared/models/foot_side.dart';

import 'fitness_sim.dart';

ChairStandReference refFor({
  Set<FootSide> feet = const {FootSide.left, FootSide.right},
}) {
  final m = ChairStandReference.measure(
    sitting: series(from: -6000, to: -3000, load: (_, _) => 400, feet: feet),
    standing: series(from: -3000, to: 0, load: (_, _) => 1800, feet: feet),
  );
  expect(m.problem, isNull);
  return m.reference!;
}

void main() {
  group('reference', () {
    test('measures sit and stand per foot', () {
      final r = refFor();
      expect(r.stand[FootSide.left], closeTo(1800, 5));
      expect(r.sit[FootSide.right], closeTo(400, 5));
    });

    test('no readings is noData', () {
      final m = ChairStandReference.measure(sitting: [], standing: []);
      expect(m.problem, ChairStandProblem.noData);
      expect(m.reference, isNull);
    });

    test('sit and stand too close is refused', () {
      final m = ChairStandReference.measure(
        sitting: series(from: -6000, to: -3000, load: (_, _) => 1700),
        standing: series(from: -3000, to: 0, load: (_, _) => 1800),
      );
      expect(m.problem, ChairStandProblem.tooLittleChange);
    });

    test('a foot with no change is left out, the other one used', () {
      final sit = series(
        from: -6000,
        to: -3000,
        load: (_, f) => f == FootSide.left ? 1000 : 400,
      );
      final stand = series(
        from: -3000,
        to: 0,
        load: (_, f) => f == FootSide.left ? 1100 : 1800,
      );
      final m = ChairStandReference.measure(sitting: sit, standing: stand);
      expect(m.reference!.feet, {FootSide.right});
    });
  });

  group('counting', () {
    test('ten clean reps in 30 s', () {
      final r = countChairStands(
        refFor(),
        series(from: 0, to: 30000, load: (ms, _) => chairWave(ms)),
        start: t0,
      );
      expect(r.count, 10);
      expect(r.dropouts, 0);
    });

    test('works with one sole', () {
      final feet = {FootSide.right};
      final r = countChairStands(
        refFor(feet: feet),
        series(from: 0, to: 30000, load: (ms, _) => chairWave(ms), feet: feet),
        start: t0,
      );
      expect(r.count, 10);
    });

    test('readings after 30 s are not counted', () {
      final r = countChairStands(
        refFor(),
        series(from: 0, to: 45000, load: (ms, _) => chairWave(ms)),
        start: t0,
      );
      expect(r.count, 10);
    });

    test('jitter around the stand line counts once', () {
      // Sit, rise to the line (1440) and hover +-100 around it for 3 s.
      final r = countChairStands(
        refFor(),
        series(
          from: 0,
          to: 8000,
          load: (ms, _) {
            if (ms < 1000) return 400;
            if (ms < 2000) return 400 + (1440 - 400) * (ms - 1000) ~/ 1000;
            return 1440 + (((ms ~/ 20) % 2 == 0) ? 100 : -100);
          },
        ),
        start: t0,
      );
      expect(r.count, 1);
    });

    test('noise while standing and sitting adds nothing', () {
      final r = countChairStands(
        refFor(),
        series(
          from: 0,
          to: 30000,
          load: (ms, _) => chairWave(ms) + (((ms ~/ 20) % 3) - 1) * 120,
        ),
        start: t0,
      );
      expect(r.count, 10);
    });

    test('a drop-out while standing keeps the count', () {
      final r = countChairStands(
        refFor(),
        series(
          from: 0,
          to: 30000,
          load: (ms, _) => chairWave(ms),
          gaps: [(4600, 7000)],
        ),
        start: t0,
      );
      expect(r.count, 10);
      expect(r.dropouts, 1);
    });

    test('a drop-out over a rise loses that rep, never adds one', () {
      final r = countChairStands(
        refFor(),
        series(
          from: 0,
          to: 30000,
          load: (ms, _) => chairWave(ms),
          gaps: [(3900, 5900)],
        ),
        start: t0,
      );
      expect(r.count, 9);
      expect(r.dropouts, 1);
    });

    test('standing still the whole time counts nothing', () {
      final r = countChairStands(
        refFor(),
        series(from: 0, to: 30000, load: (_, _) => 1800),
        start: t0,
      );
      expect(r.count, 0);
    });

    test('one sole dropping out mid-test does not shift the scale', () {
      final both = series(from: 0, to: 15000, load: (ms, _) => chairWave(ms));
      final oneFoot = series(
        from: 15000,
        to: 30000,
        load: (ms, _) => chairWave(ms),
        feet: {FootSide.right},
      );
      final r = countChairStands(refFor(), [...both, ...oneFoot], start: t0);
      expect(r.count, 10);
    });
  });
}
