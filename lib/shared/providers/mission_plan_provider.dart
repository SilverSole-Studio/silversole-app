import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/game_effect.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/gait_history.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/missions/rule_planner.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// [loadLocalValue], or null when the phone's storage cannot be read: the
/// plan is then made from what is left rather than not at all.
Future<String?> _tryLoad(LocalSavableKey key) async {
  try {
    return await loadLocalValue(key);
  } catch (_) {
    return null;
  }
}

/// What a plan is made from, read from what is stored on the phone (the
/// providers fill in after launch; a plan made from a half-loaded record
/// would think the wearer never played or never checked).
class PlanInputs {
  const PlanInputs({
    required this.activity,
    required this.lastFootCheck,
    required this.gait,
    required this.effects,
  });

  final GameActivityLog activity;
  final FootCheckRecord? lastFootCheck;
  final Map<String, DailyGait>? gait;
  final GameEffectBook effects;

  MissionPlan planFor(DateTime day) => planByRules(
    today: day,
    activity: activity,
    lastFootCheck: lastFootCheck,
    gaitHistory: gait,
    effects: effects,
  );
}

/// Reads the inputs. The record of which game worked is brought up to date
/// first ([updateGameEffects], judging the practice periods that are due) and
/// saved when it changed. Unreadable parts count as empty.
Future<PlanInputs> loadPlanInputs({
  required DateTime today,
  required bool realGait,
}) async {
  final activity = GameActivityLog.decode(
    await _tryLoad(LocalSavableKey.gameActivity),
    today: today,
  );
  final lastFootCheck = FootCheckRecord.tryDecode(
    await _tryLoad(LocalSavableKey.lastFootCheck),
  );
  final gait = realGait
      ? decodeGaitHistory(await _tryLoad(LocalSavableKey.gaitHistory))
      : null;
  var effects = GameEffectBook.tryDecode(
    await _tryLoad(LocalSavableKey.gameEffects),
  );
  final judged = updateGameEffects(
    book: effects,
    progress: FocusProgress.tryDecode(
      await _tryLoad(LocalSavableKey.focusProgress),
    ),
    activity: activity,
    today: today,
  );
  if (judged.encode() != effects.encode()) {
    effects = judged;
    await _trySave(LocalSavableKey.gameEffects, effects.encode());
  }
  return PlanInputs(
    activity: activity,
    lastFootCheck: lastFootCheck,
    gait: gait,
    effects: effects,
  );
}

/// Today's missions: the plan saved for today, or — the first time the sheet
/// opens that day — one made by [planByRules] (the AI coach: it finds what the
/// wearer's own record says could use practice and picks the games for it,
/// favouring the ones that have worked for this wearer) and saved. Nothing is
/// sent anywhere and no language model is asked.
///
/// Storage that cannot be read or written never leaves the sheet without
/// missions: unreadable parts count as empty, and a plan that could not be
/// saved is still returned (the next opening makes it again).
///
/// A saved plan with fewer than [missionsPerDay] missions the app still knows
/// (the catalog changed since) is made again, and so is one an older build
/// saved from the server (it is not read back).
///
/// Disposed with the sheet, so the next opening reads the clock again.
class TodayMissionPlanNotifier extends AsyncNotifier<MissionPlan> {
  @override
  Future<MissionPlan> build() async {
    final today = clock.now();
    final realGait = ref.read(realGaitEnabledProvider);

    final decoded = MissionPlan.tryDecode(
      await _tryLoad(LocalSavableKey.dailyMissionPlan),
    );
    if (decoded != null &&
        decoded.day == gaitDateKey(today) &&
        decoded.items.length >= missionsPerDay &&
        decoded.items.any((i) => i.id == MissionCatalog.checkup)) {
      return decoded;
    }

    final inputs = await loadPlanInputs(today: today, realGait: realGait);
    // Today's plan from an older build (three missions, or the foot check
    // where the health check now is): keep its games so nothing already
    // done drops off the list, and only add what is missing.
    final earlier = decoded != null && decoded.day == gaitDateKey(today)
        ? decoded.items
        : const <MissionPlanItem>[];
    final plan = _topUp(inputs.planFor(today), earlier);
    await _trySave(LocalSavableKey.dailyMissionPlan, plan.encode());
    // Count the days a game was put in for a weak spot — once a day: a
    // mission kept from today's earlier plan was counted when it was made.
    var effects = inputs.effects;
    for (final item in plan.items) {
      if (item.focus == null) continue;
      if (earlier.any((e) => e.id == item.id && e.focus == item.focus)) {
        continue;
      }
      effects = effects.withPick(item.focus!, item.id);
    }
    if (effects != inputs.effects) {
      await _trySave(LocalSavableKey.gameEffects, effects.encode());
    }
    return plan;
  }
}

/// [fresh] with today's [earlier] missions kept: the health check first, then
/// the earlier games, then [fresh]'s own until there are [missionsPerDay].
/// An earlier plan's foot check is dropped: it is no longer a mission.
MissionPlan _topUp(MissionPlan fresh, List<MissionPlanItem> earlier) {
  if (earlier.isEmpty) return fresh;
  final items = <MissionPlanItem>[];
  void add(MissionPlanItem item) {
    if (items.length < missionsPerDay && !items.any((i) => i.id == item.id)) {
      items.add(item);
    }
  }

  fresh.items.where((i) => i.id == MissionCatalog.checkup).forEach(add);
  earlier.where((i) => i.id != MissionCatalog.footCheck).forEach(add);
  fresh.items.forEach(add);
  return MissionPlan(
    day: fresh.day,
    source: fresh.source,
    greeting: fresh.greeting,
    items: items,
  );
}

/// Saves, ignoring a phone that cannot: the plan is still the one shown.
Future<void> _trySave(LocalSavableKey key, String value) async {
  try {
    await saveLocalValue(key, value);
  } catch (_) {
    // Not saved.
  }
}

final todayMissionPlanProvider =
    AsyncNotifierProvider.autoDispose<TodayMissionPlanNotifier, MissionPlan>(
      TodayMissionPlanNotifier.new,
    );
