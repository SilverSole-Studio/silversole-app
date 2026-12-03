import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/missions/game_activity_store.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/utils/foot_check_rating.dart';
import 'package:silversole/shared/providers/game_activity_provider.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';
import 'package:silversole/shared/providers/mission_plan_provider.dart';

void main() {
  final today = DateTime(2026, 11, 1, 10);

  group('MissionCatalog', () {
    test(
      'has the old foot check, the health check and ten games, never the hidden stages',
      () {
        expect(MissionCatalog.ids, hasLength(12));
        expect(MissionCatalog.ids.take(2), ['foot_check', 'park']);
        expect(MissionCatalog.ids, isNot(contains('racer')));
        expect(MissionCatalog.ids, isNot(contains('golf')));
        expect(MissionCatalog.isKnown('golf'), isFalse);
        expect(MissionCatalog.isGame('park'), isFalse, reason: 'not rotated');
        expect(MissionCatalog.isGame('foot_check'), isFalse);
      },
    );

    test('games open under game/<id>/, the foot check is not a web game', () {
      expect(MissionCatalog.gamePath('fish', today), 'game/fish/');
      expect(MissionCatalog.gamePath('park', today), 'game/park/');
      expect(MissionCatalog.gamePath('foot_check', today), isNull);
      expect(MissionCatalog.gamePath('racer', today), isNull);
    });

    test('laojie rotates through five stages by day of the year', () {
      expect(dayOfYear(DateTime(2026, 1, 1)), 1);
      expect(dayOfYear(DateTime(2026, 11, 1)), 305);
      expect(dayOfYear(DateTime(2028, 12, 31)), 366);
      // 305 % 5 == 0
      expect(
        MissionCatalog.gamePath('laojie', today),
        'game/laojie/lantern/?theme=xinbei&from=world',
      );
      expect(
        MissionCatalog.gamePath('laojie', DateTime(2026, 11, 2)),
        'game/laojie/goldfish/?theme=taipei&from=world',
      );
      final seen = {
        for (var d = 0; d < 5; d++)
          MissionCatalog.gamePath('laojie', DateTime(2026, 11, 1 + d)),
      };
      expect(seen, hasLength(5));
      expect(
        MissionCatalog.gamePath('laojie', DateTime(2026, 11, 6)),
        MissionCatalog.gamePath('laojie', today),
      );
    });

    test('a game is done only by a round of that game today', () {
      final log = const GameActivityLog().addAll([
        GameActivity(slug: 'fish', seconds: 5, at: today),
        GameActivity(
          slug: 'bike',
          seconds: 5,
          at: today.subtract(const Duration(days: 1)),
        ),
      ], today: today);
      bool done(String id) => MissionCatalog.isCompleted(
        id,
        today: today,
        activity: log,
        lastFootCheck: null,
      );
      expect(done('fish'), isTrue);
      expect(done('bike'), isFalse, reason: 'yesterday');
      expect(done('quiz'), isFalse);
      expect(done('park'), isFalse);
    });

    test('the health check is done only by a round of 公園晨操 today', () {
      bool played(DateTime at) => MissionCatalog.isCompleted(
        'park',
        today: today,
        activity: const GameActivityLog().add(
          GameActivity(slug: 'park', seconds: 180, at: at),
          today: today,
        ),
        lastFootCheck: null,
      );
      expect(played(DateTime(2026, 11, 1, 0, 1)), isTrue);
      expect(played(DateTime(2026, 10, 31, 23, 59)), isFalse);
    });

    test('the old foot check is done only by a check finished today', () {
      bool done(DateTime takenAt) => MissionCatalog.isCompleted(
        'foot_check',
        today: today,
        activity: const GameActivityLog(),
        lastFootCheck: FootCheckRecord(
          rating: FootCheckRating.good,
          takenAt: takenAt,
        ),
      );
      expect(done(DateTime(2026, 11, 1, 0, 1)), isTrue);
      expect(done(DateTime(2026, 10, 31, 23, 59)), isFalse);
    });
  });

  group('MissionPlan', () {
    test('survives a JSON round trip', () {
      const plan = MissionPlan(
        day: '2026-11-01',
        source: MissionPlanSource.rule,
        greeting: 'hi',
        items: [
          MissionPlanItem('fish', reason: 'because'),
          MissionPlanItem('quiz'),
          MissionPlanItem(
            'rhythm',
            focus: FocusArea.rhythm,
            proven: true,
            why: FindingExplanation(
              translationKey: 'explain_stride_cv_up',
              args: {'value': '5.1', 'baseline': '3.0', 'diff': '2.1'},
              weeksKey: 'explain_weeks',
            ),
          ),
        ],
      );
      expect(MissionPlan.tryDecode(plan.encode()), plan);
    });

    test('a plan an older build saved from the server is not read back', () {
      expect(
        MissionPlan.tryDecode(
          '{"day":"d","source":"ai","greeting":"hi","items":[{"id":"fish","reason":"x"}]}',
        ),
        isNull,
      );
    });

    test('unreadable or empty plans decode to null, unknown ids are dropped', () {
      expect(MissionPlan.tryDecode(null), isNull);
      expect(MissionPlan.tryDecode('nope'), isNull);
      expect(MissionPlan.tryDecode('{"day":"2026-11-01"}'), isNull);
      expect(
        MissionPlan.tryDecode(
          '{"day":"d","source":"rule","items":[{"id":"golf"}]}',
        ),
        isNull,
      );
      final kept = MissionPlan.tryDecode(
        '{"day":"d","source":"rule","items":[{"id":"golf"},{"id":"fish"},{"id":"fish"}]}',
      );
      expect([for (final i in kept!.items) i.id], ['fish']);
    });
  });

  group('todayMissionPlanProvider', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<MissionPlan> read() async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c.read(todayMissionPlanProvider.future);
    }

    test(
      'the first open of the day makes a plan from the stored record and saves it',
      () async {
        final plan = await withClock(Clock.fixed(today), read);
        expect(plan.items, hasLength(4));
        expect(plan.items.first.id, 'park');
        expect(plan.day, '2026-11-01');
        expect(
          MissionPlan.tryDecode(
            await loadLocalValue(LocalSavableKey.dailyMissionPlan),
          ),
          plan,
        );
      },
    );

    test(
      'playing a game later the same day does not change the list',
      () async {
        final first = await withClock(Clock.fixed(today), read);
        final c = ProviderContainer();
        addTearDown(c.dispose);
        for (final item in first.items) {
          if (MissionCatalog.isGame(item.id)) {
            await withClock(
              Clock.fixed(today),
              () => c
                  .read(gameActivityProvider.notifier)
                  .record(GameActivity(slug: item.id, seconds: 30, at: today)),
            );
          }
        }
        final again = await withClock(Clock.fixed(today), read);
        expect(again, first);
      },
    );

    test(
      'a stored plan with under four known missions is made again',
      () async {
        SharedPreferences.setMockInitialValues({
          LocalSavableKey.dailyMissionPlan.value:
              '{"day":"2026-11-01","source":"rule","items":'
              '[{"id":"fish"},{"id":"golf"},{"id":"racer"}]}',
        });
        final plan = await withClock(Clock.fixed(today), read);
        expect(plan.items, hasLength(4));
        expect(plan.items.every((i) => MissionCatalog.isKnown(i.id)), isTrue);
        expect(
          MissionPlan.tryDecode(
            await loadLocalValue(LocalSavableKey.dailyMissionPlan),
          ),
          plan,
        );
      },
    );

    test(
      "an older build's three-mission plan for today keeps its games, foot check first",
      () async {
        SharedPreferences.setMockInitialValues({
          LocalSavableKey.dailyMissionPlan.value:
              '{"day":"2026-11-01","source":"rule","items":'
              '[{"id":"fish"},{"id":"quiz"},{"id":"pool"}]}',
        });
        final plan = await withClock(Clock.fixed(today), read);
        expect(
          [for (final i in plan.items) i.id],
          ['park', 'fish', 'quiz', 'pool'],
        );
      },
    );

    test(
      "today's plan with the old foot check gets the health check in its place",
      () async {
        SharedPreferences.setMockInitialValues({
          LocalSavableKey.dailyMissionPlan.value:
              '{"day":"2026-11-01","source":"rule","items":'
              '[{"id":"foot_check"},{"id":"fish"},{"id":"quiz"},{"id":"pool"}]}',
        });
        final plan = await withClock(Clock.fixed(today), read);
        expect(
          [for (final i in plan.items) i.id],
          ['park', 'fish', 'quiz', 'pool'],
        );
      },
    );

    test('a stored plan of four known missions is kept as it is', () async {
      SharedPreferences.setMockInitialValues({
        LocalSavableKey.dailyMissionPlan.value:
            '{"day":"2026-11-01","source":"rule","greeting":"hi","items":'
            '[{"id":"park"},{"id":"fish"},{"id":"quiz"},{"id":"pool"}]}',
      });
      final plan = await withClock(Clock.fixed(today), read);
      expect(
        [for (final i in plan.items) i.id],
        ['park', 'fish', 'quiz', 'pool'],
      );
      expect(plan.greeting, 'hi');
    });

    test('storage that cannot be read still gives a plan', () async {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = _BrokenStore(
        failReads: true,
        failWrites: true,
      );
      final plan = await withClock(Clock.fixed(today), read);
      expect(plan.items, hasLength(4));
      expect(plan.items.first.id, MissionCatalog.checkup);
    });

    test('a plan that cannot be saved is still the one returned', () async {
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = _BrokenStore(
        failReads: false,
        failWrites: true,
      );
      final plan = await withClock(Clock.fixed(today), read);
      expect(plan.items, hasLength(4));
      expect(plan.day, '2026-11-01');
    });

    test('a new day plans again', () async {
      final first = await withClock(Clock.fixed(today), read);
      final next = await withClock(
        Clock.fixed(today.add(const Duration(days: 1))),
        read,
      );
      expect(next.day, '2026-11-02');
      expect(next, isNot(first));
    });

    test(
      'plans from what is stored, not from a half-loaded provider',
      () async {
        SharedPreferences.setMockInitialValues({
          LocalSavableKey.lastFootCheck.value: FootCheckRecord(
            rating: FootCheckRating.good,
            takenAt: DateTime(2026, 10, 31, 9),
          ).encode(),
          LocalSavableKey.gameActivity.value: const GameActivityLog()
              .add(
                GameActivity(
                  slug: 'hop',
                  seconds: 9,
                  at: DateTime(2026, 10, 31),
                ),
                today: today,
              )
              .encode(),
        });
        final plan = await withClock(Clock.fixed(today), read);
        // The foot check is on the list every day, even one done yesterday.
        expect(plan.items.first.id, 'park');
        expect(plan.items.map((i) => i.id), isNot(contains('hop')));
      },
    );
  });
}

/// A phone store that fails: for a broken or full disk.
class _BrokenStore extends SharedPreferencesStorePlatform {
  _BrokenStore({required this.failReads, required this.failWrites});

  final bool failReads;
  final bool failWrites;

  @override
  Future<bool> clear() async => false;

  @override
  Future<Map<String, Object>> getAll() async =>
      failReads ? throw Exception('unreadable') : {};

  @override
  Future<bool> remove(String key) async =>
      failWrites ? throw Exception('disk full') : true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      failWrites ? throw Exception('disk full') : true;
}
