import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:silversole/core/notify/reminder_scheduler.dart';
import 'package:timezone/timezone.dart' as tz;

const _channelId = 'daily_reminder';

/// [ReminderGateway] on the phone's own notification and alarm services
/// (flutter_local_notifications). No server and no push token are involved.
///
/// Android 13+ asks for POST_NOTIFICATIONS and iOS for its alert permission,
/// each through [requestPermission]; the app calls it only after the wearer
/// has said yes to its own question first. Scheduled with
/// `inexactAllowWhileIdle`, so the "exact alarm" permission is not needed: a
/// reminder may come a few minutes late, which suits "this morning".
class LocalNotificationsGateway implements ReminderGateway {
  LocalNotificationsGateway({
    required this.channelName,
    required this.channelDescription,
    FlutterLocalNotificationsPlugin? plugin,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final String channelName;
  final String channelDescription;
  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _init;

  Future<void> _ensureInit() => _init ??= _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/launcher_icon'),
      // Nothing is asked at start-up; see [requestPermission].
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    ),
  );

  bool get _android => !kIsWeb && Platform.isAndroid;
  bool get _ios => !kIsWeb && Platform.isIOS;

  @override
  Future<bool> permissionGranted() async {
    await _ensureInit();
    if (_android) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.areNotificationsEnabled() ??
          false;
    }
    if (_ios) {
      final options = await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      return options?.isEnabled ?? false;
    }
    return false;
  }

  @override
  Future<bool> requestPermission() async {
    await _ensureInit();
    if (_android) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    if (_ios) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true) ??
          false;
    }
    return false;
  }

  @override
  Future<void> cancelAll() async {
    await _ensureInit();
    await _plugin.cancelAllPendingNotifications();
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
  }) async {
    await _ensureInit();
    await _plugin.zonedSchedule(
      id: id,
      // One notification per day, each at an exact instant: UTC names that
      // instant without needing the phone's time zone database.
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          channelName,
          channelDescription: channelDescription,
        ),
        iOS: const DarwinNotificationDetails(presentSound: true),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}
