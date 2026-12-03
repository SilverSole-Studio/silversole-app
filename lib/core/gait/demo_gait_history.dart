import 'dart:math';

import 'package:silversole/core/gait/daily_gait.dart';

/// A year of made-up walking for the gait tab's demo page, shown while
/// the wearer has no day on record yet (user 2026-12-03：沒資料時放示範用的).
///
/// It goes through the same pipeline as real days, so the demo draws exactly
/// what the wearer's own page will look like — the weekly trend cards and
/// their usual range included. Never saved, never sent to the AI.
///
/// Deterministic: day `i` back from [today] always gets the same figures.
Map<String, DailyGait> demoGaitHistory(DateTime today) {
  final out = <String, DailyGait>{};
  final day0 = DateTime(today.year, today.month, today.day);
  for (var back = 364; back >= 0; back--) {
    // Six worn days a week, so this week already has a grade.
    if (back % 7 == 5) continue;
    final rnd = Random(1000 + back);
    final date = day0.subtract(Duration(days: back));
    // A little more walking in the last few weeks, so the cards have a story.
    final trend = back < 21 ? 600 : 0;
    // Before the last twelve weeks, a slow climb over the year, so the year
    // chart has a story too (user 12/3：總覽要有年).
    final year = back >= 84 ? -((back - 84) * 700 ~/ 280) : 0;
    final steps = 4200 + trend + year + rnd.nextInt(1400);
    final cadence = 100 + rnd.nextInt(8); // steps per minute
    final walkingMs = (steps / cadence * 60000).round();
    final strideMs = (120000 / cadence).round(); // one stride = two steps
    final cv = 0.025 + rnd.nextDouble() * 0.015;
    final sd = strideMs * cv;
    FootGaitStats foot(double stanceShare) {
      final contacts = steps ~/ 2;
      final strides = contacts - 20;
      return FootGaitStats(
        contacts: contacts,
        walkingMs: walkingMs,
        stanceMs: (contacts * strideMs * stanceShare).round(),
        swingMs: (strides * strideMs * (1 - stanceShare)).round(),
        strides: strides,
        strideMs: strides * strideMs,
        strideSqMs: (strides * (strideMs * strideMs + sd * sd)).round(),
      );
    }

    out[gaitDateKey(date)] = DailyGait(
      date: gaitDateKey(date),
      steps: steps,
      feet: {GaitFoot.left: foot(0.63), GaitFoot.right: foot(0.61)},
      doubleSupportMs: (walkingMs * (0.25 + rnd.nextDouble() * 0.03)).round(),
      bothFeetWalkingMs: walkingMs,
    );
  }
  return out;
}
