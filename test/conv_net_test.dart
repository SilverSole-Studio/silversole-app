import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/activity/activity_cnn.dart';
import 'package:silversole/core/ml/conv_net.dart';
import 'package:silversole/core/ml/gait_tcn.dart';

List<List<double>> _rows(Object? v) => [
  for (final r in v as List) [for (final x in r as List) (x as num).toDouble()],
];

List<double> _nums(Object? v) => [
  for (final x in v as List) (x as num).toDouble(),
];

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('conv1d with padding, dilation, pooling and gap, by hand', () {
    final net = ConvNet.fromJson(
      jsonEncode({
        'format': 'ss-conv1d-v1',
        'layers': [
          {
            'type': 'conv1d',
            'in': 1,
            'out': 1,
            'k': 3,
            'dilation': 1,
            'w': [
              [
                [1, 2, 3],
              ],
            ],
            'b': [0.5],
          },
          {'type': 'relu'},
        ],
      }),
    );
    expect(
      net.run([
        [1, 2, 3, 4],
      ]),
      [8.5, 14.5, 20.5, 11.5],
    );

    final dil = ConvNet.fromJson(
      jsonEncode({
        'format': 'ss-conv1d-v1',
        'layers': [
          {
            'type': 'conv1d',
            'in': 1,
            'out': 1,
            'k': 3,
            'dilation': 2,
            'w': [
              [
                [1, 0, -1],
              ],
            ],
            'b': [0],
          },
          {'type': 'maxpool', 'k': 2},
          {'type': 'gap'},
        ],
      }),
    );
    // x[t-2] - x[t+2] on [1,2,3,4,5], zero padded:
    // t0: 0-3=-3, t1: 0-4=-4, t2: 1-5=-4, t3: 2-0=2, t4: 3-0=3
    // maxpool 2 drops t4 -> [-3, 2]; gap -> -0.5
    expect(
      dil.run([
        [1, 2, 3, 4, 5],
      ]),
      [-0.5],
    );
  });

  test('rejects a model of another format', () {
    expect(
      () => ConvNet.fromJson(jsonEncode({'format': 'x', 'layers': []})),
      throwsFormatException,
    );
  });

  group('activity CNN matches PyTorch', () {
    final model = File('assets/models/activity_cnn_v1.json').readAsStringSync();
    final cnn = ActivityCnn.fromJson(model);
    final fx = _json('test/fixtures/activity_cnn_fixtures.json');
    final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();

    test('probabilities within 1e-5 of the PyTorch float64 output', () {
      expect(cnn.classes, (fx['classes'] as List).cast<String>());
      for (final c in cases) {
        final x = _rows(c['x']); // [6][100]
        final left = [
          for (var t = 0; t < 100; t++) [x[0][t], x[1][t], x[2][t]],
        ];
        final right = [
          for (var t = 0; t < 100; t++) [x[3][t], x[4][t], x[5][t]],
        ];
        final got = cnn.probabilities(left, right);
        final want = _nums(c['probs']);
        expect(got.length, want.length);
        for (var i = 0; i < want.length; i++) {
          expect(got[i], closeTo(want[i], 1e-5), reason: '${c['label']} [$i]');
        }
        expect(got.reduce((a, b) => a + b), closeTo(1, 1e-9));
        final best = want.indexOf(want.reduce((a, b) => a > b ? a : b));
        expect(cnn.classify(left, right).name, cnn.classes[best]);
      }
    });

    test('a window is 100 frames', () {
      expect(
        () => cnn.probabilities(
          [
            [0, 0, 0],
          ],
          [
            [0, 0, 0],
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('gait TCN matches PyTorch', () {
    final tcn = GaitTcn.fromJson(
      File('assets/models/gait_tcn_v1.json').readAsStringSync(),
    );
    final fx = _json('test/fixtures/gait_tcn_fixture.json');

    test('stance probability within 1e-5 and same contacts as Python', () {
      final p = tcn.stanceProbability(_rows(fx['x']));
      final want = _nums(fx['y']);
      expect(p.length, want.length);
      for (var i = 0; i < want.length; i++) {
        expect(p[i], closeTo(want[i], 1e-5), reason: 'frame $i');
      }
      final got = tcn.contacts(p);
      final ref = (fx['contacts'] as List).cast<List>();
      expect(got.length, ref.length);
      for (var i = 0; i < ref.length; i++) {
        expect(got[i].start, closeTo((ref[i][0] as num).toDouble(), 1e-9));
        expect(got[i].end, closeTo((ref[i][1] as num).toDouble(), 1e-9));
      }
    });

    test('contacts: closes 3-frame gaps, drops intervals under 0.2 s', () {
      // 20 on, 3 off, 20 on -> one 43-frame contact; 9 on -> dropped;
      // 10 on, 4 off, 10 on -> two contacts.
      final p = <double>[
        ...List.filled(20, 0.9),
        ...List.filled(3, 0.1),
        ...List.filled(20, 0.9),
        ...List.filled(5, 0.0),
        ...List.filled(9, 0.9),
        ...List.filled(5, 0.0),
        ...List.filled(10, 0.9),
        ...List.filled(4, 0.0),
        ...List.filled(10, 0.9),
      ];
      final c = tcn.contacts(p);
      expect(c.length, 3);
      expect(c[0].start, 0);
      expect(c[0].end, closeTo(43 / 50, 1e-9));
    });
  });
}
