import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/ble/sole_calibration.dart';
import 'package:silversole/core/ble/sole_sample_bus.dart';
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
    if (ref.mounted) ref.read(soleCalibLoadedProvider.notifier).done();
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
    await _store(records);
    return true;
  }

  /// Files the calibrations the one-minute stand made, by sole key (see
  /// `StandCalibCollector`). Those soles stop being suspect.
  Future<void> saveMeasured(Map<String, SoleCalib> records) async {
    if (records.isEmpty) return;
    await _store(records);
  }

  Future<void> _store(Map<String, SoleCalib> records) async {
    await _loaded;
    if (!ref.mounted) return;
    ref.read(soleCalibSuspectProvider.notifier).clear(records.keys);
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

/// Whether the stored calibrations have been read, so "never calibrated" is
/// not said of a sole while they are still loading.
class SoleCalibLoaded extends Notifier<bool> {
  @override
  bool build() => false;

  void done() => state = true;
}

final soleCalibLoadedProvider = NotifierProvider<SoleCalibLoaded, bool>(
  SoleCalibLoaded.new,
);

/// The soles whose calibration no longer fits how they are worn
/// ([SoleDriftWatch] said so), until they are calibrated again. Kept for this
/// run only: a sole still worn the new way is noticed again next time.
class SoleCalibSuspect extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void add(String key) {
    if (!state.contains(key)) state = {...state, key};
  }

  void clear(Iterable<String> keys) {
    final left = state.difference(keys.toSet());
    if (left.length != state.length) state = left;
  }
}

final soleCalibSuspectProvider =
    NotifierProvider<SoleCalibSuspect, Set<String>>(SoleCalibSuspect.new);

/// Feeds every raw sample to a [SoleDriftWatch] against that sole's
/// calibration. Watched by the home screen so it runs while the app is used.
final soleDriftWatcherProvider = Provider<void>((ref) {
  final watch = SoleDriftWatch();
  final sub = ref.watch(soleSampleBusProvider).stream.listen((sample) {
    final key = sample.identityKey;
    final calib = ref.read(soleCalibProvider)[key];
    final suspect = watch.add(
      key,
      clock.now().millisecondsSinceEpoch,
      pitch: sample.data.pitch,
      pressure: sample.data.pressure,
      calib: calib,
    );
    if (suspect) ref.read(soleCalibSuspectProvider.notifier).add(key);
  });
  ref.listen(soleCalibProvider, (before, now) {
    for (final e in now.entries) {
      if (before?[e.key] != e.value) watch.reset(e.key);
    }
  });
  ref.onDispose(sub.cancel);
});

/// What the home screen asks of the wearer about calibrating.
enum SoleCalibNeed {
  /// Nothing: no sole connected, or every connected one is calibrated.
  none,

  /// A connected sole was never calibrated.
  first,

  /// A connected sole's calibration no longer fits.
  again,
}

final soleCalibNeedProvider = Provider<SoleCalibNeed>((ref) {
  if (!ref.watch(soleCalibLoadedProvider)) return SoleCalibNeed.none;
  final keys = ref.watch(soleCalibSlotsProvider).values;
  final calibs = ref.watch(soleCalibProvider);
  final suspect = ref.watch(soleCalibSuspectProvider);
  if (keys.any((k) => !calibs.containsKey(k))) return SoleCalibNeed.first;
  if (keys.any(suspect.contains)) return SoleCalibNeed.again;
  return SoleCalibNeed.none;
});
