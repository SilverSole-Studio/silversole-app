import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/core/gait/step_detector.dart';
import 'package:silversole/shared/models/foot_side.dart';

/// Counts one foot's landings with the same [StepDetector] the gait pipeline
/// uses (no thresholds of its own). A step counts when its contact ends
/// inside the window.
class MarchCounter {
  MarchCounter({required this.foot, this.start, this.limit})
    : _detector = StepDetector();

  final FootSide foot;
  final DateTime? start;
  final Duration? limit;
  final StepDetector _detector;

  int count = 0;

  void add(SoleReading r) {
    if (r.foot != foot) return;
    final c = _detector.add(r.at, r.pressure);
    if (c == null) return;
    final s = start;
    if (s != null && c.end.isBefore(s)) return;
    if (s != null && limit != null && c.end.isAfter(s.add(limit!))) return;
    count++;
  }
}

/// Landings of [foot] in [readings] from [start] for [limit] (default 2 min).
int countMarchSteps(
  List<SoleReading> readings, {
  required FootSide foot,
  required DateTime start,
  Duration limit = const Duration(minutes: 2),
}) {
  final c = MarchCounter(foot: foot, start: start, limit: limit);
  for (final r in readings) {
    c.add(r);
  }
  return c.count;
}
