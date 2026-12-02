import 'package:silversole/core/gait/mobility_grade.dart';

/// What the wearer can practise more, worked out from their own record.
///
/// These are training themes, not health findings: each one says "this is
/// worth a few more rounds of the right game", never that something is wrong.
/// The wording the screens show lives in `strings.csv` under [translationKey].
enum FocusArea {
  /// Daily steps are lower than the wearer's usual.
  walkMore('focus_area_walk_more', [MobilityMetric.dailySteps]),

  /// Stride time varies more than usual, or cadence is slower than usual.
  rhythm('focus_area_rhythm', [
    MobilityMetric.strideVariation,
    MobilityMetric.cadence,
  ]),

  /// Left and right stance times are further apart than usual.
  leftRight('focus_area_left_right', [MobilityMetric.symmetry]),

  /// Both feet are down together for longer than usual.
  steadiness('focus_area_steadiness', [MobilityMetric.doubleSupport]),

  /// The latest foot check put more of the load on the heel than the
  /// front-to-back band allows. Comes from the foot check, not from the
  /// weekly grades, so it has no [metrics].
  rearfootHeavy('focus_area_rearfoot_heavy', []);

  const FocusArea(this.translationKey, this.metrics);

  /// Key in `strings.csv`.
  final String translationKey;

  /// The weekly measures this area is judged by; empty for [rearfootHeavy].
  final List<MobilityMetric> metrics;

  /// The area a weekly measure belongs to.
  static FocusArea forMetric(MobilityMetric metric) => switch (metric) {
    MobilityMetric.dailySteps => walkMore,
    MobilityMetric.cadence || MobilityMetric.strideVariation => rhythm,
    MobilityMetric.symmetry => leftRight,
    MobilityMetric.doubleSupport => steadiness,
  };
}
