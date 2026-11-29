import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// A small 1-D convolutional network read from JSON (`format: ss-conv1d-v1`,
/// written by silversole-ml `ssml/nn.py`). Pure Dart, no dependencies, so it
/// runs in the app and in `dart run` tools alike.
///
/// Supported layers: `conv1d` ('same' zero padding, stride 1, dilation),
/// `relu`, `maxpool` (stride = size, trailing samples dropped), `gap` (mean
/// over time), `linear`, `sigmoid`, `softmax`. Same arithmetic as PyTorch, so
/// outputs agree to ~1e-12 (the weights are float32 in the file).
class ConvNet {
  ConvNet._(this.meta, this._layers);

  factory ConvNet.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    if (m['format'] != 'ss-conv1d-v1') {
      throw FormatException('not a ss-conv1d-v1 model: ${m['format']}');
    }
    final layers = <_Layer>[
      for (final l in m['layers'] as List) _Layer.fromJson(l as Map),
    ];
    return ConvNet._(Map<String, dynamic>.from(m)..remove('layers'), layers);
  }

  /// Everything in the file except the weights (classes, input description…).
  final Map<String, dynamic> meta;
  final List<_Layer> _layers;

  /// Input channel count the first convolution expects.
  int get inputChannels => _layers.first.inCh;

  /// Number of weights and biases.
  int get parameterCount => _layers.fold(0, (a, l) => a + l.params);

  /// Runs the network on [x] (`x[channel][time]`, every channel the same
  /// length). Returns the flattened last tensor: one value per frame for a
  /// per-frame model, one per class for a classifier.
  List<double> run(List<List<double>> x) => _forward(x, stopAfterGap: false);

  /// Runs the network up to and including its `gap` layer and returns that
  /// vector (the embedding a classifier head works on). Throws if the model
  /// has no `gap` layer.
  List<double> embed(List<List<double>> x) => _forward(x, stopAfterGap: true);

  /// Weights of the last `linear` layer: `w[out * inCh + in]` and `b[out]`
  /// (copies). Used by personalisation to rebuild the head's logits.
  ({Float64List w, Float64List b, int inCh, int outCh}) get head {
    final l = _layers.lastWhere((l) => l.type == 'linear');
    return (
      w: Float64List.fromList(l.w),
      b: Float64List.fromList(l.b),
      inCh: l.inCh,
      outCh: l.outCh,
    );
  }

  List<double> _forward(List<List<double>> x, {required bool stopAfterGap}) {
    final t0 = x.first.length;
    var cur = _Tensor(x.length, t0, Float64List(x.length * t0));
    for (var c = 0; c < x.length; c++) {
      if (x[c].length != t0) {
        throw ArgumentError('channels differ in length');
      }
      for (var t = 0; t < t0; t++) {
        cur.data[c * t0 + t] = x[c][t];
      }
    }
    var sawGap = false;
    for (final l in _layers) {
      cur = l.apply(cur);
      if (stopAfterGap && l.type == 'gap') {
        sawGap = true;
        break;
      }
    }
    if (stopAfterGap && !sawGap) {
      throw StateError('model has no gap layer');
    }
    return cur.data;
  }
}

class _Tensor {
  _Tensor(this.c, this.t, this.data);
  final int c;
  final int t;
  final Float64List data;
}

class _Layer {
  _Layer(
    this.type, {
    this.inCh = 0,
    this.outCh = 0,
    this.k = 0,
    this.dilation = 1,
    Float64List? w,
    Float64List? b,
  }) : w = w ?? Float64List(0),
       b = b ?? Float64List(0);

  factory _Layer.fromJson(Map l) {
    final type = l['type'] as String;
    switch (type) {
      case 'conv1d':
        final o = l['out'] as int;
        final i = l['in'] as int;
        final k = l['k'] as int;
        final w = Float64List(o * i * k);
        var p = 0;
        for (final oc in l['w'] as List) {
          for (final ic in oc as List) {
            for (final v in ic as List) {
              w[p++] = (v as num).toDouble();
            }
          }
        }
        return _Layer(
          type,
          inCh: i,
          outCh: o,
          k: k,
          dilation: l['dilation'] as int,
          w: w,
          b: _vec(l['b']),
        );
      case 'linear':
        final o = l['out'] as int;
        final i = l['in'] as int;
        final w = Float64List(o * i);
        var p = 0;
        for (final row in l['w'] as List) {
          for (final v in row as List) {
            w[p++] = (v as num).toDouble();
          }
        }
        return _Layer(type, inCh: i, outCh: o, w: w, b: _vec(l['b']));
      case 'maxpool':
        return _Layer(type, k: l['k'] as int);
      case 'relu' || 'gap' || 'sigmoid' || 'softmax':
        return _Layer(type);
      default:
        throw FormatException('unknown layer type $type');
    }
  }

  static Float64List _vec(Object? v) =>
      Float64List.fromList([for (final x in v as List) (x as num).toDouble()]);

  final String type;
  final int inCh;
  final int outCh;
  final int k;
  final int dilation;
  final Float64List w;
  final Float64List b;

  int get params => w.length + b.length;

  _Tensor apply(_Tensor x) {
    switch (type) {
      case 'conv1d':
        return _conv(x);
      case 'relu':
        final out = Float64List(x.data.length);
        for (var i = 0; i < out.length; i++) {
          out[i] = x.data[i] > 0 ? x.data[i] : 0;
        }
        return _Tensor(x.c, x.t, out);
      case 'maxpool':
        final t = x.t ~/ k;
        final out = Float64List(x.c * t);
        for (var c = 0; c < x.c; c++) {
          for (var i = 0; i < t; i++) {
            var m = x.data[c * x.t + i * k];
            for (var j = 1; j < k; j++) {
              final v = x.data[c * x.t + i * k + j];
              if (v > m) m = v;
            }
            out[c * t + i] = m;
          }
        }
        return _Tensor(x.c, t, out);
      case 'gap':
        final out = Float64List(x.c);
        for (var c = 0; c < x.c; c++) {
          var s = 0.0;
          for (var i = 0; i < x.t; i++) {
            s += x.data[c * x.t + i];
          }
          out[c] = s / x.t;
        }
        return _Tensor(x.c, 1, out);
      case 'linear':
        final out = Float64List(outCh);
        for (var o = 0; o < outCh; o++) {
          var s = b[o];
          for (var i = 0; i < inCh; i++) {
            s += w[o * inCh + i] * x.data[i];
          }
          out[o] = s;
        }
        return _Tensor(outCh, 1, out);
      case 'sigmoid':
        final out = Float64List(x.data.length);
        for (var i = 0; i < out.length; i++) {
          out[i] = 1 / (1 + math.exp(-x.data[i]));
        }
        return _Tensor(x.c, x.t, out);
      case 'softmax':
        var m = x.data[0];
        for (final v in x.data) {
          if (v > m) m = v;
        }
        final out = Float64List(x.data.length);
        var s = 0.0;
        for (var i = 0; i < out.length; i++) {
          out[i] = math.exp(x.data[i] - m);
          s += out[i];
        }
        for (var i = 0; i < out.length; i++) {
          out[i] /= s;
        }
        return _Tensor(x.c, x.t, out);
    }
    throw StateError('unreachable layer $type');
  }

  _Tensor _conv(_Tensor x) {
    final t = x.t;
    final pad = dilation * (k - 1) ~/ 2;
    final out = Float64List(outCh * t);
    for (var o = 0; o < outCh; o++) {
      final base = o * t;
      for (var i = 0; i < t; i++) {
        out[base + i] = b[o];
      }
      for (var ic = 0; ic < inCh; ic++) {
        final xo = ic * t;
        for (var j = 0; j < k; j++) {
          final wv = w[(o * inCh + ic) * k + j];
          final shift = j * dilation - pad;
          final lo = shift < 0 ? -shift : 0;
          final hi = shift > 0 ? t - shift : t;
          for (var i = lo; i < hi; i++) {
            out[base + i] += wv * x.data[xo + i + shift];
          }
        }
      }
    }
    return _Tensor(outCh, t, out);
  }
}
