import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/fitness/fitness_demo.dart';
import 'package:silversole/core/fitness/fitness_runner.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

import 'fitness_sim.dart';

/// Runs a whole test on a fake clock with the demo motion, pressing the
/// buttons a person would.
FitnessRunner runDemo(
  FitnessTest test, {
  Set<FootSide> feet = const {FootSide.left, FootSide.right},
  Set<FootSide> guessed = const {},
}) {
  var t = t0;
  final r = FitnessRunner(
    test: test,
    feet: feet,
    guessedFeet: guessed,
    now: () => t,
  );
  r.start();
  var guard = 0;
  while (r.phase != FitnessPhase.result && r.phase != FitnessPhase.failed) {
    t = t.add(const Duration(milliseconds: 20));
    for (final f in feet) {
      r.feed(SoleReading(at: t, foot: f, pressure: FitnessDemo.pressure(r, f)));
    }
    if (t.millisecondsSinceEpoch % 100 == 0) r.tick();
    if (r.phase == FitnessPhase.sitBack) r.confirmReady();
    if (r.phase == FitnessPhase.between) r.nextFoot();
    if (++guard > 20000) fail('did not finish, stuck in ${r.phase}');
  }
  return r;
}

void main() {
  test('chair stand: whole flow gives the demo\'s ten reps', () {
    final r = runDemo(FitnessTest.chairStand);
    expect(r.phase, FitnessPhase.result);
    expect(r.outcome!.value, inInclusiveRange(9, 10));
    expect(r.outcome!.foot, MeasuredFoot.both);
    expect(r.outcome!.singleSole, isFalse);
  });

  test('chair stand with one sole says so', () {
    final r = runDemo(FitnessTest.chairStand, feet: {FootSide.left});
    expect(r.outcome!.singleSole, isTrue);
    expect(r.outcome!.foot, MeasuredFoot.left);
    expect(r.outcome!.value, inInclusiveRange(9, 10));
  });

  test('a sole with a guessed side is recorded as unknown', () {
    final r = runDemo(
      FitnessTest.chairStand,
      feet: {FootSide.right},
      guessed: {FootSide.right},
    );
    expect(r.outcome!.foot, MeasuredFoot.unknown);
  });

  test('chair stand fails with no data in the hold', () {
    var t = t0;
    final r = FitnessRunner(
      test: FitnessTest.chairStand,
      feet: {FootSide.left},
      now: () => t,
    )..start();
    while (r.phase != FitnessPhase.failed) {
      t = t.add(const Duration(milliseconds: 100));
      r.tick();
      if (t.difference(t0).inSeconds > 30) fail('stuck in ${r.phase}');
    }
    expect(r.failure, FitnessFailure.noData);
  });

  test('march: counts the right foot, about 120', () {
    final r = runDemo(FitnessTest.march);
    expect(r.outcome!.value, inInclusiveRange(117, 121));
    expect(r.outcome!.foot, MeasuredFoot.right);
  });

  test('march with only the left sole counts it and says so', () {
    final r = runDemo(FitnessTest.march, feet: {FootSide.left});
    expect(r.outcome!.singleSole, isTrue);
    expect(r.outcome!.foot, MeasuredFoot.left);
    expect(r.outcome!.value, inInclusiveRange(117, 121));
  });

  test('one-leg: each foot once, the better one counts', () {
    final r = runDemo(FitnessTest.oneLegStand);
    final o = r.outcome!;
    expect(o.legSeconds.keys, containsAll(FootSide.values));
    expect(o.value, closeTo(6.0, 0.3));
    expect(o.capped, isFalse);
  });

  test('one-leg: skipping both feet fails', () {
    var t = t0;
    final r = FitnessRunner(
      test: FitnessTest.oneLegStand,
      feet: {FootSide.left, FootSide.right},
      now: () => t,
    )..start();
    var guard = 0;
    while (r.phase != FitnessPhase.failed) {
      t = t.add(const Duration(milliseconds: 20));
      for (final f in FootSide.values) {
        r.feed(SoleReading(at: t, foot: f, pressure: [300, 300, 300]));
      }
      r.tick();
      if (r.phase == FitnessPhase.waitLift) r.skipFoot();
      if (r.phase == FitnessPhase.between) r.nextFoot();
      if (++guard > 5000) fail('stuck in ${r.phase}');
    }
    expect(r.failure, FitnessFailure.noLift);
  });
}
