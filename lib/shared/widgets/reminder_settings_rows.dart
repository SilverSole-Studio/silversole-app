import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:silversole/core/notify/daily_reminder.dart';
import 'package:silversole/shared/providers/reminder_provider.dart';
import 'package:silversole/shared/widgets/settings_row.dart';

/// "9:00"-style text for [minutes] after midnight.
String reminderTimeText(int minutes) =>
    '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';

/// The daily reminder in Settings: a switch, and (while it is on) the time.
/// Turning it on asks the system for permission; when the phone's settings
/// have notifications switched off, the row says so and takes the wearer there.
class ReminderSettingsRows extends ConsumerWidget {
  const ReminderSettingsRows({super.key});

  Future<void> _toggle(WidgetRef ref, bool on) async {
    final notifier = ref.read(reminderSettingsProvider.notifier);
    if (!on) return notifier.disable();
    await notifier.enable();
    ref.invalidate(notificationsAllowedProvider);
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    ReminderSettings settings,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: settings.hour, minute: settings.minute),
    );
    if (picked == null) return;
    await ref
        .read(reminderSettingsProvider.notifier)
        .setMinutes(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(reminderSettingsProvider).value;
    if (settings == null) return const SizedBox.shrink();
    final allowed = ref.watch(notificationsAllowedProvider).value ?? true;
    final blocked = settings.enabled && !allowed;
    return Column(
      spacing: 8,
      children: [
        SettingsRow(
          icon: LucideIcons.bell,
          title: 'reminder_title'.tr(),
          subtitle: settings.enabled
              ? (blocked
                    ? 'reminder_blocked'.tr()
                    : 'reminder_on'.tr(args: [reminderTimeText(settings.minutes)]))
              : 'reminder_off'.tr(),
          onTap: blocked
              ? ph.openAppSettings
              : () => _toggle(ref, !settings.enabled),
          trailing: Switch(
            key: const Key('reminder_switch'),
            value: settings.enabled,
            onChanged: (v) => _toggle(ref, v),
          ),
        ),
        if (settings.enabled && !blocked)
          SettingsRow(
            key: const Key('reminder_time_row'),
            icon: LucideIcons.clock,
            title: 'reminder_time'.tr(),
            subtitle: reminderTimeText(settings.minutes),
            showChevron: true,
            onTap: () => _pickTime(context, ref, settings),
          ),
      ],
    );
  }
}
