import 'package:silversole/shared/models/foot_side.dart';

/// Which foot each connected sole stands for. A sole with an assigned side
/// keeps it; one without takes a free foot (right first, so a lone sole counts
/// as the right foot) and is listed in [guessed].
class FootAssignment {
  const FootAssignment(this.slotOf, this.guessed);

  final Map<String, FootSide> slotOf;
  final Set<String> guessed;

  bool get isSingle => slotOf.length == 1;
}

FootAssignment assignFeet(List<({String key, FootSide? side})> soles) {
  final slot = <String, FootSide>{};
  final guessed = <String>{};
  final used = <FootSide>{};
  for (final s in soles) {
    final side = s.side;
    if (side != null && !used.contains(side) && slot.length < 2) {
      slot[s.key] = side;
      used.add(side);
    }
  }
  for (final s in soles) {
    if (slot.containsKey(s.key) || slot.length >= 2) continue;
    final free = [
      FootSide.right,
      FootSide.left,
    ].firstWhere((f) => !used.contains(f));
    slot[s.key] = free;
    used.add(free);
    guessed.add(s.key);
  }
  return FootAssignment(slot, guessed);
}
