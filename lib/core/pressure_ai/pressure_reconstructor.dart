import 'dart:convert';
import 'dart:typed_data';

/// Rebuilds the pressure at all 32 points of a research insole from the three
/// FSRs of ours (`assets/models/pressure_ai_v1.json`, a 19-in / 32-out MLP,
/// ~23k weights).
///
/// Inputs, per frame at 50 Hz ([PressureReconstructor.inputSize] = 19):
/// the three channels now and 2, 4, 6, 8, 10 frames ago (lag-major, so
/// `[ch0 ch1 ch2]@0, …@2, …`), then a side flag (0 left, 1 right). Channels
/// are ch0 medial forefoot, ch1 lateral forefoot, ch2 heel, normalised per
/// wearer: `(x − p1) / (p99 − p1)` clipped to 0–1.5. The IMU is not an input:
/// in leave-one-subject-out tests it did not help.
///
/// Output is each point's load as a fraction of the wearer's 99.5th-percentile
/// point load (so about 0–1, can exceed 1 briefly), index-aligned with
/// `kPressurePoints32` (pressure_points.dart).
///
/// Trained on Zenodo 19662017 (An Open Insole-Based Plantar Pressure Dataset
/// at Varying Cadences Compared Against GAITRite, 2026; 22 adults), CC BY 4.0,
/// https://creativecommons.org/licenses/by/4.0/ . Walking is reconstructed
/// well; standing and sitting only about as well as a plain linear map — three
/// points cannot see how a still foot spreads its load.
class PressureMlp {
  PressureMlp._(this._layers);

  factory PressureMlp.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    if (m['format'] != 'ss-mlp-v1') {
      throw FormatException('not a ss-mlp-v1 model: ${m['format']}');
    }
    return PressureMlp._([
      for (final l in m['layers'] as List) _Dense.fromJson(l as Map),
    ]);
  }

  final List<_Dense> _layers;

  int get parameterCount =>
      _layers.fold(0, (a, l) => a + l.w.length + l.b.length);

  /// One forward pass; [x] has [PressureReconstructor.inputSize] numbers.
  Float64List run(List<double> x) {
    var cur = Float64List.fromList(x);
    for (final l in _layers) {
      cur = l.apply(cur);
    }
    for (var i = 0; i < cur.length; i++) {
      if (cur[i] < 0) cur[i] = 0; // output activation: relu
    }
    return cur;
  }
}

class _Dense {
  _Dense(this.nIn, this.nOut, this.w, this.b, this.relu);

  factory _Dense.fromJson(Map l) {
    final o = l['out'] as int;
    final i = l['in'] as int;
    final w = Float64List(o * i);
    var p = 0;
    for (final row in l['w'] as List) {
      for (final v in row as List) {
        w[p++] = (v as num).toDouble();
      }
    }
    return _Dense(
      i,
      o,
      w,
      Float64List.fromList([
        for (final v in l['b'] as List) (v as num).toDouble(),
      ]),
      l['act'] == 'relu',
    );
  }

  final int nIn;
  final int nOut;
  final Float64List w;
  final Float64List b;
  final bool relu;

  Float64List apply(Float64List x) {
    final out = Float64List(nOut);
    for (var o = 0; o < nOut; o++) {
      var s = b[o];
      final base = o * nIn;
      for (var i = 0; i < nIn; i++) {
        s += w[base + i] * x[i];
      }
      out[o] = relu && s < 0 ? 0 : s;
    }
    return out;
  }
}

/// Keeps one sole's last 0.2 s of channels and feeds [PressureMlp] frame by
/// frame. Before 11 frames have arrived the oldest frame is repeated, like the
/// training data's clip start.
class PressureReconstructor {
  PressureReconstructor(this.model, {required this.isRight});

  static const int inputSize = 19;
  static const List<int> lags = [0, 2, 4, 6, 8, 10];

  final PressureMlp model;
  final bool isRight;

  final List<List<double>> _hist = []; // newest last, at most 11 frames

  /// Adds one frame (three normalised [channels], as described on the class)
  /// and returns the 32 reconstructed point loads.
  Float64List push(List<double> channels) {
    assert(channels.length == 3);
    _hist.add(List<double>.of(channels));
    if (_hist.length > 11) _hist.removeAt(0);
    return model.run(buildInput());
  }

  /// The model input for the current history (exposed for tests).
  List<double> buildInput() {
    final x = <double>[];
    for (final lag in lags) {
      final idx = _hist.length - 1 - lag;
      x.addAll(_hist[idx < 0 ? 0 : idx]);
    }
    x.add(isRight ? 1.0 : 0.0);
    return x;
  }

  void reset() => _hist.clear();
}
