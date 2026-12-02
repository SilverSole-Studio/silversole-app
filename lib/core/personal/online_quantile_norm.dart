import 'package:silversole/core/personal/p2_quantile.dart';

/// Wearer-specific 0–1 scaling of the three pressure channels (ch0 medial
/// forefoot, ch1 lateral forefoot, ch2 heel), learned while the sole is worn.
///
/// The activity CNN, the gait TCN and the pressure reconstructor were all
/// trained on values scaled with the wearer's own 1st–99th percentile
/// (`(v - p1) / (p99 - p1)`, clipped to 0..1, both feet pooled per channel).
/// Offline that needs the whole recording; this keeps the same two percentiles
/// with a [P2Quantile] each, so memory is fixed and nothing is stored but the
/// 6 × 5 markers. Same recipe as `silversole-ml/ssml/personal.py`.
///
/// Cold start: until [warmFrames] frames (one frame = left + right) have
/// arrived the bounds are a blend of the conservative defaults and the live
/// estimate (weight = frames / warmFrames), and [calibrating] is true so the
/// UI can say 「校正中」. The estimate also drifts if the wearer's first
/// minutes are all sitting; the blend and [minSpanFraction] limit the damage.
///
/// Feed it: call [update] for every pair of left / right samples that goes to
/// a model, then [normalize] with the same frame (see `PersonalState` for the
/// persisted wrapper). Not wired into any screen yet.
class OnlineQuantileNorm {
  OnlineQuantileNorm({
    required List<double> defaultLo,
    required List<double> defaultHi,
    this.warmFrames = 1500,
    this.minSpanFraction = 0.05,
    double loQ = 0.01,
    double hiQ = 0.99,
  }) : _lo0 = List.of(defaultLo),
       _hi0 = List.of(defaultHi),
       _lo = [for (var i = 0; i < defaultLo.length; i++) P2Quantile(loQ)],
       _hi = [for (var i = 0; i < defaultLo.length; i++) P2Quantile(hiQ)];

  factory OnlineQuantileNorm.fromJson(Map<String, dynamic> j) {
    List<double> nums(Object? v) => [
      for (final x in v as List) (x as num).toDouble(),
    ];
    final r = OnlineQuantileNorm(
      defaultLo: nums(j['lo0']),
      defaultHi: nums(j['hi0']),
      warmFrames: j['warm'] as int,
      minSpanFraction: (j['minSpan'] as num).toDouble(),
    );
    r.frames = j['frames'] as int;
    for (var c = 0; c < r._lo.length; c++) {
      r._lo[c] = P2Quantile.fromJson(
        Map<String, dynamic>.from((j['loEst'] as List)[c] as Map),
      );
      r._hi[c] = P2Quantile.fromJson(
        Map<String, dynamic>.from((j['hiEst'] as List)[c] as Map),
      );
    }
    return r;
  }

  final List<double> _lo0;
  final List<double> _hi0;
  final List<P2Quantile> _lo;
  final List<P2Quantile> _hi;
  final int warmFrames;
  final double minSpanFraction;

  /// Frames seen so far.
  int frames = 0;

  int get channels => _lo0.length;

  /// True until [warmFrames] frames have been seen (show 「校正中」).
  bool get calibrating => frames < warmFrames;

  /// Feeds one frame: [left] and [right] hold one raw value per channel.
  void update(List<double> left, List<double> right) {
    for (var c = 0; c < channels; c++) {
      for (final v in [left[c], right[c]]) {
        _lo[c].add(v);
        _hi[c].add(v);
      }
    }
    frames++;
  }

  /// `(lo, span)` per channel in force right now.
  ({List<double> lo, List<double> span}) bounds() {
    var w = warmFrames <= 0 ? 1.0 : (frames / warmFrames).clamp(0.0, 1.0);
    if (frames < 5) w = 0.0;
    final lo = <double>[];
    final span = <double>[];
    for (var c = 0; c < channels; c++) {
      final l = (1 - w) * _lo0[c] + w * _lo[c].value;
      final h = (1 - w) * _hi0[c] + w * _hi[c].value;
      final floor = minSpanFraction * (_hi0[c] - _lo0[c]);
      var s = h - l;
      if (s < floor) s = floor;
      if (s < 1e-6) s = 1e-6;
      lo.add(l);
      span.add(s);
    }
    return (lo: lo, span: span);
  }

  /// Scales one frame's raw channel values to 0..1 with the current bounds.
  List<double> normalize(List<double> raw) {
    final b = bounds();
    return [
      for (var c = 0; c < channels; c++)
        ((raw[c] - b.lo[c]) / b.span[c]).clamp(0.0, 1.0).toDouble(),
    ];
  }

  Map<String, dynamic> toJson() => {
    'lo0': _lo0,
    'hi0': _hi0,
    'warm': warmFrames,
    'minSpan': minSpanFraction,
    'frames': frames,
    'loEst': [for (final q in _lo) q.toJson()],
    'hiEst': [for (final q in _hi) q.toJson()],
  };
}
