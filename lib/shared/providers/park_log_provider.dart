import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/park/park_log.dart';

/// The 晨操 records kept on the phone: the `park` field the 公園晨操 game sends
/// with `gameActivity`, one record a day for the last 90 days.
class ParkLogNotifier extends Notifier<ParkLog> {
  Future<void>? _loading;

  @override
  ParkLog build() {
    _loading = _load();
    return const ParkLog();
  }

  Future<void> _load() async {
    var saved = const ParkLog();
    try {
      saved = ParkLog.decode(
        await loadLocalValue(LocalSavableKey.parkLog),
        today: clock.now(),
      );
    } catch (_) {
      // Unreadable storage: start empty rather than fail every later record.
    }
    if (!ref.mounted) return;
    state = saved;
  }

  /// Merges [record] into the day's record and saves; false when saving
  /// failed (the record still stays in memory for this run). Waits for the
  /// stored log first so an early report cannot overwrite the days kept.
  Future<bool> record(ParkRecord record) async {
    await _loading;
    if (!ref.mounted) return false;
    state = state.add(record, today: clock.now());
    try {
      await saveLocalValue(LocalSavableKey.parkLog, state.encode());
      return true;
    } catch (_) {
      return false;
    }
  }
}

final parkLogProvider = NotifierProvider<ParkLogNotifier, ParkLog>(
  ParkLogNotifier.new,
);
