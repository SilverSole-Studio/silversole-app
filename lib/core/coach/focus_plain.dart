import 'package:silversole/core/coach/focus_area.dart';

/// The plain-words lines for each [FocusArea], as translation keys: what is
/// shown on the first layer of a mission card and in the daily reminder. They
/// carry no figures; the numbers behind them stay in the explanation that
/// opens on tap (`finding_explanation.dart`).
extension FocusPlainKeys on FocusArea {
  String get _suffix => switch (this) {
    FocusArea.walkMore => 'walk_more',
    FocusArea.rhythm => 'rhythm',
    FocusArea.leftRight => 'left_right',
    FocusArea.steadiness => 'steadiness',
    FocusArea.rearfootHeavy => 'rearfoot_heavy',
  };

  /// Under a mission title: this week's state and what the game is for.
  String get cardLineKey => 'focus_card_$_suffix';

  /// The body of the reminder.
  String get pushBodyKey => 'push_body_$_suffix';
}
