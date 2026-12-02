/// Streaming quantile estimate in constant memory (five markers), the P²
/// algorithm of Jain & Chlamtac, "The P² algorithm for dynamic calculation of
/// quantiles and histograms without storing observations", CACM 28(10), 1985.
///
/// Plain double arithmetic in a fixed order; `silversole-ml/ssml/personal.py`
/// runs the same steps, and `test/personal_test.dart` checks the two agree.
class P2Quantile {
  P2Quantile(this.p)
    : _np = [1.0, 1 + 2 * p, 1 + 4 * p, 3 + 2 * p, 5.0],
      _dn = [0.0, p / 2, p, (1 + p) / 2, 1.0];

  factory P2Quantile.fromJson(Map<String, dynamic> j) {
    final r = P2Quantile((j['p'] as num).toDouble());
    r.count = j['count'] as int;
    r._q
      ..clear()
      ..addAll(_nums(j['q']));
    final n = _nums(j['n']);
    final np = _nums(j['np']);
    for (var i = 0; i < 5; i++) {
      r._n[i] = n[i];
      r._np[i] = np[i];
    }
    return r;
  }

  static List<double> _nums(Object? v) => [
    for (final x in v as List) (x as num).toDouble(),
  ];

  /// The quantile this tracks, 0..1.
  final double p;

  /// Observations seen.
  int count = 0;

  final List<double> _q = [];
  final List<double> _n = [1.0, 2.0, 3.0, 4.0, 5.0];
  final List<double> _np;
  final List<double> _dn;

  void add(double x) {
    count++;
    if (_q.length < 5) {
      _q.add(x);
      if (_q.length == 5) _q.sort();
      return;
    }
    final q = _q;
    final n = _n;
    int k;
    if (x < q[0]) {
      q[0] = x;
      k = 0;
    } else if (x < q[1]) {
      k = 0;
    } else if (x < q[2]) {
      k = 1;
    } else if (x < q[3]) {
      k = 2;
    } else if (x <= q[4]) {
      k = 3;
    } else {
      q[4] = x;
      k = 3;
    }
    for (var i = k + 1; i < 5; i++) {
      n[i] += 1.0;
    }
    for (var i = 0; i < 5; i++) {
      _np[i] += _dn[i];
    }
    for (var i = 1; i <= 3; i++) {
      final d = _np[i] - n[i];
      if ((d >= 1 && n[i + 1] - n[i] > 1) ||
          (d <= -1 && n[i - 1] - n[i] < -1)) {
        final s = d > 0 ? 1.0 : -1.0;
        final qp =
            q[i] +
            s /
                (n[i + 1] - n[i - 1]) *
                ((n[i] - n[i - 1] + s) * (q[i + 1] - q[i]) / (n[i + 1] - n[i]) +
                    (n[i + 1] - n[i] - s) *
                        (q[i] - q[i - 1]) /
                        (n[i] - n[i - 1]));
        if (q[i - 1] < qp && qp < q[i + 1]) {
          q[i] = qp;
        } else {
          final j = i + s.toInt();
          q[i] = q[i] + s * (q[j] - q[i]) / (n[j] - n[i]);
        }
        n[i] += s;
      }
    }
  }

  /// Current estimate; 0 before the first observation.
  double get value {
    if (_q.length < 5) {
      if (_q.isEmpty) return 0.0;
      final s = [..._q]..sort();
      final i = (p * s.length).toInt();
      return s[i < s.length - 1 ? i : s.length - 1];
    }
    return _q[2];
  }

  Map<String, dynamic> toJson() => {
    'p': p,
    'count': count,
    'q': _q,
    'n': _n,
    'np': _np,
  };
}
