import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/shared/models/ble_paired_device_model.dart';
import 'package:silversole/shared/models/foot_side.dart';

enum LocalSavableKey {
  deviceId('device_id'),
  identity('identity'),
  // The old 深色模式 switch (the _v2 key; the first one was written as 'true'
  // for everyone by accident). The switch is gone — light or dark is part of the
  // theme now — and this is only read once, to turn an old 經典 theme into 極簡科技
  // 白 or 黑 (see AppThemeVariant.fromStored).
  darkMode('dark_mode_v2'),
  textSize('text_size'),
  themeVariant('theme_variant'),
  transmissionMethod('transmission_method'),
  pairedDevices('paired_devices'),
  firmwareDevMode('firmware_dev_mode'),
  lastFootCheck('last_foot_check'),
  gaitHistory('gait_history'),
  gameActivity('game_activity'),
  // 公園晨操紀錄：一天一筆（坐下站起、單腳站），留 90 天；只存在這支手機。
  parkLog('park_log'),
  dailyMissionPlan('daily_mission_plan'),
  // The old 每日任務-only consent. Read once to carry a "no" over; never written
  // any more (see AiMissionsConsentNotifier).
  aiMissionsConsent('ai_missions_consent'),
  aiFeaturesConsent('ai_features_consent'),
  // 2026-12-03：去識別化後用於改進分析與同齡參考範圍（另外勾，可關）。
  dataImproveConsent('data_improve_consent'),
  weeklyGaitSummary('weekly_gait_summary'),
  fakeSubscription('fake_subscription'),
  diamondExercise('diamond_exercise'),
  focusProgress('focus_progress'),
  // Which game worked for which practice area, for this wearer (phone only).
  gameEffects('game_effects'),
  // The daily reminder: on or off, the time, whether it was asked about.
  dailyReminder('daily_reminder'),
  // 體適能：出生年、性別（選填，只存在這支手機）與小測驗結果。
  profileBirthYear('profile_birth_year'),
  profileSex('profile_sex'),
  fitnessResults('fitness_results'),
  // Per-wearer percentile estimator and personalised activity head (lib/core/
  // personal/); on the phone only, never uploaded.
  personalNorm('personal_norm'),
  personalHead('personal_head'),
  // 健康站校正存檔 per sole (identityKey → record); phone only. See
  // lib/core/ble/sole_calibration.dart.
  soleCalib('sole_calib'),
  // 週任務：每天看到做完幾個今日任務、開過的寶箱（等網頁錢包來領金幣）。
  missionDoneTally('mission_done_tally'),
  walletGrants('wallet_grants');

  const LocalSavableKey(this.value);

  final String value;
}

Future<void> saveLocalValue(LocalSavableKey key, String value) async {
  final pref = await SharedPreferences.getInstance();
  await pref.setString(key.value, value);
}

Future<String?> loadLocalValue(LocalSavableKey key) async {
  final pref = await SharedPreferences.getInstance();
  return pref.getString(key.value);
}

Future<void> setLocalPairedDevices(List<BlePairedDevice> devicesList) async {
  final prefs = await SharedPreferences.getInstance();
  final list = devicesList.map((item) => jsonEncode(item.toJson())).toList();
  await prefs.setStringList(LocalSavableKey.pairedDevices.value, list);
}

Future<void> setLocalPreferredDevice(BlePairedDevice target) async {
  final devicesList = await loadLocalPairedDevices() ?? [];
  final list = devicesList
      .map(
        (item) =>
            item.copyWith(isPreferred: item.identityKey == target.identityKey),
      )
      .toList();
  await setLocalPairedDevices(list);
}

Future<void> addOrUpdateLocalPairedDevice(BlePairedDevice device) async {
  final devicesList = await loadLocalPairedDevices() ?? [];
  await setLocalPairedDevices(upsertPairedDevice(devicesList, device));
}

/// Records [device] in [list], replacing every entry that is the same sole.
///
/// An entry is the same sole when it has the same chip ID, or the same address
/// with no conflicting ID — the latter is a sole paired on old firmware, which
/// picks up its ID here once it reports one. When several entries match (an
/// old address-only entry and a newer one with the ID), they collapse into one
/// at the first entry's position. [device] supplies every field except that
/// the entries keep a known ID, the primary-device flag and the foot side — a
/// side [device] names wins, so a manual re-assignment can change it, but an
/// update that names none never wipes the one on record.
List<BlePairedDevice> upsertPairedDevice(
  List<BlePairedDevice> list,
  BlePairedDevice device,
) {
  bool isSame(BlePairedDevice entry) {
    final id = device.deviceId;
    if (id != null && entry.deviceId == id) return true;
    if (entry.remoteId != device.remoteId) return false;
    return id == null || entry.deviceId == null;
  }

  final matches = list.where(isSame).toList();
  if (matches.isEmpty) return [...list, device];

  final merged = device.copyWith(
    deviceId:
        device.deviceId ?? matches.map((d) => d.deviceId).nonNulls.firstOrNull,
    isPreferred: matches.any((d) => d.isPreferred),
    footSide:
        device.footSide ?? matches.map((d) => d.footSide).nonNulls.firstOrNull,
  );
  final first = list.indexWhere(isSame);
  return [
    for (var i = 0; i < list.length; i++)
      if (i == first) merged else if (!isSame(list[i])) list[i],
  ];
}

/// Marks the sole keyed [identityKey] as worn on [side], clearing that side
/// from every other entry — one foot cannot have two soles. A null [side]
/// only clears the target's own side.
List<BlePairedDevice> assignFootSide(
  List<BlePairedDevice> list,
  String identityKey,
  FootSide? side,
) => [
  for (final entry in list)
    if (entry.identityKey == identityKey)
      entry.copyWith(footSide: side)
    else if (side != null && entry.footSide == side)
      entry.copyWith(footSide: null)
    else
      entry,
];

Future<void> setLocalFootSide(String identityKey, FootSide? side) async {
  final list = await loadLocalPairedDevices() ?? [];
  await setLocalPairedDevices(assignFootSide(list, identityKey, side));
}

Future<void> removeLocalPairedDevice(BlePairedDevice targetDevice) async {
  var devicesList = await loadLocalPairedDevices();
  if (devicesList == null || devicesList.isEmpty) return;
  devicesList = devicesList
      .where((item) => item.identityKey != targetDevice.identityKey)
      .toList();
  await setLocalPairedDevices(devicesList);
}

Future<List<BlePairedDevice>?> loadLocalPairedDevices() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs
      .getStringList(LocalSavableKey.pairedDevices.value)
      ?.map(
        (item) =>
            BlePairedDevice.fromJson(jsonDecode(item) as Map<String, dynamic>),
      )
      .toList();
}
