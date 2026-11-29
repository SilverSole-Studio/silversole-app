import 'package:silversole/core/fitness/fitness_runner.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/shared/models/foot_side.dart';

/// Synthetic pressure for developer mode, so a test can be walked through
/// with no sole. Follows what the runner is asking for right now.
class FitnessDemo {
  const FitnessDemo._();

  static const _sit = 400;
  static const _stand = 1800;

  /// The three channels of [foot] at this moment of [runner].
  static List<int> pressure(FitnessRunner runner, FootSide foot) {
    final load = _load(runner, foot);
    final noise = (runner.phaseElapsed.inMilliseconds ~/ 20) % 7;
    final per = (load / 3).round() + noise;
    return [per, per, per];
  }

  static int _load(FitnessRunner r, FootSide foot) {
    final ms = r.phaseElapsed.inMilliseconds;
    switch (r.test) {
      case FitnessTest.chairStand:
        return switch (r.phase) {
          FitnessPhase.holdStand => _stand,
          FitnessPhase.running => _chairWave(ms),
          _ => _sit,
        };
      case FitnessTest.oneLegStand:
        if (r.phase == FitnessPhase.waitLift ||
            r.phase == FitnessPhase.lifting) {
          final t = r.attemptElapsed.inMilliseconds;
          final lifted = r.expectedStance.other;
          if (t >= 1500 && t < 7500) return foot == lifted ? 20 : 1800;
        }
        return 900;
      case FitnessTest.march:
        if (r.phase != FitnessPhase.running) return 100;
        // One step a second per foot, the feet half a step apart.
        final shifted = ms + (foot == FootSide.right ? 0 : 500);
        return shifted % 1000 < 500 ? 1500 : 100;
    }
  }

  /// A rep every 3 s: sit, rise, stand, sit back.
  static int _chairWave(int ms) {
    final p = ms % 3000;
    if (p < 1000) return _sit;
    if (p < 1500) return _sit + (_stand - _sit) * (p - 1000) ~/ 500;
    if (p < 2500) return _stand;
    return _stand - (_stand - _sit) * (p - 2500) ~/ 500;
  }
}
