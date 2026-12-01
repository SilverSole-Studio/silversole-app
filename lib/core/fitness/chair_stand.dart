import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

class ChairStandConfig {
  const ChairStandConfig({
    this.standFraction = 0.8,
    this.minGap = 0.1,
    this.maxSitRatio = 0.6,
    this.minDelta = 200,
    this.dropoutGap = const Duration(milliseconds: 1500),
  });

  /// Load back to this share of the standing reference counts as stood up.
  final double standFraction;

  /// The sit-back line is the sit/stand midpoint, but never closer than this
  /// to [standFraction] (the hysteresis).
  final double minGap;

  /// Sitting load above this share of standing load: the two cannot be told
  /// apart, so the reference is refused.
  final double maxSitRatio;

  /// Smallest raw-count difference between standing and sitting.
  final int minDelta;

  /// A silence longer than this is a dropout; the counter re-reads the pose
  /// without counting.
  final Duration dropoutGap;
}

enum ChairStandProblem { noData, tooLittleChange }

/// Each foot's sitting and standing load, measured before the 30 seconds.
class ChairStandReference {
  const ChairStandReference({required this.sit, required this.stand});

  final Map<FootSide, double> sit;
  final Map<FootSide, double> stand;

  Set<FootSide> get feet => stand.keys.toSet();

  /// Measures from the sit-still and stand-still readings. A foot whose
  /// standing load is not clearly above its sitting load is left out; none
  /// left is a problem.
  static ({ChairStandReference? reference, ChairStandProblem? problem})
  measure({
    required List<SoleReading> sitting,
    required List<SoleReading> standing,
    ChairStandConfig config = const ChairStandConfig(),
  }) {
    final sit = medianLoads(sitting);
    final stand = medianLoads(standing);
    final feet = sit.keys.where(stand.containsKey).toList();
    if (feet.isEmpty) {
      return (reference: null, problem: ChairStandProblem.noData);
    }
    final okSit = <FootSide, double>{};
    final okStand = <FootSide, double>{};
    for (final f in feet) {
      final s = sit[f]!;
      final t = stand[f]!;
      if (t - s >= config.minDelta && t > 0 && s / t <= config.maxSitRatio) {
        okSit[f] = s;
        okStand[f] = t;
      }
    }
    if (okStand.isEmpty) {
      return (reference: null, problem: ChairStandProblem.tooLittleChange);
    }
    return (
      reference: ChairStandReference(sit: okSit, stand: okStand),
      problem: null,
    );
  }
}

/// Counts sit-to-full-stand repetitions.
///
/// The load of the feet with fresh data is compared with the standing
/// reference of the same feet, so one sole dropping out mid-test does not
/// shift the scale. Stood up = at or above [ChairStandConfig.standFraction];
/// sat back = at or below the sit/stand midpoint. Only a rise after a sit-back
/// counts, so jitter near one line cannot count twice.
class ChairStandCounter {
  ChairStandCounter(this.reference, [this.config = const ChairStandConfig()])
    : _tracker = FootLoadTracker(staleAfter: config.dropoutGap);

  final ChairStandReference reference;
  final ChairStandConfig config;
  final FootLoadTracker _tracker;

  int count = 0;
  int dropouts = 0;

  /// Null until the pose is read (start, or after a dropout).
  bool? _standing;
  DateTime? _last;

  bool get standing => _standing ?? false;

  void add(SoleReading r) {
    final last = _last;
    if (last != null && r.at.difference(last) > config.dropoutGap) {
      dropouts++;
      _standing = null;
      _tracker.clear();
    }
    _last = r.at;
    if (!reference.stand.containsKey(r.foot)) return;
    _tracker.update(r);

    var load = 0.0;
    var stand = 0.0;
    var sit = 0.0;
    for (final f in reference.stand.keys) {
      final l = _tracker.loadOf(f, r.at);
      if (l == null) continue;
      load += l;
      stand += reference.stand[f]!;
      sit += reference.sit[f]!;
    }
    if (stand <= 0) return;
    final ratio = load / stand;
    final mid = (sit / stand + 1) / 2;
    final cap = config.standFraction - config.minGap;
    final down = mid < cap ? mid : cap;

    final cur = _standing;
    if (cur == null) {
      _standing = ratio >= config.standFraction;
    } else if (!cur && ratio >= config.standFraction) {
      _standing = true;
      count++;
    } else if (cur && ratio <= down) {
      _standing = false;
    }
  }
}

/// Repetitions in [readings] from [start] for [limit] (default 30 s).
({int count, int dropouts}) countChairStands(
  ChairStandReference reference,
  List<SoleReading> readings, {
  required DateTime start,
  Duration limit = const Duration(seconds: 30),
  ChairStandConfig config = const ChairStandConfig(),
}) {
  final c = ChairStandCounter(reference, config);
  final end = start.add(limit);
  for (final r in readings) {
    if (r.at.isBefore(start) || r.at.isAfter(end)) continue;
    c.add(r);
  }
  return (count: c.count, dropouts: c.dropouts);
}
