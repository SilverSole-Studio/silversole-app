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

/// How long a calibration stays valid: 7 days, as on the web side.
const soleCalibValidity = Duration(days: 7);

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
        e.key: {'base': e.value.c.base, 'ref': e.value.c.ref, 'id': e.value.key},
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
