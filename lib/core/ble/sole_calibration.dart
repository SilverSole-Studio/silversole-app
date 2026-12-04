import 'dart:convert';

/// 健康站校正存檔 (the "stand straight" calibration the H5 games make) kept
/// **per sole**, so a calibration made on one pair of soles is never applied to
/// another. The web side makes it (`engine/sole_input.js`: `calibCollector`,
/// `commitCalib`) and sends it here with `callHandler('soleCalibSave', c)`; the
/// app hands it back to every game page with [soleCalibScript].
///
/// Web record, the same one `parseCalib` there accepts:
/// `{v: 1, at: <ms>, axis: 'pitch'|'roll', offset, feet: {slot: {base, ref, id}}}`
/// where `slot` is `left`, `right`, `unknown` (a sole with no side yet and
/// primary) or `other` (the non-primary one) — see [soleCalibSlot].

/// How long a calibration stays valid. No real limit (user 2026-12-03：為什麼
/// 要 7 天校正): a sole needs calibrating again when it was put in a shoe
/// differently, not when some days have passed — [SoleDriftWatch] notices
/// that. Ten years only keeps the arithmetic finite; the web side
/// (`calibValidMs`) uses the same.
const soleCalibValidity = Duration(days: 3650);

/// A clock set this far ahead of now is not believed (web: 60 s).
const _futureSlack = Duration(seconds: 60);

/// What one sole remembers: where "standing straight" is for it.
class SoleCalib {
  const SoleCalib({
    required this.at,
    required this.axis,
    required this.base,
    required this.ref,
  });

  /// Epoch milliseconds the calibration was made.
  final int at;

  /// `pitch` or `roll`: which angle [base] is of.
  final String axis;

  /// Neutral angle in degrees, or null when the sole sent no angle.
  final double? base;

  /// Full-load pressure reference, or null when it had no usable pressure.
  final double? ref;

  bool isExpired(DateTime now) =>
      now.millisecondsSinceEpoch - at > soleCalibValidity.inMilliseconds;

  Map<String, Object?> toJson() => {
    'at': at,
    'axis': axis,
    'base': base,
    'ref': ref,
  };

  /// Null for anything that is not a well-formed record.
  static SoleCalib? tryParse(Object? json) {
    if (json is! Map) return null;
    final at = json['at'], axis = json['axis'];
    final base = _num(json['base']), ref = _num(json['ref']);
    if (at is! num || !at.isFinite) return null;
    if (axis != 'pitch' && axis != 'roll') return null;
    if (base == null && (ref == null || ref <= 0)) return null;
    return SoleCalib(
      at: at.toInt(),
      axis: axis as String,
      base: base,
      ref: ref != null && ref > 0 ? ref : null,
    );
  }
}

double? _num(Object? v) => v is num && v.isFinite ? v.toDouble() : null;

/// The slot name the web page files a sole under: the foot it is worn on, else
/// `unknown` for the primary sole and `other` for the second one. Mirrors
/// `slotOf` in `sole_input.js`, fed by [soleSampleScript]'s `foot`/`primary`.
String soleCalibSlot({required String? footName, required bool primary}) =>
    footName == 'left' || footName == 'right'
    ? footName!
    : (primary ? 'unknown' : 'other');

/// The records of every sole, by `BlePairedDevice.identityKey`, without the
/// expired ones. Anything unreadable gives an empty map.
Map<String, SoleCalib> decodeSoleCalibs(String? stored, DateTime now) {
  if (stored == null || stored.isEmpty) return const {};
  try {
    final decoded = jsonDecode(stored);
    if (decoded is! Map) return const {};
    final out = <String, SoleCalib>{};
    decoded.forEach((k, v) {
      final c = SoleCalib.tryParse(v);
      if (k is String && c != null && !c.isExpired(now)) out[k] = c;
    });
    return out;
  } catch (_) {
    return const {};
  }
}

String encodeSoleCalibs(Map<String, SoleCalib> calibs) =>
    jsonEncode({for (final e in calibs.entries) e.key: e.value.toJson()});

/// What a `soleCalibSave` message carries, validated: the web record's
/// per-slot values, or null when the message is not a usable record (wrong
/// version, expired, from the future, nothing in `feet`, …). Never throws.
({int at, String axis, Map<String, ({double? base, double? ref})> feet})?
parseSoleCalibMessage(Object? raw, DateTime now) {
  try {
    final c = raw is String ? jsonDecode(raw) : raw;
    if (c is! Map || c['v'] != 1) return null;
    final axis = c['axis'], at = c['at'], feet = c['feet'];
    if (axis != 'pitch' && axis != 'roll') return null;
    if (at is! num || !at.isFinite || feet is! Map) return null;
    final nowMs = now.millisecondsSinceEpoch;
    if (nowMs - at > soleCalibValidity.inMilliseconds) return null;
    if (at - nowMs > _futureSlack.inMilliseconds) return null;
    final out = <String, ({double? base, double? ref})>{};
    feet.forEach((slot, e) {
      if (slot is! String || e is! Map) return;
      final base = _num(e['base']);
      var ref = _num(e['ref']);
      if (ref != null && ref <= 0) ref = null;
      if (base == null && ref == null) return;
      out[slot] = (base: base, ref: ref);
    });
    if (out.isEmpty) return null;
    return (at: at.toInt(), axis: axis as String, feet: out);
  } catch (_) {
    return null;
  }
}

/// The record to hand a game page, built from the soles connected right now
/// ([slots]: slot → identityKey) and what each remembers. Null when none of
/// them has a valid record — the page then treats the soles as uncalibrated
/// instead of falling back on a value from some other pair.
///
/// A sole with no record is simply left out, so the page sees that foot as not
/// calibrated (`calibStatus` "other"). Records of different axes cannot be
/// mixed; the newest axis wins.
Map<String, Object?>? composeSoleCalib(
  Map<String, String> slots,
  Map<String, SoleCalib> calibs,
  DateTime now,
) {
  final picked = <String, ({String key, SoleCalib c})>{};
  for (final e in slots.entries) {
    final c = calibs[e.value];
    if (c == null || c.isExpired(now)) continue;
    picked[e.key] = (key: e.value, c: c);
  }
  if (picked.isEmpty) return null;
  final newest = picked.values.reduce((a, b) => a.c.at >= b.c.at ? a : b);
  final axis = newest.c.axis;
  picked.removeWhere((_, v) => v.c.axis != axis);
  final at = picked.values.map((v) => v.c.at).reduce((a, b) => a < b ? a : b);
  return {
    'v': 1,
    'at': at,
    'axis': axis,
    'offset': null,
    'feet': {
      for (final e in picked.entries)
        e.key: {
          'base': e.value.c.base,
          'ref': e.value.c.ref,
          'id': e.value.key,
        },
    },
  };
}

/// The script that hands [calib] (null = "these soles were never calibrated or
/// it expired") to a game page: sets `window.__ssCalib` for a page whose
/// scripts have not read it yet, and calls `SoleInput.setCalib` for one that
/// has. Run it after every load and whenever [calib] changes; the caller wraps
/// it in the origin guard.
String soleCalibScript(Map<String, Object?>? calib) =>
    'window.__ssCalib=${jsonEncode(calib)};'
    'if(window.SoleInput&&window.SoleInput.setCalib)'
    'window.SoleInput.setCalib(window.__ssCalib)';

// ─── The one-minute stand as a calibration ────────────────────────────────
// user 2026-12-03：校正只要一分鐘還可以順便量足壓. The 1-minute foot check
// makes the same record the 健康站 makes, from the raw samples, with the web
// side's rules (`calibCollector` in `engine/sole_input.js`, DEFAULTS):

const _minSamples = 5; // calibMinSamples
const _maxWobbleDeg = 8.0; // calibMaxWobbleDeg
const _maxWobbleLoad = 0.5; // calibMaxWobbleLoad
const _standShare = 0.5; // refStandShare
const _minRef = 200.0; // minRef
const _maxOffset = 0.21; // calibMaxOffset

/// The sum of a sample's three pressure channels, as the web side takes it;
/// null when the sample has fewer.
double? pressureTotal(List<int> pressure) => pressure.length < 3
    ? null
    : (pressure[0] + pressure[1] + pressure[2]) * 1.0;

/// Why the stand did not give a calibration.
enum StandCalibFail {
  /// No sole sent anything usable.
  none,

  /// The soles moved too much in every stretch of the minute.
  shaky,

  /// Both feet were there but the weight leaned clearly to one side.
  offset,
}

/// Collects the raw samples of the one-minute stand and turns them into one
/// [SoleCalib] per sole, the way the web page's `calibCollector` does over its
/// few seconds. The minute is cut into [window]-long stretches from the end
/// backwards, and the latest stretch steady enough is used: an elder settles
/// in and may look round once, so the whole minute would rarely pass the
/// web's wobble limits.
class StandCalibCollector {
  StandCalibCollector({this.window = const Duration(seconds: 10)});

  final Duration window;
  final _byKey = <String, List<({int t, double? pitch, double? total})>>{};

  /// One raw sample of sole [key] at [tMs] (epoch ms).
  void add(String key, int tMs, {double? pitch, required List<int> pressure}) {
    final p = pitch != null && pitch.isFinite ? pitch : null;
    _byKey.putIfAbsent(key, () => []).add((
      t: tMs,
      pitch: p,
      total: pressureTotal(pressure),
    ));
  }

  /// The calibrations made at [nowMs], by sole key, or why there are none.
  /// [sideOf] tells which key is the left and which the right foot, for the
  /// web's "leaning to one side" check; other keys are not compared.
  ({Map<String, SoleCalib> calibs, StandCalibFail? fail}) result(
    int nowMs, {
    String? Function(String key)? sideOf,
  }) {
    final last = _byKey.values
        .expand((l) => l)
        .fold<int?>(null, (m, s) => m == null || s.t > m ? s.t : m);
    if (last == null) return (calibs: const {}, fail: StandCalibFail.none);
    final first = _byKey.values
        .expand((l) => l)
        .fold<int>(last, (m, s) => s.t < m ? s.t : m);
    final w = window.inMilliseconds;
    var sawOffset = false;
    var sawData = false;
    for (var end = last; end >= first; end -= w) {
      final r = _stretch(end - w, end, nowMs, sideOf);
      if (r.calibs.isNotEmpty) return r;
      if (r.fail == StandCalibFail.offset) sawOffset = true;
      if (r.fail != StandCalibFail.none) sawData = true;
    }
    return (
      calibs: const {},
      fail: sawOffset
          ? StandCalibFail.offset
          : sawData
          ? StandCalibFail.shaky
          : StandCalibFail.none,
    );
  }

  ({Map<String, SoleCalib> calibs, StandCalibFail? fail}) _stretch(
    int from,
    int to,
    int nowMs,
    String? Function(String key)? sideOf,
  ) {
    final out = <String, SoleCalib>{};
    final standing = <String, double>{};
    for (final e in _byKey.entries) {
      final xs = [
        for (final s in e.value)
          if (s.t > from && s.t <= to) s,
      ];
      final angles = [for (final s in xs) ?s.pitch];
      final loads = [for (final s in xs) ?s.total];
      double? base, ref;
      if (angles.length >= _minSamples) {
        if (_range(angles) > _maxWobbleDeg) {
          return (calibs: const {}, fail: StandCalibFail.shaky);
        }
        base = _mean(angles);
      }
      if (loads.length >= _minSamples) {
        final m = _mean(loads);
        if (m > 0 && _range(loads) / m > _maxWobbleLoad) {
          return (calibs: const {}, fail: StandCalibFail.shaky);
        }
        if (m / _standShare >= _minRef) {
          ref = m / _standShare;
          standing[e.key] = m;
        }
      }
      if (base == null && ref == null) continue;
      out[e.key] = SoleCalib(at: nowMs, axis: 'pitch', base: base, ref: ref);
    }
    if (out.isEmpty) return (calibs: const {}, fail: StandCalibFail.none);
    if (sideOf != null) {
      double? left, right;
      for (final e in standing.entries) {
        switch (sideOf(e.key)) {
          case 'left':
            left = e.value;
          case 'right':
            right = e.value;
        }
      }
      if (left != null && right != null) {
        final offset = -(left / (left + right) - 0.5);
        if (offset.abs() > _maxOffset) {
          return (calibs: const {}, fail: StandCalibFail.offset);
        }
      }
    }
    return (calibs: out, fail: null);
  }
}

double _mean(List<double> xs) => xs.reduce((a, b) => a + b) / xs.length;

double _range(List<double> xs) =>
    xs.reduce((a, b) => a > b ? a : b) - xs.reduce((a, b) => a < b ? a : b);

// ─── Noticing a calibration that no longer fits ───────────────────────────
// user 2026-12-03：第一次＋讀數怪才叫. While the soles are worn, every quiet
// stretch where a sole is plainly being stood on still is compared with its
// calibration. A sole put back in a shoe differently tilts the other way, so
// its standing angle moves away from the saved one.

/// How long a quiet stretch is.
const _quietWindow = Duration(seconds: 3);

/// Fewest samples in a stretch (the soles send about 50 a second).
const _quietMinSamples = 30;

/// Standing still: the angle stays within this many degrees…
const _quietAngleRange = 3.0;

/// …the load within this share of its mean…
const _quietLoadRange = 0.3;

/// …and the load is about what this foot carried when calibrated (one foot
/// of two standing ≈ `ref × 0.5`).
const _standLow = 0.6, _standHigh = 1.6;

/// Off by more than this many degrees counts against the calibration; within
/// [_driftClearDeg] it counts for it again. The web side stops trusting the
/// saved angle at 30°; this asks well before that. To be tuned on the soles.
const driftWarnDeg = 12.0;
const _driftClearDeg = 6.0;

/// Stretches against it, each [_strikeGap] apart, before asking.
const _strikesToWarn = 3;
const _strikeGap = Duration(seconds: 20);

/// Watches one phone's soles for calibrations that no longer fit; pure, the
/// caller feeds the samples and the calibrations.
class SoleDriftWatch {
  final _buf = <String, List<({int t, double pitch, double total})>>{};
  final _strikes = <String, int>{};
  final _lastStrike = <String, int>{};

  /// Feeds one sample of sole [key]; true when this sample made the sole's
  /// calibration [calib] look wrong (once, until [reset]).
  bool add(
    String key,
    int tMs, {
    double? pitch,
    required List<int> pressure,
    SoleCalib? calib,
  }) {
    final total = pressureTotal(pressure);
    if (calib == null ||
        calib.base == null ||
        calib.ref == null ||
        calib.axis != 'pitch' ||
        pitch == null ||
        !pitch.isFinite ||
        total == null) {
      _buf.remove(key);
      return false;
    }
    final buf = _buf.putIfAbsent(key, () => [])
      ..add((t: tMs, pitch: pitch, total: total));
    if (tMs - buf.first.t < _quietWindow.inMilliseconds) return false;
    // A full stretch: judge it, then start the next one afresh.
    final xs = [...buf];
    buf.clear();
    if (xs.length < _quietMinSamples) return false;
    final loads = [for (final s in xs) s.total];
    final angles = [for (final s in xs) s.pitch];
    final m = _mean(loads);
    final standing = calib.ref! * _standShare;
    if (m < standing * _standLow || m > standing * _standHigh) return false;
    if (_range(loads) / m > _quietLoadRange) return false;
    if (_range(angles) > _quietAngleRange) return false;
    final off = (_mean(angles) - calib.base!).abs();
    if (off < _driftClearDeg) {
      _strikes.remove(key);
      return false;
    }
    if (off <= driftWarnDeg) return false;
    final last = _lastStrike[key];
    if (last != null && tMs - last < _strikeGap.inMilliseconds) return false;
    _lastStrike[key] = tMs;
    final n = (_strikes[key] ?? 0) + 1;
    _strikes[key] = n;
    return n == _strikesToWarn;
  }

  /// Forgets what was seen of [key] (after it was calibrated again).
  void reset(String key) {
    _buf.remove(key);
    _strikes.remove(key);
    _lastStrike.remove(key);
  }
}
