import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/fitness/march_steps.dart';
import 'package:silversole/shared/models/foot_side.dart';

import 'fitness_sim.dart';

/// One step a second per foot, the feet half a step apart.
int Function(int, FootSide) march({int noise = 0}) => (ms, f) {
  final s = ms + (f == FootSide.right ? 0 : 500);
  final base = s % 1000 < 500 ? 1500 : 100;
  return base + (noise == 0 ? 0 : (((ms ~/ 20) % 3) - 1) * noise);
};

void main() {
  test('counts the right foot only, about one a second', () {
    final n = countMarchSteps(
      series(from: 0, to: 125000, load: march()),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, inInclusiveRange(118, 120));
  });

  test('noise does not change the count', () {
    final n = countMarchSteps(
      series(from: 0, to: 125000, load: march(noise: 40)),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, inInclusiveRange(118, 120));
  });

  test('a single sole counts that foot', () {
    final n = countMarchSteps(
      series(from: 0, to: 125000, load: march(), feet: {FootSide.left}),
      foot: FootSide.left,
      start: t0,
    );
    expect(n, inInclusiveRange(118, 120));
  });

  test('a link drop costs about the steps in the gap, never adds', () {
    final n = countMarchSteps(
      series(from: 0, to: 125000, load: march(), gaps: [(40000, 45000)]),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, inInclusiveRange(110, 117));
  });

  test('standing still counts nothing', () {
    final n = countMarchSteps(
      series(from: 0, to: 30000, load: (ms, _) => 900 + (ms ~/ 20) % 5 * 3),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, 0);
  });

  test('steps after 2 minutes are not counted', () {
    final n = countMarchSteps(
      series(from: 0, to: 180000, load: march()),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, inInclusiveRange(118, 120));
  });

  test('the other foot alone gives nothing', () {
    final n = countMarchSteps(
      series(from: 0, to: 30000, load: march(), feet: {FootSide.left}),
      foot: FootSide.right,
      start: t0,
    );
    expect(n, 0);
  });
}
