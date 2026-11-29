import 'package:silversole/core/fitness/chair_stand.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/march_steps.dart';
import 'package:silversole/core/fitness/one_leg_stand.dart';
import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/shared/models/foot_side.dart';

enum FitnessPhase {
  /// The safety reminder, waiting for the person to press start.
  safety,
  countdown,
  holdSit,
  holdStand,

  /// Chair stand: sit back down and press start.
  sitBack,

  /// Chair stand and march: the timed part.
  running,

  /// One-leg stand: waiting for a foot to come up.
  waitLift,

  /// One-leg stand: a foot is up, timing.
  lifting,

  /// One-leg stand: first foot done, waiting to switch.
  between,
  result,
  failed,
}

enum FitnessFailure { noData, tooLittleChange, noLift }

/// What a finished test leaves behind.
class FitnessOutcome {
  const FitnessOutcome({
    required this.test,
    required this.value,
    required this.foot,
    this.signalLost = false,
    this.capped = false,
    this.singleSole = false,
    this.legSeconds = const {},
  });

  final FitnessTest test;
  final double value;
  final MeasuredFoot foot;

  /// The link dropped while measuring: the number may be low.
  final bool signalLost;

  /// One-leg stand reached the time cap.
  final bool capped;

  /// Only one sole was connected.
  final bool singleSole;

  /// One-leg stand: seconds per stance foot.
  final Map<FootSide, double> legSeconds;
}

/// Timing of one test run. Everything is read from the injected clock and the
/// readings fed in, so a run can be replayed with synthetic data.
///
/// Flow: chair stand = safety, 3-2-1, sit still, stand still, sit back and
/// press start, 3-2-1, 30 s; one-leg stand = safety, 3-2-1, stand still on
/// both, then each foot in turn (left stance first); march = safety, 3-2-1,
/// 120 s.
class FitnessRunner {
  FitnessRunner({
    required this.test,
    required this.feet,
    required this.now,
    this.guessedFeet = const {},
    this.oneLegConfig = const OneLegConfig(),
    this.chairSeconds = 30,
    this.marchSeconds = 120,
    this.holdSeconds = 3,
    this.liftWaitSeconds = 20,
  });

  final FitnessTest test;

  /// The feet that have a sole connected.
  final Set<FootSide> feet;

  /// Feet whose side was guessed because the sole has none assigned.
  final Set<FootSide> guessedFeet;
  final DateTime Function() now;
  final OneLegConfig oneLegConfig;
  final int chairSeconds;
  final int marchSeconds;
  final int holdSeconds;
  final int liftWaitSeconds;

  /// Called after any state change.
  void Function()? onChange;

  FitnessPhase phase = FitnessPhase.safety;
  FitnessFailure? failure;
  FitnessOutcome? outcome;

  late DateTime _phaseStart = now();
  DateTime? _attemptStart;
  DateTime? lastReadingAt;
  bool _runAfterCountdown = false;

  final _sit = <SoleReading>[];
  final _stand = <SoleReading>[];
  ChairStandCounter? _chair;
  MarchCounter? _march;
  OneLegReference? _oneLegRef;
  OneLegDetector? _detector;
  final _attempts = <FootSide, OneLegResult>{};
  var _attemptsDone = 0;
  var _signalLost = false;

  bool get isSingle => feet.length == 1;

  /// The foot the march counts: right, or the only one connected.
  FootSide get marchFoot => feet.contains(FootSide.right)
      ? FootSide.right
      : (feet.isEmpty ? FootSide.right : feet.first);

  /// One-leg stand: the foot to stand on now (left first).
  FootSide get expectedStance =>
      _attemptsDone == 0 ? FootSide.left : FootSide.right;

  Duration get phaseElapsed => now().difference(_phaseStart);
  Duration get attemptElapsed => now().difference(_attemptStart ?? _phaseStart);

  /// 3, 2, 1 during the countdown.
  int get countdownNumber {
    final n = 3 - phaseElapsed.inMilliseconds ~/ 1000;
    return n.clamp(1, 3);
  }

  /// Seconds left of the timed part (null elsewhere).
  int? get secondsLeft {
    if (phase != FitnessPhase.running) return null;
    final total = test == FitnessTest.march ? marchSeconds : chairSeconds;
    final left = total - phaseElapsed.inMilliseconds / 1000;
    return left <= 0 ? 0 : left.ceil();
  }

  /// The number to show while running: the count so far, or the seconds a
  /// foot has been up.
  double get liveValue {
    switch (test) {
      case FitnessTest.chairStand:
        return (_chair?.count ?? 0).toDouble();
      case FitnessTest.march:
        return (_march?.count ?? 0).toDouble();
      case FitnessTest.oneLegStand:
        return _detector?.elapsedAt(now()) ?? 0;
    }
  }

  /// Seconds of the first foot's attempt, for the between screen.
  Map<FootSide, double> get legSeconds => {
    for (final e in _attempts.entries) e.key: e.value.seconds,
  };

  void _go(FitnessPhase p) {
    phase = p;
    _phaseStart = now();
    onChange?.call();
  }

  void _fail(FitnessFailure f) {
    failure = f;
    _go(FitnessPhase.failed);
  }

  /// Safety reminder read: start the 3-2-1.
  void start() {
    if (phase != FitnessPhase.safety) return;
    _runAfterCountdown = test != FitnessTest.chairStand;
    _go(FitnessPhase.countdown);
  }

  /// Chair stand: seated again, go.
  void confirmReady() {
    if (phase != FitnessPhase.sitBack) return;
    _runAfterCountdown = true;
    _go(FitnessPhase.countdown);
  }

  /// One-leg stand: start the other foot.
  void nextFoot() {
    if (phase != FitnessPhase.between) return;
    _beginAttempt();
  }

  /// One-leg stand: skip the foot being waited for.
  void skipFoot() {
    if (phase != FitnessPhase.waitLift) return;
    _attemptDone(null);
  }

  void feed(SoleReading r) {
    lastReadingAt = r.at;
    switch (phase) {
      case FitnessPhase.holdSit:
        _sit.add(r);
      case FitnessPhase.holdStand:
        _stand.add(r);
      case FitnessPhase.running:
        _chair?.add(r);
        _march?.add(r);
      case FitnessPhase.waitLift:
      case FitnessPhase.lifting:
        _detector?.add(r);
        _checkDetector();
      default:
        break;
    }
  }

  /// Call every ~100 ms.
  void tick() {
    final t = phaseElapsed;
    switch (phase) {
      case FitnessPhase.countdown:
        if (t >= const Duration(seconds: 3)) _afterCountdown();
      case FitnessPhase.holdSit:
        if (t >= Duration(seconds: holdSeconds)) _go(FitnessPhase.holdStand);
      case FitnessPhase.holdStand:
        if (t >= Duration(seconds: holdSeconds)) _afterHoldStand();
      case FitnessPhase.running:
        final total = test == FitnessTest.march ? marchSeconds : chairSeconds;
        if (t >= Duration(seconds: total)) _finishTimed();
      case FitnessPhase.waitLift:
      case FitnessPhase.lifting:
        _detector?.tick(now());
        _checkDetector();
        if (phase == FitnessPhase.waitLift &&
            attemptElapsed >= Duration(seconds: liftWaitSeconds)) {
          _attemptDone(null);
        }
      default:
        break;
    }
    onChange?.call();
  }

  void _afterCountdown() {
    switch (test) {
      case FitnessTest.chairStand:
        if (_runAfterCountdown) {
          _go(FitnessPhase.running);
        } else {
          _go(FitnessPhase.holdSit);
        }
      case FitnessTest.oneLegStand:
        _go(FitnessPhase.holdStand);
      case FitnessTest.march:
        _march = MarchCounter(foot: marchFoot);
        _go(FitnessPhase.running);
    }
  }

  void _afterHoldStand() {
    if (test == FitnessTest.chairStand) {
      final m = ChairStandReference.measure(sitting: _sit, standing: _stand);
      final ref = m.reference;
      if (ref == null) {
        _fail(
          m.problem == ChairStandProblem.noData
              ? FitnessFailure.noData
              : FitnessFailure.tooLittleChange,
        );
        return;
      }
      _chair = ChairStandCounter(ref);
      _go(FitnessPhase.sitBack);
      return;
    }
    final ref = OneLegReference.measure(_stand, oneLegConfig);
    if (ref == null) {
      _fail(FitnessFailure.noData);
      return;
    }
    _oneLegRef = ref;
    _beginAttempt();
  }

  void _beginAttempt() {
    _detector = OneLegDetector(_oneLegRef!, oneLegConfig);
    _attemptStart = now();
    _go(FitnessPhase.waitLift);
  }

  void _checkDetector() {
    final d = _detector;
    if (d == null) return;
    if (phase == FitnessPhase.waitLift && d.lifting) {
      phase = FitnessPhase.lifting;
      onChange?.call();
    }
    final r = d.result;
    if (r != null &&
        (phase == FitnessPhase.waitLift || phase == FitnessPhase.lifting)) {
      _attemptDone(r);
    }
  }

  void _attemptDone(OneLegResult? r) {
    _detector = null;
    _attemptsDone++;
    if (r != null) {
      final old = _attempts[r.stance];
      if (old == null || r.seconds > old.seconds) _attempts[r.stance] = r;
      if (r.dropout) _signalLost = true;
    }
    if (_attemptsDone < 2) {
      _go(FitnessPhase.between);
      return;
    }
    if (_attempts.isEmpty) {
      _fail(FitnessFailure.noLift);
      return;
    }
    final best = _attempts.values.reduce(
      (a, b) => b.seconds > a.seconds ? b : a,
    );
    outcome = FitnessOutcome(
      test: test,
      value: (best.seconds * 10).round() / 10,
      foot: best.stance == FootSide.left
          ? MeasuredFoot.left
          : MeasuredFoot.right,
      signalLost: _signalLost,
      capped: _attempts.values.any((a) => a.capped),
      legSeconds: legSeconds,
    );
    _go(FitnessPhase.result);
  }

  void _finishTimed() {
    if (test == FitnessTest.march) {
      final f = marchFoot;
      outcome = FitnessOutcome(
        test: test,
        value: (_march?.count ?? 0).toDouble(),
        foot: isSingle && guessedFeet.contains(f)
            ? MeasuredFoot.unknown
            : (f == FootSide.left ? MeasuredFoot.left : MeasuredFoot.right),
        singleSole: isSingle,
      );
    } else {
      final c = _chair!;
      final used = c.reference.feet;
      outcome = FitnessOutcome(
        test: test,
        value: c.count.toDouble(),
        foot: used.length == 2
            ? MeasuredFoot.both
            : (guessedFeet.contains(used.first)
                  ? MeasuredFoot.unknown
                  : (used.first == FootSide.left
                        ? MeasuredFoot.left
                        : MeasuredFoot.right)),
        singleSole: used.length == 1,
        signalLost: c.dropouts > 0,
      );
    }
    _go(FitnessPhase.result);
  }
}
