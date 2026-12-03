import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/missions/weekly_missions.dart';
import 'package:silversole/shared/providers/game_activity_provider.dart';
import 'package:silversole/shared/providers/home_data_providers.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// The daily missions seen done each day (see [MissionDoneTally]).
class MissionDoneTallyNotifier extends Notifier<MissionDoneTally> {
  Future<void>? _loading;

  @override
  MissionDoneTally build() {
    _loading = _load();
    return const MissionDoneTally();
  }

  Future<void> _load() async {
    var saved = const MissionDoneTally();
    try {
      saved = MissionDoneTally.decode(
        await loadLocalValue(LocalSavableKey.missionDoneTally),
      );
    } catch (_) {}
    if (!ref.mounted) return;
    // A count seen while loading is kept if it is higher.
    var merged = saved;
    for (final e in state.byDay.entries) {
      merged = merged.seen(DateTime.parse(e.key), e.value);
    }
    state = merged;
  }

  Future<void> seen(int done) async {
    await _loading;
    if (!ref.mounted) return;
    final next = state.seen(clock.now(), done);
    if (identical(next, state)) return;
    state = next;
    try {
      await saveLocalValue(LocalSavableKey.missionDoneTally, state.encode());
    } catch (_) {}
  }
}

final missionDoneTallyProvider =
    NotifierProvider<MissionDoneTallyNotifier, MissionDoneTally>(
      MissionDoneTallyNotifier.new,
    );

/// Keeps [missionDoneTallyProvider] up with today's missions; watched by the
/// home screen, which shows them.
final missionTallyKeeperProvider = Provider<void>((ref) {
  ref.listen(todayMissionLinesProvider, (_, lines) {
    if (lines == null) return;
    final done = lines.where((l) => l.done).length;
    unawaited(ref.read(missionDoneTallyProvider.notifier).seen(done));
  }, fireImmediately: true);
});

/// Chests opened, waiting for (or already paid by) the games' wallet.
class WalletGrantsNotifier extends Notifier<WalletGrants> {
  Future<void>? _loading;

  @override
  WalletGrants build() {
    _loading = _load();
    return const WalletGrants();
  }

  Future<void> _load() async {
    var saved = const WalletGrants();
    try {
      saved = WalletGrants.decode(
        await loadLocalValue(LocalSavableKey.walletGrants),
      );
    } catch (_) {}
    if (!ref.mounted) return;
    var merged = saved;
    for (final g in state.list) {
      merged = merged.add(g);
    }
    state = merged;
  }

  /// Opens chest [chest] of [progress]'s week: true when it was newly opened
  /// (reached and not opened before).
  Future<bool> open(WeeklyProgress progress, int chest) async {
    await _loading;
    if (!ref.mounted) return false;
    if (!progress.openable.contains(chest)) return false;
    final id = WalletGrant.chestId(progress.week, chest);
    if (state.has(id)) return false;
    state = state.add(
      WalletGrant(
        id: id,
        gold: weeklyChests[chest].gold,
        at: clock.now().millisecondsSinceEpoch,
      ),
    );
    try {
      await saveLocalValue(LocalSavableKey.walletGrants, state.encode());
    } catch (_) {}
    return true;
  }

  /// What `walletGrants` answers a game page: every kept grant; the wallet
  /// pays the ones it has not paid.
  Future<List<Map<String, Object>>> answer() async {
    await _loading;
    return [for (final g in state.list) g.toJson()];
  }
}

final walletGrantsProvider =
    NotifierProvider<WalletGrantsNotifier, WalletGrants>(
      WalletGrantsNotifier.new,
    );

/// This week's goals and chests.
final weeklyProgressProvider = Provider<WeeklyProgress>((ref) {
  ref.watch(missionTallyKeeperProvider);
  return weeklyProgress(
    today: clock.now(),
    activity: ref.watch(gameActivityProvider),
    missionsDone: ref.watch(missionDoneTallyProvider).byDay,
    lastFootCheck: ref.watch(lastFootCheckProvider),
  );
});

/// 本週運動 (user 12/3：記單日太壓迫): this week's game minutes against the
/// week's goal, in the shape the home cards used for the day.
class ExerciseWeek {
  const ExerciseWeek({required this.minutes});

  final int minutes;

  int get goal => WeeklyGoal.minutes.need;

  int get remaining => (goal - minutes).clamp(0, goal);

  bool get reached => minutes >= goal;

  double get fraction => (minutes / goal).clamp(0.0, 1.0);
}

final exerciseWeekProvider = Provider<ExerciseWeek>(
  (ref) => ExerciseWeek(
    minutes: ref.watch(weeklyProgressProvider).have[WeeklyGoal.minutes] ?? 0,
  ),
);
