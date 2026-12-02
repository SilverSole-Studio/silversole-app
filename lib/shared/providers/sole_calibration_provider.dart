import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/ble/sole_calibration.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/shared/providers/foot_side_calibration_provider.dart';
import 'package:silversole/shared/providers/foot_telemetry_provider.dart';

/// Where the calibrations are kept; tests swap this for memory.
class SoleCalibStorage {
  const SoleCalibStorage({required this.read, required this.write});

  final Future<String?> Function() read;
  final Future<void> Function(String value) write;
}

final soleCalibStorageProvider = Provider<SoleCalibStorage>(
  (ref) => SoleCalibStorage(
    read: () => loadLocalValue(LocalSavableKey.soleCalib),
    write: (v) => saveLocalValue(LocalSavableKey.soleCalib, v),
  ),
);

/// The connected soles' web slots (`left`/`right`/`unknown`/`other`, as
/// [soleCalibSlot]) mapped to each sole's `identityKey`.
final soleCalibSlotsProvider = Provider<Map<String, String>>((ref) {
  final primary = ref.watch(primarySoleKeyProvider);
  return {
    for (final d in ref.watch(connectedPairedSolesProvider))
      soleCalibSlot(
        footName: d.footSide?.name,
        primary: d.identityKey == primary,
      ): d.identityKey,
  };
});

/// 健康站校正存檔 of every sole the phone knows, by `identityKey`. Loaded from
/// storage once; expired records are dropped when read and when written.
class SoleCalibNotifier extends Notifier<Map<String, SoleCalib>> {
  late final Future<void> _loaded;

  @override
  Map<String, SoleCalib> build() {
    _loaded = _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final stored = await ref.read(soleCalibStorageProvider).read();
      final loaded = decodeSoleCalibs(stored, clock.now());
      // A save that raced the load keeps its own sole's newer record.
      state = {...loaded, ...state};
    } catch (e) {
      debugPrint('[SoleCalib] load failed: $e');
    }
  }

  /// Files a calibration the web page just made under the soles connected right
  /// now. True when at least one sole's record was stored; a message that is
  /// not a usable record, or names a slot no connected sole is in, changes
  /// nothing and never throws.
  Future<bool> saveFromWeb(Object? message) async {
    final parsed = parseSoleCalibMessage(message, clock.now());
    if (parsed == null) return false;
    final slots = ref.read(soleCalibSlotsProvider);
    final records = <String, SoleCalib>{};
    for (final e in parsed.feet.entries) {
      final key = slots[e.key];
      if (key == null) continue;
      records[key] = SoleCalib(
        at: parsed.at,
        axis: parsed.axis,
        base: e.value.base,
        ref: e.value.ref,
      );
    }
    if (records.isEmpty) return false;
    await _loaded;
    final now = clock.now();
    state = {
      for (final e in {...state, ...records}.entries)
        if (!e.value.isExpired(now)) e.key: e.value,
    };
    try {
      await ref.read(soleCalibStorageProvider).write(encodeSoleCalibs(state));
    } catch (e) {
      debugPrint('[SoleCalib] save failed: $e');
    }
    return true;
  }
}

final soleCalibProvider =
    NotifierProvider<SoleCalibNotifier, Map<String, SoleCalib>>(
      SoleCalibNotifier.new,
    );

/// What every game page is told about the connected soles' calibration: the
/// record composed from what each connected sole remembers, or null. Changes
/// when a calibration is saved or the soles connected change — the page
/// forwarders re-inject on every change.
final soleCalibForPagesProvider = Provider<Map<String, Object?>?>((ref) {
  return composeSoleCalib(
    ref.watch(soleCalibSlotsProvider),
    ref.watch(soleCalibProvider),
    clock.now(),
  );
});
