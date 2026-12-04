import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/weekly_missions.dart';
import 'package:silversole/core/utils/foot_check_rating.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';

void main() {
  // Wednesday 3 December 2026; the week starts Monday 1 December.
  final today = DateTime(2026, 12, 3, 20);

  GameActivityLog log(List<(String, int, DateTime)> rounds) {
    var l = const GameActivityLog();
    for (final (slug, s, at) in rounds) {
      l = l.add(
        GameActivity(slug: slug, seconds: s, at: at),
        today: today,
      );
    }
    return l;
  }

  test('the week runs Monday to Sunday', () {
    expect(weekKey(today), '2026-11-30');
    expect(weekKey(DateTime(2026, 11, 30)), '2026-11-30');
    expect(weekKey(DateTime(2026, 12, 6, 23)), '2026-11-30');
    expect(weekKey(DateTime(2026, 12, 7)), '2026-12-07');
  });

  test('counts only this week, from what the app recorded', () {
    final p = weeklyProgress(
      today: today,
      activity: log([
        ('park', 180, DateTime(2026, 11, 29, 9)), // last Sunday: not counted
        ('park', 180, DateTime(2026, 11, 30, 9)),
        ('park', 180, DateTime(2026, 11, 30, 18)), // same day: one check-up
        ('park', 180, DateTime(2026, 12, 2, 9)),
        ('fish', 600, DateTime(2026, 12, 1, 9)),
        ('quiz', 300, DateTime(2026, 12, 3, 9)),
      ]),
      missionsDone: {'2026-11-29': 4, '2026-11-30': 4, '2026-12-01': 2},
      lastFootCheck: FootCheckRecord(
        rating: FootCheckRating.good,
        takenAt: DateTime(2026, 12, 1, 8),
      ),
    );
    expect(p.week, '2026-11-30');
    expect(p.have[WeeklyGoal.minutes], (180 * 3 + 600 + 300) ~/ 60);
    expect(p.have[WeeklyGoal.checkups], 2);
    expect(p.have[WeeklyGoal.missions], 6);
    expect(p.have[WeeklyGoal.variety], 2, reason: '晨操 is not a game here');
    expect(p.have[WeeklyGoal.footCheck], 1);
    expect(p.doneGoals, 1);
    expect(p.openable, isEmpty);
  });

  test('chests open at two, four and five goals; counts are capped', () {
    final p = WeeklyProgress(
      week: '2026-11-30',
      have: {
        WeeklyGoal.minutes: 60,
        WeeklyGoal.checkups: 3,
        WeeklyGoal.missions: 10,
        WeeklyGoal.variety: 4,
      },
    );
    expect(p.doneGoals, 3);
    expect(p.openable.toList(), [0]);
    expect(weeklyChests.map((c) => c.goals), [2, 4, 5]);
  });

  test('the daily tally only goes up and keeps eight days', () {
    var t = const MissionDoneTally();
    t = t.seen(DateTime(2026, 12, 3), 2);
    t = t.seen(DateTime(2026, 12, 3), 1);
    expect(t.byDay['2026-12-03'], 2);
    t = t.seen(DateTime(2026, 12, 11), 1);
    expect(t.byDay.keys, ['2026-12-11']);
    expect(MissionDoneTally.decode(t.encode()).byDay, t.byDay);
    expect(MissionDoneTally.decode('{bad').byDay, isEmpty);
  });

  test('a chest is granted once and survives a round trip', () {
    var g = const WalletGrants();
    final one = WalletGrant(
      id: WalletGrant.chestId('2026-11-30', 0),
      gold: 80,
      at: 1,
    );
    g = g.add(one).add(one);
    expect(g.list, hasLength(1));
    expect(g.has('weekly:2026-11-30:0'), isTrue);
    final back = WalletGrants.decode(g.encode());
    expect(back.list.single.gold, 80);
    expect(WalletGrants.decode('[{"id":"x","gold":-1,"at":1}]').list, isEmpty);
  });
}
