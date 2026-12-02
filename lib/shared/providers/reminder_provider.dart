import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/notify/daily_reminder.dart';
import 'package:silversole/core/notify/local_notifications_gateway.dart';
import 'package:silversole/core/notify/reminder_scheduler.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/mission_plan_provider.dart';

/// The phone's notification service. Replaced by a fake in tests.
final reminderGatewayProvider = Provider<ReminderGateway>(
  (ref) => LocalNotificationsGateway(
    channelName: 'notif_channel_name'.tr(),
    channelDescription: 'notif_channel_description'.tr(),
  ),
);

/// Words come from the app's own translations.
String _tr(String key, {List<String>? args, Map<String, String>? namedArgs}) =>
    key.tr(args: args, namedArgs: namedArgs);

/// The saved [ReminderSettings]. Every change is saved (when the phone cannot
/// save, it holds for this run) and the schedule on the phone is made again.
class ReminderSettingsNotifier extends AsyncNotifier<ReminderSettings> {
  @override
  Future<ReminderSettings> build() async {
    try {
      return ReminderSettings.decode(
        await loadLocalValue(LocalSavableKey.dailyReminder),
      );
    } catch (_) {
      return const ReminderSettings();
    }
  }

  Future<ReminderSettings> _current() async =>
      state.value ?? await future;

  Future<void> _save(ReminderSettings value) async {
    state = AsyncData(value);
    try {
      await saveLocalValue(LocalSavableKey.dailyReminder, value.encode());
    } catch (_) {
      // Kept in memory only.
    }
  }

  /// The wearer said yes (the first question, or the Settings switch): asks
  /// the system for permission and, when it is given, turns the reminder on
  /// and schedules it. Returns whether the reminder is on. A refusal leaves it
  /// off and is not asked about again by the app itself.
  Future<bool> enable() async {
    final gateway = ref.read(reminderGatewayProvider);
    var allowed = false;
    try {
      allowed = await gateway.requestPermission();
    } catch (_) {
      allowed = false;
    }
    await _save((await _current()).copyWith(enabled: allowed, asked: true));
    await resync();
    return allowed;
  }

  Future<void> disable() async {
    await _save((await _current()).copyWith(enabled: false, asked: true));
    await resync();
  }

  /// "No thanks" to the first question: remembered, never asked again.
  Future<void> declineFirstAsk() async =>
      _save((await _current()).copyWith(enabled: false, asked: true));

  Future<void> setMinutes(int minutes) async {
    await _save((await _current()).copyWith(minutes: minutes));
    await resync();
  }

  /// Puts the next days' reminders on the phone from the record as it is now
  /// (see [syncReminders]). Never throws: a phone without the service just
  /// has no reminder.
  Future<ReminderSyncResult?> resync() async {
    try {
      final settings = await _current();
      // Never asked and never on: leave the phone's notifications alone.
      if (!settings.enabled && !settings.asked) return null;
      final now = clock.now();
      final inputs = await loadPlanInputs(
        today: now,
        realGait: ref.read(realGaitEnabledProvider),
      );
      // Today's plan is the one already shown when there is one.
      final saved = MissionPlan.tryDecode(
        await loadLocalValue(LocalSavableKey.dailyMissionPlan),
      );
      return await syncReminders(
        gateway: ref.read(reminderGatewayProvider),
        settings: settings,
        now: now,
        planFor: (day) => saved != null && saved.day == gaitDateKey(day)
            ? saved
            : inputs.planFor(day),
        tr: _tr,
      );
    } catch (_) {
      return null;
    }
  }
}

final reminderSettingsProvider =
    AsyncNotifierProvider<ReminderSettingsNotifier, ReminderSettings>(
      ReminderSettingsNotifier.new,
    );

/// Whether the system currently allows notifications (false when the wearer
/// switched them off in the phone's settings after saying yes here).
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  try {
    return await ref.read(reminderGatewayProvider).permissionGranted();
  } catch (_) {
    return false;
  }
});

/// Keeps the schedule current for the whole app session: once at launch and
/// every time the app comes back to the front (the record may have moved).
/// Watched by the app root.
final reminderSyncProvider = Provider<void>((ref) {
  final observer = _ResumeObserver(
    () => unawaited(ref.read(reminderSettingsProvider.notifier).resync()),
  );
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  unawaited(
    ref.read(reminderSettingsProvider.future).then(
      (_) => ref.read(reminderSettingsProvider.notifier).resync(),
    ),
  );
});

class _ResumeObserver with WidgetsBindingObserver {
  _ResumeObserver(this.onResume);

  final VoidCallback onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}
