import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/coach/coach_card.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/focus_progress_store.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// What the "this week's practice" card on the gait tab shows; null while the
/// sample page is showing, while loading, and with too little data.
///
/// This is where [refreshFocusProgress] runs. The saved practice periods only
/// move forward when somebody looks at the weekly grades, and this card is the
/// one place that reads them for the wearer: reading and saving happen
/// together, so what the card says ("improved after N weeks") and what is
/// saved always agree, and nothing runs in the background. The provider is
/// disposed with the gait tab like [mobilityCardProvider], so each visit
/// reads the clock and the latest history again. A phone whose storage cannot
/// be read or written still gets a card, made from the grades alone.
final coachCardProvider = FutureProvider.autoDispose<CoachCardData?>((
  ref,
) async {
  if (!ref.watch(realGaitEnabledProvider)) return null;
  final today = clock.now();
  final weeks = gradeMobility(ref.watch(gaitHistoryProvider), today: today);
  final footCheck = ref.watch(lastFootCheckProvider);
  FocusProgress progress;
  try {
    progress = await refreshFocusProgress(
      weeks: weeks,
      footCheck: footCheck,
      today: today,
    );
  } catch (_) {
    progress = FocusProgress.empty;
  }
  return buildCoachCard(
    weeks: weeks,
    footCheck: footCheck,
    progress: progress,
    today: today,
  );
});
