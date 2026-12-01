import 'dart:convert';

import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/missions/mission_plan.dart';

/// The reminder time when the wearer has not picked one: 9:00, in minutes
/// after midnight.
const defaultReminderMinutes = 9 * 60;

/// How many days ahead are scheduled in one go. The phone shows them even if
/// the app is not opened in between; every opening puts them in again from
/// the latest record.
const reminderDaysAhead = 7;

/// First id of the scheduled notifications; day `n` ahead is this plus `n`.
const reminderIdBase = 7100;

/// The wearer's choices about the daily reminder, kept on the phone only.
///
/// [asked] is true once the app has put the question to the wearer (the first
/// time they see the daily missions): a "no" there, or a refusal at the
/// system's own permission prompt, is not asked about again. The switch in
/// Settings is always there to turn it on later.
class ReminderSettings {
  const ReminderSettings({
    this.enabled = false,
    this.minutes = defaultReminderMinutes,
    this.asked = false,
  });

  final bool enabled;

  /// Minutes after midnight, 0 to 1439.
  final int minutes;
  final bool asked;

  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;

  ReminderSettings copyWith({bool? enabled, int? minutes, bool? asked}) =>
      ReminderSettings(
        enabled: enabled ?? this.enabled,
        minutes: minutes ?? this.minutes,
        asked: asked ?? this.asked,
      );

  String encode() =>
      jsonEncode({'enabled': enabled, 'minutes': minutes, 'asked': asked});

  /// The defaults for nothing or anything this app did not write.
  static ReminderSettings decode(String? raw) {
    if (raw == null) return const ReminderSettings();
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return const ReminderSettings();
      final minutes = json['minutes'];
      return ReminderSettings(
        enabled: json['enabled'] == true,
        minutes: minutes is int && minutes >= 0 && minutes < 1440
            ? minutes
            : defaultReminderMinutes,
        asked: json['asked'] == true,
      );
    } on FormatException {
      return const ReminderSettings();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderSettings &&
      other.enabled == enabled &&
      other.minutes == minutes &&
      other.asked == asked;

  @override
  int get hashCode => Object.hash(enabled, minutes, asked);
}

/// The moments of the next [days] reminders, in the phone's local time: today
/// at [minutes] when that is still ahead of [now], otherwise tomorrow, then
/// one a day. Built from the calendar date, not by adding 24 hours, so a day
/// with a clock change still lands on the chosen time.
List<DateTime> reminderTimes(
  DateTime now,
  int minutes, {
  int days = reminderDaysAhead,
}) {
  DateTime at(int plusDays) => DateTime(
    now.year,
    now.month,
    now.day + plusDays,
    minutes ~/ 60,
    minutes % 60,
  );
  final first = at(0).isAfter(now) ? 0 : 1;
  return [for (var i = 0; i < days; i++) at(first + i)];
}

/// What one reminder says, as translation keys so it follows the app's
/// language: [titleKey] with [gameId]'s name as its argument when there is
/// one, and a body made of [why] (the "main basis" sentence the AI coach
/// works out from the wearer's own numbers) or, when the numbers are
/// missing, only the practice theme [focus], or a fixed plain line.
class ReminderMessage {
  const ReminderMessage({
    required this.titleKey,
    required this.bodyKey,
    this.gameId,
    this.focus,
    this.why,
  });

  final String titleKey;
  final String bodyKey;

  /// The game the title names; null when nothing stands out.
  final String? gameId;
  final FocusArea? focus;
  final FindingExplanation? why;

  /// No weak spot found: the plan is ready, nothing in particular to practise.
  bool get isPlain => gameId == null;
}

const reminderTitleFocusKey = 'push_title_focus';
const reminderTitlePlainKey = 'push_title_plain';
const reminderBodyPlainKey = 'push_body_plain';
const reminderBodyFocusKey = 'push_body_focus';

/// The reminder for [plan]. With a weak spot (the first mission the AI coach
/// picked for one) it names that game and gives the main basis; without, it
/// says the three missions are ready. A pure function: only what the coach
/// already put in the plan, nothing new is judged here.
ReminderMessage reminderMessageFor(MissionPlan plan) {
  for (final item in plan.items) {
    if (item.focus == null) continue;
    return ReminderMessage(
      titleKey: reminderTitleFocusKey,
      bodyKey: item.why == null ? reminderBodyFocusKey : item.why!.translationKey,
      gameId: item.id,
      focus: item.focus,
      why: item.why,
    );
  }
  return const ReminderMessage(
    titleKey: reminderTitlePlainKey,
    bodyKey: reminderBodyPlainKey,
  );
}
