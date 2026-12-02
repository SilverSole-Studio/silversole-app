import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/ml/conv_net.dart';
import 'package:silversole/core/personal/online_quantile_norm.dart';
import 'package:silversole/core/personal/p2_quantile.dart';
import 'package:silversole/core/personal/personal_activity.dart';
import 'package:silversole/core/personal/personal_head.dart';
import 'package:silversole/core/personal/personal_store.dart';

// Reference traces from silversole-ml/scripts/personal_export.py (Python,
// float64). Python and Dart must agree to 1e-6.
const _tol = 1e-6;

List<double> _nums(Object? v) => [
  for (final x in v as List) (x as num).toDouble(),
];

List<int> _ints(Object? v) => [for (final x in v as List) (x as num).toInt()];

void _near(List<double> a, List<double> b, String what) {
  expect(a.length, b.length, reason: what);
  for (var i = 0; i < a.length; i++) {
    expect(
      (a[i] - b[i]).abs(),
      lessThan(_tol),
      reason: '$what[$i]: ${a[i]} vs ${b[i]}',
    );
  }
}

PersonalHead _head(Map<String, dynamic> fx) {
  final asset = File(
    'assets/models/activity_cnn_v1_proto.json',
  ).readAsStringSync();
  final h = fx['hyper'] as Map<String, dynamic>;
  final base = jsonDecode(asset) as Map<String, dynamic>;
  expect(base['baseModelId'], fx['baseModelId']);
  return PersonalHead(
    baseModelId: base['baseModelId'] as String,
    prototypes: [for (final r in base['prototypes'] as List) _nums(r)],
    variance: _nums(base['variance']),
    k0: (h['k0'] as num).toDouble(),
    lam: (h['lam'] as num).toDouble(),
    selfWeight: (h['ws'] as num).toDouble(),
    maxShift: (h['max_shift'] as num).toDouble(),
    confidence: (h['thr'] as num).toDouble(),
    gate: (h['gate'] as num).toDouble(),
    selfCap: h['cap'] as int,
    selfClasses: {for (final c in h['self_classes'] as List) c as int},
  );
}

void main() {
  final fx =
      jsonDecode(
            File('test/fixtures/personal_fixtures.json').readAsStringSync(),
          )
          as Map<String, dynamic>;

  test('P2 quantile matches Python step by step', () {
    final p2 = fx['p2'] as Map<String, dynamic>;
    final qs = [P2Quantile(0.01), P2Quantile(0.99)];
    final cps = {
      for (final c in p2['checkpoints'] as List)
        (c as Map)['n'] as int: _nums(c['v']),
    };
    final vals = _nums(p2['values']);
    for (var i = 0; i < vals.length; i++) {
      for (final q in qs) {
        q.add(vals[i]);
      }
      final want = cps[i + 1];
      if (want != null) {
        _near([for (final q in qs) q.value], want, 'p2 n=${i + 1}');
      }
    }
  });

  test('P2 tracks a shuffled stream close to the exact percentile', () {
    final q = P2Quantile(0.5);
    for (var i = 0; i < 1001; i++) {
      q.add(((i * 7919) % 1001).toDouble());
    }
    expect((q.value - 500).abs(), lessThan(15));
  });

  test('online normaliser matches Python and survives JSON', () {
    final n = fx['norm'] as Map<String, dynamic>;
    final left = [for (final r in n['left'] as List) _nums(r)];
    final right = [for (final r in n['right'] as List) _nums(r)];
    OnlineQuantileNorm fresh() => OnlineQuantileNorm(
      defaultLo: _nums(n['lo0']),
      defaultHi: _nums(n['hi0']),
      warmFrames: n['warm'] as int,
    );
    final norm = fresh();
    final cps = {
      for (final c in n['checkpoints'] as List) (c as Map)['n'] as int: c,
    };
    expect(norm.calibrating, isTrue);
    OnlineQuantileNorm? copy;
    for (var i = 0; i < left.length; i++) {
      norm.update(left[i], right[i]);
      copy?.update(left[i], right[i]);
      final c = cps[i + 1];
      if (c != null) {
        final b = norm.bounds();
        _near(b.lo, _nums(c['lo']), 'lo @${i + 1}');
        _near(b.span, _nums(c['span']), 'span @${i + 1}');
        _near(norm.normalize(left[i]), _nums(c['probe']), 'probe @${i + 1}');
        expect(norm.calibrating, c['calibrating']);
      }
      if (i == 700) {
        // saved and reloaded in the middle: must end up identical
        copy = OnlineQuantileNorm.fromJson(
          jsonDecode(jsonEncode(norm.toJson())) as Map<String, dynamic>,
        );
      }
    }
    _near(copy!.bounds().lo, norm.bounds().lo, 'reloaded lo');
    _near(copy.bounds().span, norm.bounds().span, 'reloaded span');
    expect(copy.frames, norm.frames);
  });

  test('cold start uses the defaults and says it is calibrating', () {
    final norm = OnlineQuantileNorm(
      defaultLo: [0, 0, 0],
      defaultHi: [100, 100, 100],
      warmFrames: 100,
    );
    expect(norm.calibrating, isTrue);
    expect(norm.normalize([50, 100, 150]), [0.5, 1.0, 1.0]);
    for (var i = 0; i < 100; i++) {
      norm.update([10, 10, 10], [20, 20, 20]);
    }
    expect(norm.calibrating, isFalse);
  });

  test('personal head replays Python operations (known, self-label)', () {
    final h = _head(fx);
    final hd = fx['head'] as Map<String, dynamic>;
    final probe = hd['probe'] as Map<String, dynamic>;
    final zp = _nums(probe['z']);
    final lp = _nums(probe['lg']);
    _near(h.adjust(zp, lp), lp, 'untouched head is the base model');
    final ops = hd['ops'] as List;
    final after = hd['after'] as List;
    var used = 0;
    for (var i = 0; i < ops.length; i++) {
      final op = ops[i] as Map<String, dynamic>;
      if (op['op'] == 'known') {
        h.addKnown(_nums(op['z']), op['cls'] as int);
      } else {
        final got = h.observe(_nums(op['z']), _nums(op['lg']));
        expect(got, op['used'], reason: 'observe #$i');
        if (got) used++;
      }
      _near(
        h.adjust(zp, lp),
        _nums((after[i] as Map)['adjusted']),
        'adjusted after op $i',
      );
    }
    final last = after.last as Map;
    expect(h.knownCounts, _ints(last['ncal']));
    expect(h.selfCounts, _ints(last['nself']));
    expect(
      used,
      greaterThan(0),
      reason: 'the trace should include accepted self-labels',
    );
    h.reset();
    _near(h.adjust(zp, lp), lp, 'reset');
    expect(h.isPersonalised, isFalse);
  });

  test(
    'head state round trip, and a different base model is refused',
    () async {
      final h = _head(fx);
      final hd = fx['head'] as Map<String, dynamic>;
      for (final raw in hd['ops'] as List) {
        final op = raw as Map<String, dynamic>;
        if (op['op'] == 'known') h.addKnown(_nums(op['z']), op['cls'] as int);
      }
      final saved = <LocalSavableKey, String>{};
      final store = PersonalStore(
        read: (k) async => saved[k],
        write: (k, v) async => saved[k] = v,
      );
      await store.saveHead(h);
      final probe = hd['probe'] as Map<String, dynamic>;
      final zp = _nums(probe['z']);
      final lp = _nums(probe['lg']);

      final restored = _head(fx);
      expect(await store.loadHead(restored), isTrue);
      _near(restored.adjust(zp, lp), h.adjust(zp, lp), 'restored');

      final other = PersonalHead(
        baseModelId: 'activity_cnn_v2',
        prototypes: [
          for (var c = 0; c < h.classes; c++) List.filled(h.dims, 0.0),
        ],
        variance: List.filled(h.dims, 1.0),
      );
      expect(
        await store.loadHead(other),
        isFalse,
        reason: 'an old personalisation must not meet a new base model',
      );
      expect(other.isPersonalised, isFalse);

      final norm = store.newNorm()..update([100, 100, 100], [200, 200, 200]);
      await store.saveNorm(norm);
      expect((await store.loadNorm()).frames, 1);
      saved[LocalSavableKey.personalNorm] = 'not json';
      expect(
        (await store.loadNorm()).frames,
        0,
        reason: 'garbage falls back to a fresh estimator',
      );

      await store.resetAll(h);
      expect(h.isPersonalised, isFalse);
      expect(await store.loadHead(_head(fx)), isFalse);
      expect((await store.loadNorm()).frames, 0);
    },
  );

  test('asset loads, and the whole pipeline matches Python', () {
    final pl = fx['pipeline'] as Map<String, dynamic>;
    final net = ConvNet.fromJson(
      File('assets/models/activity_cnn_v1.json').readAsStringSync(),
    );
    final fromAsset = PersonalHead.fromAssetJson(
      File('assets/models/activity_cnn_v1_proto.json').readAsStringSync(),
    );
    expect(fromAsset.classes, 6);
    expect(fromAsset.dims, net.head.inCh);
    final act = PersonalActivity(
      net: net,
      head: _head(fx),
      norm: OnlineQuantileNorm(
        defaultLo: _nums(pl['lo0']),
        defaultHi: _nums(pl['hi0']),
        warmFrames: pl['warm'] as int,
      ),
    );
    final left = [for (final r in pl['left'] as List) _nums(r)];
    final right = [for (final r in pl['right'] as List) _nums(r)];
    final steps = pl['steps'] as List;
    var k = 0;
    for (var i = 0; i < left.length; i++) {
      if (!act.pushFrame(left[i], right[i])) continue;
      final want = steps[k++] as Map<String, dynamic>;
      expect(want['frame'], i + 1);
      final w = act.analyze();
      _near(w.embedding, _nums(want['z']), 'embedding @${i + 1}');
      _near(w.baseLogits, _nums(want['base']), 'base logits @${i + 1}');
      _near(w.logits, _nums(want['adjusted']), 'personalised logits @${i + 1}');
      if (want['taught'] != null) {
        act.teach(w, want['taught'] as int);
      } else {
        expect(
          act.observeSelf(w),
          want['observed'],
          reason: 'observe @${i + 1}',
        );
      }
    }
    expect(k, steps.length);
    final fc = pl['final_counts'] as Map<String, dynamic>;
    expect(act.head.knownCounts, _ints(fc['ncal']));
    expect(act.head.selfCounts, _ints(fc['nself']));
  });
}
