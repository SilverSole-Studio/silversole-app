import 'dart:convert';
import 'dart:math' as math;

/// Per-wearer adjustment of the activity CNN's last layer ("prototype shift").
///
/// The CNN's convolution layers stay frozen. Each class has a prototype `m_c`
/// (mean embedding of the training windows, shipped next to the model in
/// `assets/models/activity_cnn_v1_proto.json`) and the wearer's own windows pull
/// it to `m'_c`:
///
///     m'_c = (k0 m_c + S_cal + ws S_self) / (k0 + n_cal + ws n_self)
///
/// where `S_cal` / `n_cal` are the sum / count of embeddings of windows with a
/// **known** action (see "Where labels come from") and `S_self` / `n_self` those
/// of confident self-labelled windows. The shift is clipped to [maxShift]
/// standard deviations (RMS over dimensions). The base logits then get the
/// change in Gaussian log-likelihood:
///
///     logit'_c = logit_c + lam * sum_d ((z - m)^2 - (z - m')^2) / (2 var_d)
///
/// With no data, `m' = m` and the output is exactly the base model's, and
/// [reset] returns to that. State is 6 x 48 sums and counts (a few KB of JSON).
///
/// Same arithmetic as `ProtoHead` in `silversole-ml/ssml/personal.py`;
/// `test/personal_test.dart` replays a recorded run and agrees to 1e-6.
///
/// Where labels come from (the caller's job, nothing here is connected yet):
/// - The 體適能小測驗 on branch `feat/ai-coach` (`lib/core/fitness/`): the
///   "sit 3 s" and "stand 3 s" prompts before a test give sit / stand windows,
///   the 30-second chair stand alternates the two (label by the phase the
///   screen is prompting), and the 2-minute march in place gives walk windows.
///   Slice the sole stream into 2 s windows with a 1 s step, scale each frame
///   with `OnlineQuantileNorm`, run `ConvNet.embed` on the window and call
///   [addKnown] with the class index (0 sit, 1 stand, 2 walk).
/// - 銀足樂齡 class segments that show a named movement can feed [addKnown]
///   the same way.
/// - Everyday wear: call [observe] with each window's embedding and base
///   logits; it takes only windows the personalised model is very sure of.
///
/// Expect this to help sit / stand / walk and to leave upstairs / downstairs /
/// other alone (they never get labelled data); see
/// `silversole-ml/reports/personal_cv.json` for measured numbers. Trained on
/// young and mixed-age adults, not validated on people over 65 or on the real
/// insole.
class PersonalHead {
  PersonalHead({
    required this.baseModelId,
    required List<List<double>> prototypes,
    required List<double> variance,
    this.k0 = 5,
    this.lam = 0.05,
    this.selfWeight = 0.5,
    this.maxShift = 1.5,
    this.confidence = 0.95,
    this.gate = 2,
    this.selfCap = 300,
    this.selfClasses = const {0, 1},
  }) : _m = [for (final r in prototypes) List.of(r)],
       _var = [for (final v in variance) v < 1e-6 ? 1e-6 : v] {
    final k = _m.length;
    final d = _var.length;
    _ncal = List.filled(k, 0);
    _nself = List.filled(k, 0);
    _scal = [for (var i = 0; i < k; i++) List.filled(d, 0.0)];
    _sself = [for (var i = 0; i < k; i++) List.filled(d, 0.0)];
    _mp = [for (final r in _m) List.of(r)];
  }

  /// Reads `assets/models/activity_cnn_v1_proto.json` (`baseModelId`,
  /// `prototypes[class][dim]`, `variance[dim]`). The hyper-parameters keep the
  /// values chosen in `silversole-ml/reports/personal_cv.json`.
  factory PersonalHead.fromAssetJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    return PersonalHead(
      baseModelId: m['baseModelId'] as String,
      prototypes: [
        for (final r in m['prototypes'] as List)
          [for (final x in r as List) (x as num).toDouble()],
      ],
      variance: [for (final x in m['variance'] as List) (x as num).toDouble()],
    );
  }

  /// Which base model the prototypes belong to. A saved state with another id
  /// is thrown away (see `PersonalStore`).
  final String baseModelId;

  final double k0;
  final double lam;
  final double selfWeight;
  final double maxShift;

  /// A window is self-labelled only if the personalised model's top
  /// probability is above this...
  final double confidence;

  /// ...its embedding is within this mean squared sigma distance of the base
  /// prototype of that class...
  final double gate;

  /// ...and fewer than this many self-labelled windows are already in the class.
  final int selfCap;

  /// Only these classes may self-label (default sit and stand). Letting walk
  /// in made things worse in the experiments: confident "walk" windows
  /// include jogging and fidgeting, which pulled the walk prototype off.
  final Set<int> selfClasses;

  final List<List<double>> _m;
  final List<double> _var;
  late final List<int> _ncal;
  late final List<int> _nself;
  late final List<List<double>> _scal;
  late final List<List<double>> _sself;
  late List<List<double>> _mp;

  int get classes => _m.length;
  int get dims => _var.length;

  /// Known-action windows added per class.
  List<int> get knownCounts => List.unmodifiable(_ncal);

  /// Self-labelled windows added per class.
  List<int> get selfCounts => List.unmodifiable(_nself);

  /// True once any window has been added.
  bool get isPersonalised =>
      _ncal.any((n) => n > 0) || _nself.any((n) => n > 0);

  /// Forget everything the wearer taught it; back to the base model.
  void reset() {
    for (var c = 0; c < classes; c++) {
      _ncal[c] = 0;
      _nself[c] = 0;
      for (var d = 0; d < dims; d++) {
        _scal[c][d] = 0;
        _sself[c][d] = 0;
      }
    }
    _refresh();
  }

  /// A window whose action is known for sure (class index [c]).
  void addKnown(List<double> z, int c) => _add(z, c, self: false);

  void _add(List<double> z, int c, {required bool self}) {
    final s = self ? _sself[c] : _scal[c];
    for (var d = 0; d < dims; d++) {
      s[d] += z[d];
    }
    if (self) {
      _nself[c]++;
    } else {
      _ncal[c]++;
    }
    _refresh();
  }

  void _refresh() {
    for (var c = 0; c < classes; c++) {
      final den = k0 + _ncal[c] + selfWeight * _nself[c];
      final mp = List<double>.filled(dims, 0);
      var ss = 0.0;
      for (var d = 0; d < dims; d++) {
        mp[d] = (k0 * _m[c][d] + _scal[c][d] + selfWeight * _sself[c][d]) / den;
        final diff = mp[d] - _m[c][d];
        ss += diff * diff / _var[d];
      }
      final rms = math.sqrt(ss / dims);
      if (rms > maxShift) {
        final sc = maxShift / (rms > 1e-12 ? rms : 1e-12);
        for (var d = 0; d < dims; d++) {
          mp[d] = _m[c][d] + (mp[d] - _m[c][d]) * sc;
        }
      }
      _mp[c] = mp;
    }
  }

  /// Personalised logits for one window: [z] is the embedding
  /// (`ConvNet.embed`), [logits] the base model's logits for it.
  List<double> adjust(List<double> z, List<double> logits) {
    final out = List<double>.of(logits);
    for (var c = 0; c < classes; c++) {
      var t = 0.0;
      for (var d = 0; d < dims; d++) {
        t +=
            (2 * z[d] - _m[c][d] - _mp[c][d]) *
            (_mp[c][d] - _m[c][d]) /
            (2 * _var[d]);
      }
      out[c] += lam * t;
    }
    return out;
  }

  /// Class probabilities after personalisation.
  List<double> probabilities(List<double> z, List<double> logits) =>
      softmax(adjust(z, logits));

  /// Self-labelling for everyday wear: takes the window as an extra sample of
  /// its predicted class when it is safe to (see [confidence], [gate],
  /// [selfCap]). Call it **after** using the window's prediction, so a window
  /// never labels itself before it is judged. Returns whether it was used.
  bool observe(List<double> z, List<double> logits) {
    final p = probabilities(z, logits);
    var c = 0;
    for (var i = 1; i < p.length; i++) {
      if (p[i] > p[c]) c = i;
    }
    if (p[c] < confidence || _nself[c] >= selfCap) return false;
    if (!selfClasses.contains(c)) return false;
    var s = 0.0;
    for (var d = 0; d < dims; d++) {
      final diff = z[d] - _m[c][d];
      s += diff * diff / _var[d];
    }
    if (s / dims > gate) return false;
    _add(z, c, self: true);
    return true;
  }

  static List<double> softmax(List<double> l) {
    var m = l[0];
    for (final v in l) {
      if (v > m) m = v;
    }
    final e = [for (final v in l) math.exp(v - m)];
    final s = e.fold(0.0, (a, b) => a + b);
    return [for (final v in e) v / s];
  }

  /// Everything learned so far; [loadState] reads it back.
  Map<String, dynamic> stateToJson() => {
    'baseModelId': baseModelId,
    'ncal': _ncal,
    'nself': _nself,
    'scal': _scal,
    'sself': _sself,
  };

  /// Restores [stateToJson] output. Returns false (and leaves the head as it
  /// was) if it belongs to another base model or has the wrong shape.
  bool loadState(Map<String, dynamic> j) {
    if (j['baseModelId'] != baseModelId) return false;
    List<List<double>> mat(Object? v) => [
      for (final r in v as List)
        [for (final x in r as List) (x as num).toDouble()],
    ];
    final ncal = [for (final x in j['ncal'] as List) (x as num).toInt()];
    final nself = [for (final x in j['nself'] as List) (x as num).toInt()];
    final scal = mat(j['scal']);
    final sself = mat(j['sself']);
    if (ncal.length != classes ||
        nself.length != classes ||
        scal.length != classes ||
        sself.length != classes ||
        scal.any((r) => r.length != dims) ||
        sself.any((r) => r.length != dims)) {
      return false;
    }
    for (var c = 0; c < classes; c++) {
      _ncal[c] = ncal[c];
      _nself[c] = nself[c];
      for (var d = 0; d < dims; d++) {
        _scal[c][d] = scal[c][d];
        _sself[c][d] = sself[c][d];
      }
    }
    _refresh();
    return true;
  }
}
