import 'package:silversole/core/coach/focus_area.dart';

/// Which games to practise each [FocusArea] with, best match first.
///
/// Every id is a game in `MissionCatalog.gameIds` (the ids the server also
/// knows). The pairing goes by what the player's feet do in the game:
///
/// - `walkgroup` — a group walk: the phone counts real steps. Nothing but
///   walking, so it goes with [FocusArea.walkMore]. It also lifts the foot
///   through the whole step (tapSingle), which suits [FocusArea.rearfootHeavy].
/// - `rhythm` — steps to a beat, left foot then right, in time. Keeping the
///   beat evens out the time between steps and sets a pace: [FocusArea.rhythm].
/// - `bike` — alternate left and right pedalling (tapLR): an even, steady
///   cadence, so [FocusArea.rhythm].
/// - `canoe` — lean the weight left and right to paddle each side (holdLR):
///   moving the weight from foot to foot, so [FocusArea.leftRight], and
///   holding one side at a time is also practice at [FocusArea.steadiness].
/// - `fish` — shift the weight left and right to move under the falling fish
///   (holdLR): [FocusArea.leftRight].
/// - `ski` — lean left and right to steer (holdLR), held while moving: it
///   practises both [FocusArea.leftRight] and [FocusArea.steadiness].
/// - `hop` — stand on tiptoe and lift the heel to jump (tapSingle): one foot
///   carries the weight at a time, so [FocusArea.steadiness], and rising onto
///   the forefoot is the movement for [FocusArea.rearfootHeavy].
///
/// `quiz`, `pool` and `laojie` are not mapped: they do not ask for a
/// movement that targets one of the five.
const Map<FocusArea, List<String>> trainingMap = {
  FocusArea.walkMore: ['walkgroup'],
  FocusArea.rhythm: ['rhythm', 'bike'],
  FocusArea.leftRight: ['canoe', 'fish', 'ski'],
  FocusArea.steadiness: ['ski', 'canoe', 'hop'],
  FocusArea.rearfootHeavy: ['hop', 'walkgroup'],
};

/// The games for [area], best match first.
List<String> gamesFor(FocusArea area) => trainingMap[area] ?? const [];
