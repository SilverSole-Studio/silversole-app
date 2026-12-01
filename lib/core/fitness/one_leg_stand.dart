import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

/// Thresholds follow the games' single-leg gesture (lw-cards
/// `engine/SOLE_GESTURES.md`): lifted below 0.2, support at 0.4 or more,
/// put down above 0.45.
class OneLegConfig {
  const OneLegConfig({
    this.liftRatio = 0.2,
    this.supportRatio = 0.4,
    this.landRatio = 0.45,
    this.startHold = const Duration(milliseconds: 250),
    this.grace = const Duration(milliseconds: 100),
    this.startFresh = const Duration(milliseconds: 500),
    this.stale = const Duration(milliseconds: 1500),
    this.maxSeconds = 60,
    this.minStandLoad = 200,
  });

  final double liftRatio;
  final double supportRatio;
  final double landRatio;
  final Duration startHold;
  final Duration grace;
  final Duration startFresh;
  final Duration stale;

  /// Timing stops here. A parameter: change it to follow the norm's method.
  final int maxSeconds;

  /// A foot reading less than this while standing is not worn / not sending.
  final int minStandLoad;
}

/// Each foot's reference for "full body on this foot": twice its load while
/// standing on both (so standing reads about 0.5 and one-leg about 1, as in
/// the games).
class OneLegReference {
  const OneLegReference(this.ref);

  final Map<FootSide, double> ref;

  /// Null unless both feet gave enough standing readings.
  static OneLegReference? measure(
    List<SoleReading> standing, [
    OneLegConfig config = const OneLegConfig(),
  ]) {
    final m = medianLoads(standing);
    final l = m[FootSide.left];
    final r = m[FootSide.right];
    if (l == null || r == null) return null;
    if (l < config.minStandLoad || r < config.minStandLoad) return null;
    return OneLegReference({FootSide.left: l * 2, FootSide.right: r * 2});
  }
}

enum OneLegEnd { landed, supportLost, dropout, capped }

class OneLegResult {
  const OneLegResult({
    required this.seconds,
    required this.stance,
    required this.end,
  });

  final double seconds;

  /// The foot stood on.
  final FootSide stance;
  final OneLegEnd end;

  bool get capped => end == OneLegEnd.capped;
  bool get dropout => end == OneLegEnd.dropout;
}

/// Times one single-leg stand: from the lift to the foot coming down.
/// Feed readings with [add] and call [tick] on a timer so a silent link or
/// the cap still ends it.
class OneLegDetector {
  OneLegDetector(this.reference, [this.config = const OneLegConfig()])
    : _tracker = FootLoadTracker(staleAfter: config.stale);

  final OneLegReference reference;
  final OneLegConfig config;
  final FootLoadTracker _tracker;

  OneLegResult? result;

  FootSide? _lifted;
  DateTime? _candidateSince;
  DateTime? _candidateLastOk;
  DateTime? _startedAt;
  DateTime? _lastGood;
  DateTime? _failSince;

  bool get lifting => _startedAt != null && result == null;

  /// Seconds so far, null before a lift.
  double? elapsedAt(DateTime now) {
    final s = _startedAt;
    if (s == null) return null;
    final r = result;
    if (r != null) return r.seconds;
    return now.difference(s).inMilliseconds / 1000;
  }

  double? _ratio(FootSide f, DateTime now, Duration maxAge) {
    final l = _tracker.loadOf(f, now, maxAge: maxAge);
    final ref = reference.ref[f];
    if (l == null || ref == null || ref <= 0) return null;
    return l / ref;
  }

  void add(SoleReading r) {
    if (result != null) return;
    _tracker.update(r);
    _evaluate(r.at);
  }

  void tick(DateTime now) {
    if (result != null) return;
    _evaluate(now);
  }

  void _finish(DateTime at, FootSide lifted, OneLegEnd end) {
    final s = _startedAt!;
    var secs = at.difference(s).inMilliseconds / 1000;
    if (secs < 0) secs = 0;
    var e = end;
    if (secs >= config.maxSeconds) {
      secs = config.maxSeconds.toDouble();
      e = OneLegEnd.capped;
    }
    result = OneLegResult(seconds: secs, stance: lifted.other, end: e);
  }

  void _evaluate(DateTime now) {
    final started = _startedAt;
    if (started != null) {
      final lifted = _lifted!;
      if (now.difference(started).inMilliseconds >= config.maxSeconds * 1000) {
        _finish(
          started.add(Duration(seconds: config.maxSeconds)),
          lifted,
          OneLegEnd.capped,
        );
        return;
      }
      final liftedR = _ratio(lifted, now, config.stale);
      final supportR = _ratio(lifted.other, now, config.stale);
      if (liftedR == null || supportR == null) {
        // Silence: end at the last moment both feet were heard.
        _finish(_lastGood ?? started, lifted, OneLegEnd.dropout);
        return;
      }
      final heard = [_tracker.lastAt(lifted)!, _tracker.lastAt(lifted.other)!];
      _lastGood = heard.reduce((a, b) => a.isBefore(b) ? a : b);
      if (liftedR > config.landRatio) {
        _finish(now, lifted, OneLegEnd.landed);
        return;
      }
      if (supportR < config.supportRatio) {
        _failSince ??= now;
        if (now.difference(_failSince!) > config.grace) {
          _finish(_failSince!, lifted, OneLegEnd.supportLost);
        }
      } else {
        _failSince = null;
      }
      return;
    }

    // Not lifting yet: is one foot up and the other holding?
    FootSide? up;
    for (final f in FootSide.values) {
      final a = _ratio(f, now, config.startFresh);
      final b = _ratio(f.other, now, config.startFresh);
      if (a != null &&
          b != null &&
          a < config.liftRatio &&
          b >= config.supportRatio) {
        up = f;
      }
    }
    if (up == null) {
      final ok = _candidateLastOk;
      if (ok != null && now.difference(ok) <= config.grace) return;
      _candidateSince = null;
      _candidateLastOk = null;
      _lifted = null;
      return;
    }
    if (_lifted != up) {
      _lifted = up;
      _candidateSince = now;
    }
    _candidateLastOk = now;
    if (now.difference(_candidateSince!) >= config.startHold) {
      _startedAt = _candidateSince;
      _lastGood = now;
      _failSince = null;
    }
  }
}

/// The first single-leg stand in [readings] (null when none).
OneLegResult? measureOneLegStand(
  OneLegReference reference,
  List<SoleReading> readings, {
  OneLegConfig config = const OneLegConfig(),
}) {
  final d = OneLegDetector(reference, config);
  for (final r in readings) {
    d.add(r);
    if (d.result != null) break;
  }
  if (d.result == null && readings.isNotEmpty) d.tick(readings.last.at);
  return d.result;
}
