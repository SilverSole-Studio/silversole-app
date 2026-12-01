import 'package:silversole/core/gait/daily_gait.dart';

/// 2026-11-02, a Monday: week 0 of every history built here.
final gaitWeeksMonday = DateTime(2026, 11, 2);

/// A two-sole day with the given steps, cadence (steps/min), symmetry
/// (shorter over longer stance), stride variation and double-support share.
DailyGait gaitDay(
  DateTime date, {
  int steps = 3000,
  double cadence = 100,
  double symmetry = 0.95,
  double cv = 0.03,
  double doubleSupport = 0.25,
  bool twoSoles = true,
}) {
  const strideMs = 1200;
  const stance = 700.0;
  final walkingMs = (steps / cadence * 60000).round();
  final contacts = steps ~/ 2;
  final strides = contacts - 1;
  final sd = cv * strideMs;
  FootGaitStats foot(double stanceMs) => FootGaitStats(
    contacts: contacts,
    walkingMs: walkingMs,
    stanceMs: (stanceMs * contacts).round(),
    swingMs: 450 * strides,
    strides: strides,
    strideMs: strideMs * strides,
    strideSqMs: (strides * (strideMs * strideMs + sd * sd)).round(),
  );
  return DailyGait(
    date: gaitDateKey(date),
    steps: steps,
    feet: {
      GaitFoot.left: foot(stance),
      if (twoSoles) GaitFoot.right: foot(stance * symmetry),
    },
    doubleSupportMs: twoSoles ? (doubleSupport * walkingMs).round() : 0,
    bothFeetWalkingMs: twoSoles ? walkingMs : 0,
  );
}

/// [days] worn days in week [week] (0 = [gaitWeeksMonday]'s week), all alike.
Map<String, DailyGait> gaitWeek(
  int week, {
  int days = 5,
  int steps = 3000,
  double cadence = 100,
  double symmetry = 0.95,
  double cv = 0.03,
  double doubleSupport = 0.25,
  bool twoSoles = true,
}) => {
  for (var i = 0; i < days; i++)
    gaitDateKey(
      DateTime(
        gaitWeeksMonday.year,
        gaitWeeksMonday.month,
        gaitWeeksMonday.day + week * 7 + i,
      ),
    ): gaitDay(
      DateTime(
        gaitWeeksMonday.year,
        gaitWeeksMonday.month,
        gaitWeeksMonday.day + week * 7 + i,
      ),
      steps: steps,
      cadence: cadence,
      symmetry: symmetry,
      cv: cv,
      doubleSupport: doubleSupport,
      twoSoles: twoSoles,
    ),
};

/// [weeks] identical weeks from week 0.
Map<String, DailyGait> gaitUsual(int weeks) => {
  for (var w = 0; w < weeks; w++) ...gaitWeek(w),
};

/// The Sunday of week [week]: a "today" on which that week is over.
DateTime gaitSundayOf(int week) => DateTime(
  gaitWeeksMonday.year,
  gaitWeeksMonday.month,
  gaitWeeksMonday.day + week * 7 + 6,
  12,
);
