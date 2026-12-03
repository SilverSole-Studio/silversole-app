import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/ble/sole_calibration.dart';

/// 50 samples a second, like the soles.
const _dt = 20;

void main() {
  group('StandCalibCollector (一分鐘站好＝校正)', () {
    void stand(
      StandCalibCollector c,
      String key, {
      required int from,
      required int to,
      required double Function(int t) pitch,
      required int load,
    }) {
      for (var t = from; t < to; t += _dt) {
        c.add(
          key,
          t,
          pitch: pitch(t),
          pressure: [load ~/ 3, load ~/ 3, load ~/ 3],
        );
      }
    }

    test('a steady minute gives the web record: mean angle, load ÷ 0.5', () {
      final c = StandCalibCollector();
      stand(c, 'L', from: 0, to: 60000, pitch: (_) => 4, load: 900);
      stand(c, 'R', from: 0, to: 60000, pitch: (_) => -2, load: 900);
      final r = c.result(60000, sideOf: (k) => k == 'L' ? 'left' : 'right');
      expect(r.fail, isNull);
      expect(r.calibs.keys, unorderedEquals(['L', 'R']));
      expect(r.calibs['L']!.base, closeTo(4, 1e-9));
      expect(r.calibs['L']!.ref, closeTo(1800, 1e-9));
      expect(r.calibs['L']!.axis, 'pitch');
      expect(r.calibs['L']!.at, 60000);
    });

    test(
      'moving early in the minute is fine: the last steady stretch counts',
      () {
        final c = StandCalibCollector();
        // Rocking ±10° for the first 40 s, then still.
        stand(
          c,
          'L',
          from: 0,
          to: 60000,
          pitch: (t) => t < 40000
              ? (t ~/ 1000).isEven
                    ? 10
                    : -10
              : 3,
          load: 900,
        );
        final r = c.result(60000);
        expect(r.fail, isNull);
        expect(r.calibs['L']!.base, closeTo(3, 1e-9));
      },
    );

    test('rocking the whole minute: not calibrated, said why', () {
      final c = StandCalibCollector();
      stand(
        c,
        'L',
        from: 0,
        to: 60000,
        pitch: (t) => (t ~/ 1000).isEven ? 10 : -10,
        load: 900,
      );
      final r = c.result(60000);
      expect(r.calibs, isEmpty);
      expect(r.fail, StandCalibFail.shaky);
    });

    test('weight clearly on one foot: not calibrated', () {
      final c = StandCalibCollector();
      stand(c, 'L', from: 0, to: 60000, pitch: (_) => 0, load: 1500);
      stand(c, 'R', from: 0, to: 60000, pitch: (_) => 0, load: 450);
      final r = c.result(60000, sideOf: (k) => k == 'L' ? 'left' : 'right');
      expect(r.calibs, isEmpty);
      expect(r.fail, StandCalibFail.offset);
    });

    test('nothing sent: none', () {
      expect(StandCalibCollector().result(0).fail, StandCalibFail.none);
    });

    test('too light to be worn keeps the angle only', () {
      final c = StandCalibCollector();
      stand(c, 'L', from: 0, to: 20000, pitch: (_) => 5, load: 60);
      final r = c.result(20000);
      expect(r.calibs['L']!.base, closeTo(5, 1e-9));
      expect(r.calibs['L']!.ref, isNull);
    });
  });

  group('SoleDriftWatch (讀數怪才叫)', () {
    const calib = SoleCalib(at: 0, axis: 'pitch', base: 2, ref: 1800);

    /// Stands still at [pitch] for [ms], from [from]; true if it asked.
    bool stand(SoleDriftWatch w, int from, int ms, double pitch) {
      var asked = false;
      for (var t = from; t < from + ms; t += _dt) {
        if (w.add(
          'L',
          t,
          pitch: pitch,
          pressure: const [300, 300, 300],
          calib: calib,
        )) {
          asked = true;
        }
      }
      return asked;
    }

    test('standing as calibrated never asks', () {
      final w = SoleDriftWatch();
      expect(stand(w, 0, 300000, 4), isFalse);
    });

    test('standing 15° off, three times 20 s apart, asks once', () {
      final w = SoleDriftWatch();
      expect(stand(w, 0, 4000, 17), isFalse);
      expect(stand(w, 25000, 4000, 17), isFalse);
      expect(stand(w, 50000, 4000, 17), isTrue);
      expect(stand(w, 75000, 4000, 17), isFalse, reason: 'only once');
    });

    test(
      'one long stand counts as one strike every 20 s, not every stretch',
      () {
        final w = SoleDriftWatch();
        expect(stand(w, 0, 30000, 17), isFalse);
      },
    );

    test('a stand that fits again clears the strikes', () {
      final w = SoleDriftWatch();
      stand(w, 0, 4000, 17);
      stand(w, 25000, 4000, 17);
      stand(w, 40000, 4000, 3);
      expect(stand(w, 50000, 4000, 17), isFalse);
    });

    test('moving (a game) is not judged', () {
      final w = SoleDriftWatch();
      var asked = false;
      for (var t = 0; t < 300000; t += _dt) {
        final p = (t ~/ 400).isEven ? 30.0 : 0.0;
        if (w.add(
          'L',
          t,
          pitch: p,
          pressure: const [300, 300, 300],
          calib: calib,
        )) {
          asked = true;
        }
      }
      expect(asked, isFalse);
    });

    test('no calibration: nothing to compare', () {
      final w = SoleDriftWatch();
      var asked = false;
      for (var t = 0; t < 300000; t += _dt) {
        if (w.add('L', t, pitch: 40, pressure: const [300, 300, 300])) {
          asked = true;
        }
      }
      expect(asked, isFalse);
    });
  });
}
