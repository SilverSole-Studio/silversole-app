/// The three fitness mini tests.
enum FitnessTest {
  chairStand('chair_stand', hasNorms: true),
  oneLegStand('one_leg_stand', hasNorms: false),
  march('march_2min', hasNorms: true);

  const FitnessTest(this.wire, {required this.hasNorms});

  /// Stored and used in the norms file.
  final String wire;

  /// Whether a same-age reference exists for this test in this version.
  /// 開眼單足立 has none (no reliable source), so it is compared with the
  /// person's own records only.
  final bool hasNorms;

  static FitnessTest? fromWire(Object? v) {
    for (final t in values) {
      if (t.wire == v) return t;
    }
    return null;
  }
}

/// Optional, kept on the phone only.
enum FitnessSex {
  male('male'),
  female('female'),
  undisclosed('undisclosed');

  const FitnessSex(this.wire);

  final String wire;

  static FitnessSex? fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// Which foot a result was measured on.
enum MeasuredFoot {
  left,
  right,
  both,
  unknown;

  static MeasuredFoot fromWire(Object? v) {
    for (final f in values) {
      if (f.name == v) return f;
    }
    return unknown;
  }
}
