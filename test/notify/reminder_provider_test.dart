import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/notify/daily_reminder.dart';
import 'package:silversole/core/notify/reminder_scheduler.dart';
import 'package:silversole/shared/providers/reminder_provider.dart';

class _Gateway implements ReminderGateway {
  _Gateway({this.allow = true});

  bool allow;
  int asked = 0;
  int scheduled = 0;
  int cancels = 0;

  @override
  Future<bool> permissionGranted() async => allow;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allow;
  }

  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled = 0;
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
  }) async => scheduled++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer make(_Gateway g) {
    final c = ProviderContainer(
      overrides: [reminderGatewayProvider.overrideWithValue(g)],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<ReminderSettings> saved() async => ReminderSettings.decode(
    await loadLocalValue(LocalSavableKey.dailyReminder),
  );

  test('nothing is asked of the phone before the wearer says yes', () async {
    final g = _Gateway();
    final c = make(g);
    final s = await c.read(reminderSettingsProvider.future);
    expect(s, const ReminderSettings());
    expect(await c.read(reminderSettingsProvider.notifier).resync(), isNull);
    expect(g.asked, 0);
    expect(g.cancels, 0);
  });

  test('yes: permission asked once, on, saved, seven days scheduled', () async {
    final g = _Gateway();
    final c = make(g);
    await c.read(reminderSettingsProvider.future);
    expect(await c.read(reminderSettingsProvider.notifier).enable(), isTrue);
    expect(g.asked, 1);
    expect(g.scheduled, reminderDaysAhead);
    final s = await saved();
    expect(s.enabled, isTrue);
    expect(s.asked, isTrue);
    expect(s.minutes, defaultReminderMinutes);
  });

  test('refused at the system prompt: stays off and is not asked again', () async {
    final g = _Gateway(allow: false);
    final c = make(g);
    await c.read(reminderSettingsProvider.future);
    expect(await c.read(reminderSettingsProvider.notifier).enable(), isFalse);
    final s = await saved();
    expect(s.enabled, isFalse);
    expect(s.asked, isTrue);
    expect(g.scheduled, 0);
  });

  test('turning it off cancels what was scheduled; a new time reschedules', () async {
    final g = _Gateway();
    final c = make(g);
    final n = c.read(reminderSettingsProvider.notifier);
    await c.read(reminderSettingsProvider.future);
    await n.enable();
    await n.setMinutes(7 * 60 + 30);
    expect(g.scheduled, reminderDaysAhead);
    expect((await saved()).minutes, 450);
    await n.disable();
    expect(g.scheduled, 0);
    expect((await saved()).enabled, isFalse);
  });

  test('"no thanks" to the first question is saved and schedules nothing', () async {
    final g = _Gateway();
    final c = make(g);
    await c.read(reminderSettingsProvider.future);
    await c.read(reminderSettingsProvider.notifier).declineFirstAsk();
    final s = await saved();
    expect(s.asked, isTrue);
    expect(s.enabled, isFalse);
    expect(g.asked, 0);
  });
}
