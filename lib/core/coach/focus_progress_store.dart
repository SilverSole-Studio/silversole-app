import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// The saved practice periods; empty when nothing is saved or the saved text
/// is not something this app wrote.
Future<FocusProgress> loadFocusProgress() async => FocusProgress.tryDecode(
  await loadLocalValue(LocalSavableKey.focusProgress),
);

Future<void> saveFocusProgress(FocusProgress progress) =>
    saveLocalValue(LocalSavableKey.focusProgress, progress.encode());

/// Reads what is saved, moves it forward with [weeks] and [footCheck] (see
/// [updateFocusProgress]), saves the result and returns it. Meant to be run
/// when the weekly grades are refreshed; the logic itself is in
/// [updateFocusProgress] and [detectWeaknesses].
Future<FocusProgress> refreshFocusProgress({
  required List<WeekMobility> weeks,
  required FootCheckRecord? footCheck,
  required DateTime today,
}) async {
  final updated = updateFocusProgress(
    current: await loadFocusProgress(),
    findings: detectWeaknesses(
      weeks: weeks,
      footCheck: footCheck,
      today: today,
    ),
    weeks: weeks,
    footCheck: footCheck,
    today: today,
  );
  await saveFocusProgress(updated);
  return updated;
}
