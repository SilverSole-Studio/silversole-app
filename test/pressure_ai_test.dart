import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/pressure_ai/pressure_points.dart';
import 'package:silversole/core/pressure_ai/pressure_reconstructor.dart';
import 'package:silversole/shared/widgets/foot_pressure_heatmap.dart';

void main() {
  final model = PressureMlp.fromJson(
    File('assets/models/pressure_ai_v1.json').readAsStringSync(),
  );

  test('has 32 canonical points inside the foot box', () {
    expect(kPressurePoints32.length, kPressurePointCount);
    for (final p in kPressurePoints32) {
      expect(p.x, inInclusiveRange(0, 1));
      expect(p.y, inInclusiveRange(0, 1));
    }
  });

  test('MLP output equals the PyTorch float64 output within 1e-5', () {
    final fx =
        jsonDecode(
              File(
                'test/fixtures/pressure_ai_fixtures.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final xs = fx['inputs'] as List;
    final ys = fx['outputs'] as List;
    expect(model.parameterCount, lessThanOrEqualTo(50000));
    for (var n = 0; n < xs.length; n++) {
      final x = [for (final v in xs[n] as List) (v as num).toDouble()];
      final got = model.run(x);
      final want = [for (final v in ys[n] as List) (v as num).toDouble()];
      expect(got.length, kPressurePointCount);
      for (var i = 0; i < want.length; i++) {
        expect(got[i], closeTo(want[i], 1e-5), reason: 'case $n point $i');
      }
    }
  });

  test('reconstructor stacks the last 0.2 s lag-major, then the side flag', () {
    final r = PressureReconstructor(model, isRight: true);
    for (var f = 0; f < 3; f++) {
      r.push([f + 0.0, f + 0.1, f + 0.2]);
    }
    var x = r.buildInput();
    expect(x.length, PressureReconstructor.inputSize);
    // lag 0 = newest frame; lags beyond the history repeat the oldest frame.
    expect(x.sublist(0, 3), [2.0, 2.1, 2.2]);
    expect(x.sublist(3, 6), [0.0, 0.1, 0.2]); // lag 2 -> frame 0
    expect(x.sublist(15, 18), [0.0, 0.1, 0.2]); // lag 10 -> clamped to frame 0
    expect(x[18], 1.0);
    for (var f = 3; f < 14; f++) {
      r.push([f + 0.0, 0, 0]);
    }
    x = r.buildInput();
    expect(x[0], 13.0); // now
    expect(x[3], 11.0); // 2 frames ago
    expect(x[15], 3.0); // 10 frames ago
  });

  test('heel load lights up the heel in the 32-point field', () {
    final values = [for (final p in kPressurePoints32) p.y > 0.85 ? 1.0 : 0.0];
    final field = pressure32Field(values, w: 60, h: 110);
    var best = 0;
    for (var i = 1; i < field.length; i++) {
      if (field[i] > field[best]) best = i;
    }
    expect((best ~/ 60) / 110, greaterThan(0.75));
    final toe = field[(110 * 0.15).round() * 60 + 30];
    expect(toe, lessThan(0.15));
    expect(field.every((v) => v >= 0 && v <= 1), isTrue);
  });

  testWidgets('the 32-point mode renders and the default is untouched', (
    tester,
  ) async {
    final loads = [for (final p in kPressurePoints32) p.y];
    Widget app(HeatmapMode mode) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 300,
          child: FootPressureHeatmap(
            pressure: const [3000, 2000, 1000],
            leftPressure: const [2500, 2500, 800],
            mode: mode,
            rightPoints: loads,
            leftPoints: loads,
          ),
        ),
      ),
    );
    expect(
      const FootPressureHeatmap(pressure: [0, 0, 0]).mode,
      HeatmapMode.threePoint,
    );
    for (final m in HeatmapMode.values) {
      await tester.pumpWidget(app(m));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.byType(FootPressureHeatmap), findsOneWidget);
    }
  });
}
