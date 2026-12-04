import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/shared/providers/reminder_provider.dart';

/// Asks once whether to send the morning reminder. Closing the dialog any
/// other way than a button leaves it unanswered, and it is asked again next
/// time; the system's own permission prompt follows only after a yes.
///
/// Called when the app first opens (user 2026-12-03：第一次開 App 就問), and
/// still from the daily missions sheet for anyone who closed it unanswered.
Future<void> askReminderFirstTime(BuildContext context, WidgetRef ref) async {
  final settings = await ref.read(reminderSettingsProvider.future);
  if (!context.mounted || settings.asked) return;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('reminder_ask_dialog'),
      title: Text('reminder_ask_title'.tr()),
      content: Text('reminder_ask_body'.tr()),
      actions: [
        TextButton(
          key: const Key('reminder_ask_no'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('reminder_ask_no'.tr()),
        ),
        FilledButton(
          key: const Key('reminder_ask_yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('reminder_ask_yes'.tr()),
        ),
      ],
    ),
  );
  if (yes == null || !context.mounted) return;
  final notifier = ref.read(reminderSettingsProvider.notifier);
  if (yes) {
    await notifier.enable();
  } else {
    await notifier.declineFirstAsk();
  }
}
