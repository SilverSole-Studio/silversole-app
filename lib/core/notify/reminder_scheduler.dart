import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/notify/daily_reminder.dart';

/// Turns a translation key into text, with positional `{}` arguments or named
/// `{name}` ones. In the app this is easy_localization's `tr`; tests give
/// their own.
typedef Translate =
    String Function(
      String key, {
      List<String>? args,
      Map<String, String>? namedArgs,
    });

/// The words of a reminder, ready to show.
class ReminderText {
  const ReminderText(this.title, this.body);

  final String title;
  final String body;

  @override
  bool operator ==(Object other) =>
      other is ReminderText && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(title, body);

  @override
  String toString() => 'ReminderText($title / $body)';
}

/// [message] in words. The title names the game by the name its mission card
/// shows; the body is the "main basis" sentence (plus "already N weeks" when
/// it has that tail), or the practice theme alone, or the fixed plain line.
ReminderText renderReminder(ReminderMessage message, Translate tr) {
  final gameId = message.gameId;
  final title = gameId == null
      ? tr(message.titleKey)
      : tr(message.titleKey, args: [tr(MissionCatalog.titleKey(gameId))]);
  final why = message.why;
  final focus = message.focus;
  final String body;
  if (why != null) {
    final weeks = why.weeksKey;
    body =
        tr(why.translationKey, namedArgs: why.args) +
        (weeks == null ? '' : tr(weeks, namedArgs: why.args));
  } else if (focus != null) {
    body = tr(message.bodyKey, args: [tr(focus.translationKey)]);
  } else {
    body = tr(message.bodyKey);
  }
  return ReminderText(title, body);
}

/// What the phone has to offer. An interface so the scheduling logic is tested
/// without a phone; the real one is `LocalNotificationsGateway`.
abstract class ReminderGateway {
  /// Whether the wearer has allowed notifications (nothing is asked here).
  Future<bool> permissionGranted();

  /// Shows the system's permission prompt when it can still be shown; true
  /// when notifications are allowed afterwards.
  Future<bool> requestPermission();

  /// Removes every reminder this app scheduled.
  Future<void> cancelAll();

  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
  });
}

/// Why [syncReminders] did or did not schedule.
enum ReminderSyncResult {
  /// Scheduled the next [reminderDaysAhead] reminders.
  scheduled,

  /// The wearer turned the reminder off: everything was cancelled.
  off,

  /// On, but the system does not allow notifications (or refused to schedule):
  /// everything was cancelled and nothing is asked here.
  notAllowed,
}

/// Puts the reminders of the next [reminderDaysAhead] days on the phone, from
/// scratch: the old ones are cancelled first, so changing the time or the
/// record never leaves a stale one behind.
///
/// [planFor] gives the plan of a given day (the saved one for today, the
/// coach's for the days after); [tr] turns it into words. Nothing here leaves
/// the phone: the notifications are scheduled with the phone's own alarm.
///
/// A phone that fails to schedule is not an error for the wearer: the first
/// failure stops the run and the result is [ReminderSyncResult.notAllowed].
Future<ReminderSyncResult> syncReminders({
  required ReminderGateway gateway,
  required ReminderSettings settings,
  required DateTime now,
  required MissionPlan Function(DateTime day) planFor,
  required Translate tr,
}) async {
  await gateway.cancelAll();
  if (!settings.enabled) return ReminderSyncResult.off;
  if (!await gateway.permissionGranted()) return ReminderSyncResult.notAllowed;
  final times = reminderTimes(now, settings.minutes);
  for (var i = 0; i < times.length; i++) {
    final at = times[i];
    final text = renderReminder(
      reminderMessageFor(planFor(DateTime(at.year, at.month, at.day))),
      tr,
    );
    try {
      await gateway.schedule(
        id: reminderIdBase + i,
        at: at,
        title: text.title,
        body: text.body,
      );
    } catch (_) {
      return ReminderSyncResult.notAllowed;
    }
  }
  return ReminderSyncResult.scheduled;
}
