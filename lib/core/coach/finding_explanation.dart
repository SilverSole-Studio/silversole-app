import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// Graded weeks in a row from which "already N weeks" is added to a basis.
const explanationMinWeeks = 2;

/// What a [FocusFinding] was judged from, as a sentence still to be
/// translated: [translationKey] in `strings.csv` with [args] as named
/// arguments (`{value}`, `{baseline}`, …), plus an optional "already N weeks"
/// tail ([weeksKey], same [args]).
///
/// Pure data: only the wearer's own numbers (this week against their usual),
/// never a judgement about health.
class FindingExplanation {
  const FindingExplanation({
    required this.translationKey,
    required this.args,
    this.weeksKey,
  });

  final String translationKey;

  /// Named arguments, already formatted (thousands separators, decimals).
  final Map<String, String> args;

  /// Key of the "已經 N 週" tail; null when it was only low this week.
  final String? weeksKey;

  /// Every key this explanation needs, for tests.
  List<String> get keys => [translationKey, ?weeksKey];

  @override
  String toString() => 'FindingExplanation($translationKey, $args, $weeksKey)';
}

/// The basis of [finding] as a sentence-to-be, or null when the numbers it
/// needs are missing (a weekly measure with no value or usual; the foot check
/// with no record or no forefoot share). A pure function.
///
/// Formats follow the analysis page: stride variation and both-feet time to
/// one decimal percent, left-right balance to a whole percent, cadence and
/// daily steps whole (steps with thousands separators). A measure that moved
/// the other way from what the finding expects is still worded as it moved.
///
/// - Weekly measures: this week's value, the wearer's usual (the baseline the
///   grade used) and the difference, plus the run of weeks in a row.
/// - [FocusArea.rearfootHeavy]: the day and heel share of [footCheck].
FindingExplanation? explainFinding(
  FocusFinding finding, {
  FootCheckRecord? footCheck,
}) {
  if (finding.area == FocusArea.rearfootHeavy) {
    return _footCheck(footCheck);
  }
  final metric = finding.metric;
  final value = finding.value;
  final baseline = finding.baseline;
  if (metric == null || value == null || baseline == null) return null;
  if (!value.isFinite || !baseline.isFinite) return null;

  final weeksKey = finding.weeksLow >= explanationMinWeeks
      ? 'explain_weeks'
      : null;
  final weeks = '${finding.weeksLow}';
  final raw = value - baseline;
  // A measure with no change at all is worded the way it would have to move
  // to be flagged.
  final up = raw == 0 ? _lowerIsBetter.contains(metric) : raw > 0;
  final dir = up ? 'up' : 'down';

  FindingExplanation make(String key, Map<String, String> args) =>
      FindingExplanation(
        translationKey: key,
        args: {...args, 'weeks': weeks},
        weeksKey: weeksKey,
      );

  switch (metric) {
    case MobilityMetric.dailySteps:
      if (baseline <= 0) return null;
      final tenths = (raw.abs() / baseline * 10).round();
      final shown = {
        'value': formatSteps(value),
        'baseline': formatSteps(baseline),
      };
      if (tenths >= 1) {
        return make('explain_steps_$dir', {
          ...shown,
          'tenths': '$tenths',
          'pct': '${tenths * 10}',
        });
      }
      final diff = (raw.abs()).round().clamp(1, 1 << 30);
      return make('explain_steps_${dir}_few', {
        ...shown,
        'diff': formatSteps(diff.toDouble()),
      });
    case MobilityMetric.cadence:
      final v = value.round(), b = baseline.round();
      return make('explain_cadence_$dir', {
        'value': '$v',
        'baseline': '$b',
        'diff': '${(v - b).abs().clamp(1, 1 << 30)}',
      });
    case MobilityMetric.symmetry:
      final v = (value * 100).round(), b = (baseline * 100).round();
      return make('explain_symmetry_$dir', {
        'value': '$v',
        'baseline': '$b',
        'diff': '${(v - b).abs().clamp(1, 1 << 30)}',
      });
    case MobilityMetric.strideVariation:
      return make('explain_stride_cv_$dir', _tenthsPercent(value, baseline));
    case MobilityMetric.doubleSupport:
      return make(
        'explain_double_support_$dir',
        _tenthsPercent(value, baseline),
      );
  }
}

const _lowerIsBetter = {
  MobilityMetric.strideVariation,
  MobilityMetric.doubleSupport,
};

/// Both fractions as percent to one decimal, and their difference worked out
/// from those shown figures so the sentence adds up.
Map<String, String> _tenthsPercent(double value, double baseline) {
  final v = (value * 1000).round(), b = (baseline * 1000).round();
  final diff = (v - b).abs().clamp(1, 1 << 30);
  return {
    'value': (v / 10).toStringAsFixed(1),
    'baseline': (b / 10).toStringAsFixed(1),
    'diff': (diff / 10).toStringAsFixed(1),
  };
}

FindingExplanation? _footCheck(FootCheckRecord? check) {
  final fore = check?.foreRatio;
  if (check == null || fore == null || !fore.isFinite) return null;
  final day = check.takenAt;
  return FindingExplanation(
    translationKey: 'explain_foot_rear',
    args: {
      'date': '${day.month}/${day.day}',
      'rear': '${((1 - fore) * 100).round()}',
    },
  );
}

/// [steps] as a whole number with thousands separators: 2850 → "2,850".
String formatSteps(double steps) {
  final digits = steps.round().abs().toString();
  final out = StringBuffer(steps.round() < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
