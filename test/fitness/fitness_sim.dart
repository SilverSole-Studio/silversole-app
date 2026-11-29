import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

final t0 = DateTime(2026, 11, 29, 10);

/// Readings at 50 Hz from [from] to [to] (ms after [t0]) for [feet]; [load]
/// gives a foot's total load at a time in ms. Times in [gaps] (ms ranges) are
/// left out, like a link drop.
List<SoleReading> series({
  required int from,
  required int to,
  required int Function(int ms, FootSide foot) load,
  Set<FootSide> feet = const {FootSide.left, FootSide.right},
  List<(int, int)> gaps = const [],
  int step = 20,
}) {
  final out = <SoleReading>[];
  for (var ms = from; ms < to; ms += step) {
    if (gaps.any((g) => ms >= g.$1 && ms < g.$2)) continue;
    for (final f in feet) {
      final l = load(ms, f);
      final per = (l / 3).round();
      out.add(
        SoleReading(
          at: t0.add(Duration(milliseconds: ms)),
          foot: f,
          pressure: [per, per, per],
        ),
      );
    }
  }
  return out;
}

/// A chair-stand wave: a rep every 3 s (sit, rise, stand, sit back).
int chairWave(int ms) {
  const sit = 400;
  const stand = 1800;
  final p = ms % 3000;
  if (p < 1000) return sit;
  if (p < 1500) return sit + (stand - sit) * (p - 1000) ~/ 500;
  if (p < 2500) return stand;
  return stand - (stand - sit) * (p - 2500) ~/ 500;
}
