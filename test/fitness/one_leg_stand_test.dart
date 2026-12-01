import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/fitness/one_leg_stand.dart';
import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

import 'fitness_sim.dart';

final ref = OneLegReference.measure(
  series(from: -4000, to: 0, load: (_, _) => 900),
)!;

/// Left foot up (right stands) between [up] and [down] ms; the lifted foot's
/// load comes from [liftedLoad].
int Function(int, FootSide) lift({
  int up = 2000,
  int down = 9000,
  int Function(int ms)? liftedLoad,
}) => (ms, f) {
  if (ms >= up && ms < down) {
    return f == FootSide.left ? (liftedLoad?.call(ms) ?? 20) : 1800;
  }
  return 900;
};

void main() {
  test('reference needs both feet', () {
    expect(
      OneLegReference.measure(
        series(from: -4000, to: 0, load: (_, _) => 900, feet: {FootSide.right}),
      ),
      isNull,
    );
    expect(
      OneLegReference.measure(series(from: -4000, to: 0, load: (_, _) => 50)),
      isNull,
    );
  });

  test('times from the lift to the foot coming down', () {
    final r = measureOneLegStand(
      ref,
      series(from: 0, to: 12000, load: lift()),
    )!;
    expect(r.seconds, closeTo(7.0, 0.1));
    expect(r.stance, FootSide.right);
    expect(r.end, OneLegEnd.landed);
  });

  test('right foot up means the left foot is the stance', () {
    final r = measureOneLegStand(
      ref,
      series(
        from: 0,
        to: 8000,
        load: (ms, f) =>
            ms >= 1000 && ms < 5000 ? (f == FootSide.right ? 20 : 1800) : 900,
      ),
    )!;
    expect(r.stance, FootSide.left);
    expect(r.seconds, closeTo(4.0, 0.1));
  });

  test('stops at the cap', () {
    final r = measureOneLegStand(
      ref,
      series(from: 0, to: 20000, load: lift(down: 19000)),
      config: const OneLegConfig(maxSeconds: 5),
    )!;
    expect(r.capped, isTrue);
    expect(r.seconds, 5.0);
  });

  test('a touch of the lifted foot between the lines does not end it', () {
    // The lifted foot wobbles up to ratio 0.33 (below the 0.45 put-down line).
    final r = measureOneLegStand(
      ref,
      series(
        from: 0,
        to: 12000,
        load: lift(liftedLoad: (ms) => (ms ~/ 20) % 2 == 0 ? 50 : 600),
      ),
    )!;
    expect(r.seconds, closeTo(7.0, 0.1));
    expect(r.end, OneLegEnd.landed);
  });

  test('a very short lift is not a stand', () {
    final r = measureOneLegStand(
      ref,
      series(from: 0, to: 6000, load: lift(up: 2000, down: 2100)),
    );
    expect(r, isNull);
  });

  test('nothing happens while standing on both feet', () {
    expect(
      measureOneLegStand(ref, series(from: 0, to: 6000, load: (_, _) => 900)),
      isNull,
    );
  });

  test('a lost link ends it at the last time both feet were heard', () {
    final readings = [
      ...series(from: 0, to: 5000, load: lift()),
      // Only the lifted foot keeps coming.
      ...series(from: 5000, to: 9000, load: lift(), feet: {FootSide.left}),
    ];
    final d = OneLegDetector(ref);
    for (final r in readings) {
      d.add(r);
    }
    d.tick(t0.add(const Duration(seconds: 9)));
    final r = d.result!;
    expect(r.end, OneLegEnd.dropout);
    expect(r.seconds, closeTo(3.0, 0.1));
  });

  test('tick alone ends a silent link', () {
    final d = OneLegDetector(ref);
    for (final r in series(from: 0, to: 5000, load: lift())) {
      d.add(r);
    }
    expect(d.lifting, isTrue);
    d.tick(t0.add(const Duration(seconds: 8)));
    expect(d.result?.end, OneLegEnd.dropout);
  });

  test('the support foot coming off ends it', () {
    final r = measureOneLegStand(
      ref,
      series(
        from: 0,
        to: 8000,
        load: (ms, f) {
          if (ms < 2000) return 900;
          if (ms < 5000) return f == FootSide.left ? 20 : 1800;
          return 20;
        },
      ),
    )!;
    expect(r.end, OneLegEnd.supportLost);
    expect(r.seconds, closeTo(3.0, 0.15));
  });

  test('one sole alone never starts', () {
    final r = measureOneLegStand(
      ref,
      series(from: 0, to: 12000, load: lift(), feet: {FootSide.left}),
    );
    expect(r, isNull);
  });

  test('config default cap is 60 s', () {
    expect(const OneLegConfig().maxSeconds, 60);
    final List<SoleReading> none = [];
    expect(measureOneLegStand(ref, none), isNull);
  });
}
