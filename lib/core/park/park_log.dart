import 'dart:convert';

import 'package:silversole/core/gait/daily_gait.dart';

/// Days of 晨操 records kept, counting the newest one.
const parkLogDays = 90;

/// Most 坐下站起 in 30 seconds the app believes.
const maxParkChairStands = 100;

/// Longest 單腳站 the game times: it stops counting at 30 seconds.
const maxParkOneLegSeconds = 30.0;

final _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// What 公園晨操 measured on one day. A field is null when it was not measured
/// that day (the game only sends what it got).
class ParkRecord {
  const ParkRecord({
    required this.date,
    this.chairStands,
    this.oneLegLeft,
    this.oneLegRight,
  });

  /// The local calendar day, `yyyy-MM-dd` (the game sends the Taiwan date).
  final String date;

  /// Sit-to-stands in 30 seconds.
  final int? chairStands;

  /// Seconds on one foot, left and right (at most [maxParkOneLegSeconds]).
  final double? oneLegLeft;
  final double? oneLegRight;

  bool get hasOneLeg => oneLegLeft != null || oneLegRight != null;
  bool get isEmpty => chairStands == null && !hasOneLeg;

  /// The `park` field of a `gameActivity` payload:
  /// `{date, chairStands, oneLeg: {left, right}, source}`. Null when it is not
  /// that shape, the date is not a real day, or nothing valid was measured. A
  /// single bad number (negative, past its cap, not a number) is dropped and
  /// the rest is kept.
  static ParkRecord? tryParse(Object? park) {
    if (park is! Map) return null;
    final date = park['date'];
    if (date is! String || !_validDate(date)) return null;
    final oneLeg = park['oneLeg'];
    final record = ParkRecord(
      date: date,
      chairStands: _chair(park['chairStands']),
      oneLegLeft: oneLeg is Map ? _seconds(oneLeg['left']) : null,
      oneLegRight: oneLeg is Map ? _seconds(oneLeg['right']) : null,
    );
    return record.isEmpty ? null : record;
  }

  static bool _validDate(String s) {
    if (!_datePattern.hasMatch(s)) return false;
    final d = DateTime.tryParse(s);
    return d != null && gaitDateKey(d) == s;
  }

  static int? _chair(Object? v) {
    if (v is! num || !v.isFinite || v != v.truncate()) return null;
    return v < 0 || v > maxParkChairStands ? null : v.toInt();
  }

  static double? _seconds(Object? v) {
    if (v is! num || !v.isFinite) return null;
    return v < 0 || v > maxParkOneLegSeconds ? null : v.toDouble();
  }

  /// This record with [newer]'s measured fields on top: what [newer] did not
  /// measure keeps the value already here.
  ParkRecord mergedWith(ParkRecord newer) => ParkRecord(
    date: date,
    chairStands: newer.chairStands ?? chairStands,
    oneLegLeft: newer.oneLegLeft ?? oneLegLeft,
    oneLegRight: newer.oneLegRight ?? oneLegRight,
  );

  Map<String, Object> toJson() => {
    'date': date,
    if (chairStands != null) 'chairStands': chairStands!,
    if (oneLegLeft != null) 'oneLegLeft': oneLegLeft!,
    if (oneLegRight != null) 'oneLegRight': oneLegRight!,
  };

  /// Null for anything that is not an entry this app wrote.
  static ParkRecord? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final date = json['date'];
    if (date is! String || !_validDate(date)) return null;
    final record = ParkRecord(
      date: date,
      chairStands: _chair(json['chairStands']),
      oneLegLeft: _seconds(json['oneLegLeft']),
      oneLegRight: _seconds(json['oneLegRight']),
    );
    return record.isEmpty ? null : record;
  }

  @override
  bool operator ==(Object other) =>
      other is ParkRecord &&
      other.date == date &&
      other.chairStands == chairStands &&
      other.oneLegLeft == oneLegLeft &&
      other.oneLegRight == oneLegRight;

  @override
  int get hashCode => Object.hash(date, chairStands, oneLegLeft, oneLegRight);
}

/// One record per day, the last [parkLogDays] days.
class ParkLog {
  const ParkLog([this.byDate = const {}]);

  final Map<String, ParkRecord> byDate;

  bool get isEmpty => byDate.isEmpty;

  /// Oldest day first.
  List<ParkRecord> get records {
    final days = byDate.keys.toList()..sort();
    return [for (final d in days) byDate[d]!];
  }

  /// This log with [added] merged in. A day already here keeps what [added]
  /// did not measure. Days older than [parkLogDays] before [today] go, and a
  /// record dated more than a day after [today] is not believed.
  ParkLog add(ParkRecord added, {required DateTime today}) {
    final todayDay = DateTime(today.year, today.month, today.day);
    final latest = gaitDateKey(
      DateTime(todayDay.year, todayDay.month, todayDay.day + 1),
    );
    final cutoff = gaitDateKey(
      DateTime(todayDay.year, todayDay.month, todayDay.day - (parkLogDays - 1)),
    );
    final merged = {...byDate};
    if (added.date.compareTo(latest) <= 0) {
      final old = merged[added.date];
      merged[added.date] = old == null ? added : old.mergedWith(added);
    }
    merged.removeWhere((day, _) => day.compareTo(cutoff) < 0);
    return ParkLog(merged);
  }

  String encode() => jsonEncode([for (final r in records) r.toJson()]);

  /// The stored log; empty for nothing or anything unreadable, and an entry
  /// that cannot be read is skipped rather than failing the rest.
  static ParkLog decode(String? raw, {required DateTime today}) {
    if (raw == null) return const ParkLog();
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const ParkLog();
    }
    if (decoded is! List) return const ParkLog();
    var log = const ParkLog();
    for (final item in decoded) {
      if (ParkRecord.tryFromJson(item) case final r?) {
        log = log.add(r, today: today);
      }
    }
    return log;
  }
}

/// What the report card shows, worked out from a [ParkLog].
class ParkSummary {
  const ParkSummary({
    this.latestDate,
    this.chairStands,
    this.chairDate,
    this.chairGain,
    this.oneLegLeft,
    this.oneLegRight,
    this.oneLegDate,
    this.trend = const [],
  });

  /// The day of the newest record, or null for an empty log.
  final String? latestDate;

  /// The newest 坐下站起 count and its day.
  final int? chairStands;
  final String? chairDate;

  /// How many more than the time before, only when it is more.
  final int? chairGain;

  /// The newest 單腳站 seconds and its day; each foot from the newest day that
  /// measured it.
  final double? oneLegLeft;
  final double? oneLegRight;
  final String? oneLegDate;

  /// 坐下站起 counts of the last 30 days, oldest first.
  final List<double> trend;

  bool get isEmpty => latestDate == null;

  static const trendDays = 30;

  factory ParkSummary.of(ParkLog log, {required DateTime today}) {
    final all = log.records;
    if (all.isEmpty) return const ParkSummary();
    final cutoff = gaitDateKey(
      DateTime(today.year, today.month, today.day - (trendDays - 1)),
    );
    final chairs = [
      for (final r in all)
        if (r.chairStands != null) r,
    ];
    int? gain;
    if (chairs.length >= 2) {
      final d =
          chairs.last.chairStands! - chairs[chairs.length - 2].chairStands!;
      if (d > 0) gain = d;
    }
    ParkRecord? lastWith(double? Function(ParkRecord) f) {
      for (final r in all.reversed) {
        if (f(r) != null) return r;
      }
      return null;
    }

    final left = lastWith((r) => r.oneLegLeft);
    final right = lastWith((r) => r.oneLegRight);
    final oneLegDate = [left?.date, right?.date].nonNulls.fold<String?>(
      null,
      (a, b) => a == null || b.compareTo(a) > 0 ? b : a,
    );
    return ParkSummary(
      latestDate: all.last.date,
      chairStands: chairs.lastOrNull?.chairStands,
      chairDate: chairs.lastOrNull?.date,
      chairGain: gain,
      oneLegLeft: left?.oneLegLeft,
      oneLegRight: right?.oneLegRight,
      oneLegDate: oneLegDate,
      trend: [
        for (final r in chairs)
          if (r.date.compareTo(cutoff) >= 0) r.chairStands!.toDouble(),
      ],
    );
  }
}
