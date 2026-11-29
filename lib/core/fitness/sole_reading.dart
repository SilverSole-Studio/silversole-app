import 'package:silversole/shared/models/foot_side.dart';

/// One raw pressure packet of one foot, stamped with the phone clock.
///
/// The fitness counters take these (not widgets, not streams) so they can be
/// tested with synthetic data.
class SoleReading {
  const SoleReading({
    required this.at,
    required this.foot,
    required this.pressure,
  });

  final DateTime at;
  final FootSide foot;

  /// The three FSR channels, as `SoleSample.data.pressure`.
  final List<int> pressure;

  /// Total load of the three sensors.
  int get load => pressure.fold<int>(0, (sum, p) => sum + p);
}

/// The latest reading of each foot, forgotten once it is [staleAfter] old.
class FootLoadTracker {
  FootLoadTracker({this.staleAfter = const Duration(milliseconds: 1500)});

  final Duration staleAfter;
  final _last = <FootSide, ({DateTime at, int load})>{};

  void update(SoleReading r) => _last[r.foot] = (at: r.at, load: r.load);

  /// The foot's load, or null when nothing came within [maxAge] (default
  /// [staleAfter]) of [now].
  int? loadOf(FootSide foot, DateTime now, {Duration? maxAge}) {
    final v = _last[foot];
    if (v == null) return null;
    if (now.difference(v.at) > (maxAge ?? staleAfter)) return null;
    return v.load;
  }

  /// When [foot] was last heard, or null.
  DateTime? lastAt(FootSide foot) => _last[foot]?.at;

  void clear() => _last.clear();
}

/// Median of [values]; null when empty.
double? medianOf(List<int> values) {
  if (values.isEmpty) return null;
  final s = [...values]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m].toDouble() : (s[m - 1] + s[m]) / 2;
}

/// Per-foot median load of [readings], skipping the first [settle] after the
/// first reading (the wearer is still settling). A foot needs at least
/// [minReadings] to count.
Map<FootSide, double> medianLoads(
  List<SoleReading> readings, {
  Duration settle = const Duration(milliseconds: 500),
  int minReadings = 10,
}) {
  if (readings.isEmpty) return const {};
  final from = readings.first.at.add(settle);
  final byFoot = <FootSide, List<int>>{};
  for (final r in readings) {
    if (r.at.isBefore(from)) continue;
    (byFoot[r.foot] ??= []).add(r.load);
  }
  return {
    for (final e in byFoot.entries)
      if (e.value.length >= minReadings) e.key: medianOf(e.value)!,
  };
}
