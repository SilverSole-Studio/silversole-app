import 'dart:convert';

import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

/// 週任務 (user 2026-12-03：記單日太壓迫、週任務然後給獎勵也不錯、要有業界
/// 遊戲感覺): five goals for the week, Monday to Sunday, and three chests of
/// gold opened by how many are done — the daily-plus-weekly quests of mobile
/// games. Nothing is lost for a missed day: the week can still be caught up.
///
/// Everything is counted from what the app itself recorded; pure functions,
/// the caller passes the records and the clock.

/// The goals, in the order they are listed.
enum WeeklyGoal {
  /// Minutes of games played this week.
  minutes(60, 'weekly_goal_minutes'),

  /// Days with a round of 公園晨操 (the health check).
  checkups(3, 'weekly_goal_checkups'),

  /// Daily missions done, all days of the week together.
  missions(10, 'weekly_goal_missions'),

  /// Different games played.
  variety(5, 'weekly_goal_variety'),

  /// A one-minute foot pressure check (and calibration).
  footCheck(1, 'weekly_goal_foot_check');

  const WeeklyGoal(this.need, this.labelKey);

  final int need;

  /// Key in `strings.csv`; takes the target as its one argument.
  final String labelKey;
}

/// A chest: opened once [goals] goals are done, holding [gold] 金幣.
class WeeklyChest {
  const WeeklyChest(this.goals, this.gold);

  final int goals;
  final int gold;
}

/// The three chests. The town's daily-mission rewards give up to 110 a day
/// (20 each + 30 for all, `games/world/training.js`); a full week of chests
/// is 400, about three and a half days of those: worth having, not more than
/// the days themselves (金幣經濟：認真玩一天約 190).
const weeklyChests = [
  WeeklyChest(2, 80),
  WeeklyChest(4, 120),
  WeeklyChest(5, 200),
];

/// The Monday the week of [day] starts on, at midnight.
DateTime weekStart(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - DateTime.monday));

/// The week's key, its Monday as a [gaitDateKey].
String weekKey(DateTime day) => gaitDateKey(weekStart(day));

class WeeklyProgress {
  const WeeklyProgress({required this.week, required this.have});

  /// [weekKey] of the week this is for.
  final String week;

  /// How far each goal is, capped at its [WeeklyGoal.need].
  final Map<WeeklyGoal, int> have;

  bool isDone(WeeklyGoal g) => (have[g] ?? 0) >= g.need;

  int get doneGoals => WeeklyGoal.values.where(isDone).length;

  /// The chests whose goal count is reached, by index into [weeklyChests].
  Iterable<int> get openable sync* {
    for (var i = 0; i < weeklyChests.length; i++) {
      if (doneGoals >= weeklyChests[i].goals) yield i;
    }
  }
}

/// This week's progress at [today].
///
/// [activity] holds the last eight days, enough for any week. [missionsDone]
/// is the most daily missions seen done on each day ([MissionDoneTally]).
WeeklyProgress weeklyProgress({
  required DateTime today,
  required GameActivityLog activity,
  required Map<String, int> missionsDone,
  required FootCheckRecord? lastFootCheck,
}) {
  final start = weekStart(today);
  final days = {
    for (var i = 0; i < 7; i++)
      gaitDateKey(DateTime(start.year, start.month, start.day + i)),
  };
  final rounds = [
    for (final e in activity.byDay.entries)
      if (days.contains(e.key)) ...e.value,
  ];
  final seconds = rounds.fold(0, (n, r) => n + r.seconds);
  final checkupDays = {
    for (final r in rounds)
      if (r.slug == MissionCatalog.checkup) r.day,
  };
  final games = {
    for (final r in rounds)
      if (r.slug != MissionCatalog.checkup) r.slug,
  };
  final missions = missionsDone.entries
      .where((e) => days.contains(e.key))
      .fold(0, (n, e) => n + e.value);
  final checked =
      lastFootCheck != null &&
      days.contains(gaitDateKey(lastFootCheck.takenAt));
  int cap(WeeklyGoal g, int v) => v > g.need ? g.need : v;
  return WeeklyProgress(
    week: gaitDateKey(start),
    have: {
      WeeklyGoal.minutes: cap(WeeklyGoal.minutes, seconds ~/ 60),
      WeeklyGoal.checkups: cap(WeeklyGoal.checkups, checkupDays.length),
      WeeklyGoal.missions: cap(WeeklyGoal.missions, missions),
      WeeklyGoal.variety: cap(WeeklyGoal.variety, games.length),
      WeeklyGoal.footCheck: checked ? 1 : 0,
    },
  );
}

/// The most daily missions seen done each day, by [gaitDateKey]; only the
/// last [_tallyDays] days are kept. Daily plans are not kept past their day,
/// so this is how the week knows how many were done.
class MissionDoneTally {
  const MissionDoneTally([this.byDay = const {}]);

  final Map<String, int> byDay;

  static const _tallyDays = 8;

  /// [done] missions seen on [today]; a lower count never lowers it.
  MissionDoneTally seen(DateTime today, int done) {
    final key = gaitDateKey(today);
    if ((byDay[key] ?? 0) >= done) return this;
    final keep = gaitDateKey(
      DateTime(today.year, today.month, today.day - (_tallyDays - 1)),
    );
    return MissionDoneTally({
      for (final e in byDay.entries)
        if (e.key.compareTo(keep) >= 0) e.key: e.value,
      key: done,
    });
  }

  String encode() => jsonEncode(byDay);

  static MissionDoneTally decode(String? raw) {
    if (raw == null || raw.isEmpty) return const MissionDoneTally();
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const MissionDoneTally();
      return MissionDoneTally({
        for (final e in m.entries)
          if (e.key is String && e.value is int && (e.value as int) >= 0)
            e.key as String: e.value as int,
      });
    } catch (_) {
      return const MissionDoneTally();
    }
  }
}

/// Gold the app owes the games' wallet: chests opened in the app, picked up
/// by the next game page through `walletGrants` (the wallet lives in the web
/// page, `engine/wallet.js`, which skips an [id] it already paid).
class WalletGrant {
  const WalletGrant({required this.id, required this.gold, required this.at});

  /// `weekly:<weekKey>:<chest index>`: one per chest per week.
  final String id;
  final int gold;

  /// Epoch ms it was opened.
  final int at;

  Map<String, Object> toJson() => {'id': id, 'gold': gold, 'at': at};

  static WalletGrant? tryParse(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], gold = j['gold'], at = j['at'];
    if (id is! String || gold is! int || gold <= 0 || at is! int) return null;
    return WalletGrant(id: id, gold: gold, at: at);
  }

  static String chestId(String week, int chest) => 'weekly:$week:$chest';
}

/// The chests opened lately, kept so the wallet can be paid and the app
/// knows which are open. Only the newest [_keep] are kept: the wallet
/// remembers what it paid on its own side.
class WalletGrants {
  const WalletGrants([this.list = const []]);

  final List<WalletGrant> list;

  static const _keep = 30;

  bool has(String id) => list.any((g) => g.id == id);

  WalletGrants add(WalletGrant g) {
    if (has(g.id)) return this;
    final all = [...list, g];
    return WalletGrants(
      all.length > _keep ? all.sublist(all.length - _keep) : all,
    );
  }

  String encode() => jsonEncode([for (final g in list) g.toJson()]);

  static WalletGrants decode(String? raw) {
    if (raw == null || raw.isEmpty) return const WalletGrants();
    try {
      final l = jsonDecode(raw);
      if (l is! List) return const WalletGrants();
      return WalletGrants([for (final j in l) ?WalletGrant.tryParse(j)]);
    } catch (_) {
      return const WalletGrants();
    }
  }
}
