import 'dart:io';
import 'dart:math' as math;

import 'package:silversole/core/activity/activity_cnn.dart';
import 'package:silversole/core/ml/gait_tcn.dart';
import 'package:silversole/core/pressure_ai/pressure_reconstructor.dart';

/// Times the three learned models in pure Dart (JIT, so slower than a release
/// build). Run: `dart run tool/ml_bench.dart`
void main() {
  final rnd = math.Random(1);
  double ms(Stopwatch s, int n) => s.elapsedMicroseconds / 1000 / n;

  final mlp = PressureMlp.fromJson(
    File('assets/models/pressure_ai_v1.json').readAsStringSync(),
  );
  final x = [for (var i = 0; i < 25; i++) rnd.nextDouble()];
  for (var i = 0; i < 2000; i++) {
    mlp.run(x);
  }
  var s = Stopwatch()..start();
  const nMlp = 20000;
  for (var i = 0; i < nMlp; i++) {
    mlp.run(x);
  }
  stdout.writeln(
    'pressure MLP (${mlp.parameterCount} weights): '
    '${ms(s, nMlp).toStringAsFixed(4)} ms per frame',
  );

  final act = ActivityCnn.fromJson(
    File('assets/models/activity_cnn_v1.json').readAsStringSync(),
  );
  final win = [
    for (var t = 0; t < 100; t++)
      [for (var c = 0; c < 3; c++) rnd.nextDouble()],
  ];
  for (var i = 0; i < 50; i++) {
    act.probabilities(win, win);
  }
  s = Stopwatch()..start();
  const nAct = 500;
  for (var i = 0; i < nAct; i++) {
    act.probabilities(win, win);
  }
  stdout.writeln(
    'activity CNN: ${ms(s, nAct).toStringAsFixed(3)} ms per 2 s window',
  );

  final tcn = GaitTcn.fromJson(
    File('assets/models/gait_tcn_v1.json').readAsStringSync(),
  );
  final series = [
    for (var c = 0; c < 3; c++)
      [for (var t = 0; t < 250; t++) rnd.nextDouble()],
  ];
  for (var i = 0; i < 20; i++) {
    tcn.stanceProbability(series);
  }
  s = Stopwatch()..start();
  const nTcn = 200;
  for (var i = 0; i < nTcn; i++) {
    tcn.stanceProbability(series);
  }
  stdout.writeln(
    'gait TCN: ${ms(s, nTcn).toStringAsFixed(3)} ms per 5 s of one foot '
    '(250 frames) = ${(ms(s, nTcn) / 250).toStringAsFixed(4)} ms per frame',
  );
}
