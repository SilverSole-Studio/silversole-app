import 'dart:math' as math;

/// Window features for activity recognition from the two soles' three FSRs.
///
/// A line-by-line port of `ssml/features.py` in the silversole-ml repo; the
/// fixtures in `test/fixtures/activity_fixtures.json` pin the two together
/// (tolerance 1e-6). Plain arithmetic only, so the port stays exact.
///
/// Input: [activityWindow] samples (2 s at 50 Hz) per foot, each sample the
/// three channels in the sole's order — index 0 ball of the big toe (medial
/// forefoot), index 1 ball of the little toe (lateral forefoot), index 2
/// heel — **already scaled to 0–1 per wearer** (the model was trained on
/// per-person 1st–99th percentile scaling, not on raw counts or newtons).
///
/// Training data: Ren et al., PeerJ 2020, 8:e10170, doi:10.7717/peerj.10170,
/// dataset Zenodo 10.5281/zenodo.4050390, licensed CC BY 4.0
/// (https://creativecommons.org/licenses/by/4.0/). Modified: 3 of 7 sensors
/// per foot used, resampled to 50 Hz, per-person scaling.
const activityWindow = 100;
const activitySampleRate = 50;
const _eps = 0.05;
const _acfMinLag = 25;
const _acfMaxLag = 75;

/// Names in the order [activityFeatures] returns them.
final activityFeatureNames = <String>[
  for (final foot in ['L', 'R']) ...[
    for (final k in ['c0', 'c1', 'c2']) ...[
      '${foot}_${k}_mean',
      '${foot}_${k}_std',
      '${foot}_${k}_range',
    ],
    '${foot}_t_mean',
    '${foot}_t_std',
    '${foot}_t_range',
    '${foot}_fore_heel',
    '${foot}_medial_lateral',
    '${foot}_load_change',
    '${foot}_acf_peak',
    '${foot}_acf_lag',
  ],
  'lr_corr',
  'lr_asym',
  's_mean',
  's_std',
  's_range',
  's_load_change',
];

double _mean(List<double> x) {
  var s = 0.0;
  for (final v in x) {
    s += v;
  }
  return s / x.length;
}

double _std(List<double> x) {
  final m = _mean(x);
  var s = 0.0;
  for (final v in x) {
    s += (v - m) * (v - m);
  }
  return math.sqrt(s / x.length);
}

double _range(List<double> x) => x.reduce(math.max) - x.reduce(math.min);

double _meanAbsDiff(List<double> x) {
  var s = 0.0;
  for (var i = 1; i < x.length; i++) {
    s += (x[i] - x[i - 1]).abs();
  }
  return s / (x.length - 1);
}

({double peak, double lag}) _acfPeak(List<double> t) {
  final m = _mean(t);
  final x = [for (final v in t) v - m];
  var den = 0.0;
  for (final v in x) {
    den += v * v;
  }
  if (den < 1e-9) return (peak: 0.0, lag: 0.0);
  var best = -1e18;
  var bestLag = _acfMinLag;
  for (var lag = _acfMinLag; lag <= _acfMaxLag; lag++) {
    var s = 0.0;
    for (var i = 0; i < x.length - lag; i++) {
      s += x[i] * x[i + lag];
    }
    final r = s / den;
    if (r > best) {
      best = r;
      bestLag = lag;
    }
  }
  return (peak: best, lag: bestLag / activitySampleRate);
}

double _corr(List<double> a, List<double> b) {
  final ma = _mean(a);
  final mb = _mean(b);
  var num = 0.0;
  var da = 0.0;
  var db = 0.0;
  for (var i = 0; i < a.length; i++) {
    num += (a[i] - ma) * (b[i] - mb);
    da += (a[i] - ma) * (a[i] - ma);
    db += (b[i] - mb) * (b[i] - mb);
  }
  final den = math.sqrt(da * db);
  return den < 1e-9 ? 0.0 : num / den;
}

({List<double> values, List<double> total}) _footFeatures(
  List<List<double>> w,
) {
  final ch = [
    for (var k = 0; k < 3; k++) [for (final r in w) r[k]],
  ];
  final t = [for (final r in w) r[0] + r[1] + r[2]];
  final v = <double>[];
  for (var k = 0; k < 3; k++) {
    v
      ..add(_mean(ch[k]))
      ..add(_std(ch[k]))
      ..add(_range(ch[k]));
  }
  v
    ..add(_mean(t))
    ..add(_std(t))
    ..add(_range(t));
  final m0 = _mean(ch[0]);
  final m1 = _mean(ch[1]);
  final m2 = _mean(ch[2]);
  final acf = _acfPeak(t);
  v
    ..add((m0 + m1) / (m2 + _eps))
    ..add(m0 / (m0 + m1 + _eps))
    ..add(_meanAbsDiff(t))
    ..add(acf.peak)
    ..add(acf.lag);
  return (values: v, total: t);
}

/// The 40 features of one window; [left] and [right] are
/// [activityWindow] samples of three 0–1 channels each.
List<double> activityFeatures(
  List<List<double>> left,
  List<List<double>> right,
) {
  assert(left.length == activityWindow && right.length == activityWindow);
  final l = _footFeatures(left);
  final r = _footFeatures(right);
  final s = [for (var i = 0; i < activityWindow; i++) l.total[i] + r.total[i]];
  final ml = _mean(l.total);
  final mr = _mean(r.total);
  return [
    ...l.values,
    ...r.values,
    _corr(l.total, r.total),
    (ml - mr).abs() / (ml + mr + _eps),
    _mean(s),
    _std(s),
    _range(s),
    _meanAbsDiff(s),
  ];
}
