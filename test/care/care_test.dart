import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/care/care_repository.dart';
import 'package:silversole/core/care/care_uploader.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/care/care_routes.dart';
import 'package:silversole/shared/providers/care_providers.dart';

import '../helpers/gait_weeks.dart';
import '../helpers/translations.dart';

CareMemberRow row(
  String name, {
  double? thisMin,
  double? lastMin,
  double? thisSteps,
  double? lastSteps,
  SummaryState rhythm = SummaryState.same,
  SummaryState balance = SummaryState.same,
  int worseWeeks = 0,
  bool fall = false,
  DateTime? activeAt,
  DateTime? syncAt,
}) => CareMemberRow(
  userId: 'u-$name',
  nickname: name,
  todayActiveMinutes: 10,
  todaySteps: 800,
  thisDays: thisMin == null ? 0 : 3,
  lastDays: lastMin == null ? 0 : 5,
  thisAvgMinutes: thisMin,
  lastAvgMinutes: lastMin,
  thisAvgSteps: thisSteps,
  lastAvgSteps: lastSteps,
  rhythm: rhythm,
  balance: balance,
  worseWeeks: worseWeeks,
  fallPending: fall,
  lastFallAt: fall ? DateTime(2026, 12, 2, 9) : null,
  activeIncreasedAt: activeAt,
  lastSyncAt: syncAt,
);

CareDailyUpload upload([int steps = 100]) => CareDailyUpload(
  day: '2026-12-02',
  steps: steps,
  activeMinutes: 3,
  rhythm: SummaryState.same,
  balance: SummaryState.same,
  stepsState: SummaryState.same,
);

void main() {
  group('sorting and tags', () {
    test('biggest change first: more worse items, then more weeks', () {
      final steady = row('穩', thisMin: 20, lastMin: 20, thisSteps: 2000, lastSteps: 2000);
      final one = row('一項', thisMin: 10, lastMin: 20, thisSteps: 2000, lastSteps: 2000);
      final many = row(
        '多項',
        thisMin: 10,
        lastMin: 20,
        thisSteps: 1000,
        lastSteps: 2000,
        rhythm: SummaryState.worse,
        worseWeeks: 3,
      );
      final manyLonger = row(
        '更久',
        thisMin: 10,
        lastMin: 20,
        thisSteps: 1000,
        lastSteps: 2000,
        worseWeeks: 5,
      );
      final sorted = sortByChange([steady, one, manyLonger, many]);
      expect(sorted.map((m) => m.nickname), ['多項', '更久', '一項', '穩']);
      expect(many.tag, CareTag.manyWorse);
      expect(one.tag, CareTag.someChange);
      expect(steady.tag, CareTag.steady);
    });

    test('percent drop only for steps and minutes; a rise is not a worse item', () {
      final m = row('甲', thisMin: 14, lastMin: 20, thisSteps: 2400, lastSteps: 2000);
      expect(m.percentOf(CareItem.minutes), 30);
      expect(m.percentOf(CareItem.steps), isNull);
      expect(m.worseItems, [CareItem.minutes]);
      expect(m.percentOf(CareItem.rhythm), isNull);
    });

    test('nothing to compare is steady, never worse', () {
      final m = row('新', thisMin: null, lastMin: null);
      expect(m.tag, CareTag.steady);
      expect(m.worseItems, isEmpty);
    });

    test('walking now: minutes grew and synced in the last 20 minutes', () {
      final now = DateTime(2026, 12, 2, 10);
      expect(
        row('a', activeAt: now.subtract(const Duration(minutes: 10)), syncAt: now.subtract(const Duration(minutes: 5))).walkingNow(now),
        isTrue,
      );
      expect(
        row('b', activeAt: now.subtract(const Duration(hours: 2)), syncAt: now).walkingNow(now),
        isFalse,
      );
      expect(row('c').walkingNow(now), isFalse);
    });

    test('falls: pending ones, newest first', () {
      final o = CareOverview(orgName: 'x', members: [row('a'), row('b', fall: true)]);
      expect(o.fallen.map((m) => m.nickname), ['b']);
    });
  });

  group('daily upload from the stored history', () {
    test('sends totals and the three words, nothing raw', () {
      final now = DateTime(2026, 11, 9, 15);
      final history = {
        ...gaitWeek(0),
        ...gaitWeek(1),
        gaitDateKey(now): gaitDay(now, steps: 1800, cadence: 90),
      };
      final u = buildCareDailyUpload(history, now: now);
      expect(u.day, '2026-11-09');
      expect(u.steps, 1800);
      expect(u.activeMinutes, 20);
      final p = u.toParams();
      expect(p.keys.toSet(), {
        'p_day', 'p_steps', 'p_active_minutes', 'p_rhythm', 'p_balance',
        'p_steps_state', 'p_fall_times',
      });
      expect(p['p_fall_times'], isEmpty);
    });

    test('only today\'s falls go along', () {
      final now = DateTime(2026, 11, 9, 15);
      final u = buildCareDailyUpload(
        const {},
        now: now,
        falls: [DateTime(2026, 11, 8, 23), DateTime(2026, 11, 9, 8)],
      );
      expect(u.falls, [DateTime(2026, 11, 9, 8)]);
      expect(u.steps, 0);
      expect(u.rhythm, SummaryState.pending);
    });
  });

  group('uploader', () {
    late DateTime clockNow;
    late FakeCareRepository repo;
    var consent = true;
    var refreshed = 0;

    CareUploader make() => CareUploader(
      repo: repo,
      now: () => clockNow,
      hasConsent: () async => consent,
      build: (_) => upload(),
      onNoConsent: () => refreshed++,
    );

    setUp(() {
      clockNow = DateTime(2026, 12, 2, 9);
      repo = FakeCareRepository(shares: {'org': true});
      consent = true;
      refreshed = 0;
    });

    test('at most once every 15 minutes', () async {
      final u = make();
      expect(await u.tick(), CareUploadResult.uploaded);
      clockNow = clockNow.add(const Duration(minutes: 5));
      expect(await u.tick(), CareUploadResult.throttled);
      clockNow = clockNow.add(const Duration(minutes: 11));
      expect(await u.tick(), CareUploadResult.uploaded);
      expect(repo.uploadCalls, 2);
    });

    test('without consent nothing is sent and the server is not called', () async {
      consent = false;
      final u = make();
      expect(await u.tick(), CareUploadResult.noConsent);
      expect(await u.tick(force: true), CareUploadResult.noConsent);
      expect(repo.uploadCalls, 0);
    });

    test('the server says no consent: the cache is refreshed, not retried at once', () async {
      repo.shares['org'] = false; // switched off elsewhere; the phone still thinks yes
      final u = make();
      expect(await u.tick(), CareUploadResult.noConsent);
      expect(refreshed, 1);
      expect(repo.uploads, isEmpty);
    });

    test('offline: retried after 2 minutes, not every tick', () async {
      repo.offline = true;
      final u = make();
      expect(await u.tick(), CareUploadResult.failed);
      clockNow = clockNow.add(const Duration(seconds: 30));
      expect(await u.tick(), CareUploadResult.throttled);
      repo.offline = false;
      clockNow = clockNow.add(const Duration(minutes: 2));
      expect(await u.tick(), CareUploadResult.uploaded);
      expect(repo.uploads, hasLength(1));
    });

    test('a possible fall goes out at once, but not in a loop', () async {
      final u = make();
      await u.tick();
      clockNow = clockNow.add(const Duration(minutes: 1));
      expect(await u.tick(force: true), CareUploadResult.uploaded);
      clockNow = clockNow.add(const Duration(seconds: 3));
      expect(await u.tick(force: true), CareUploadResult.throttled);
    });

    test('no data source: nothing', () async {
      final u = CareUploader(
        repo: repo,
        now: () => clockNow,
        hasConsent: () async => true,
        build: (_) => null,
      );
      expect(await u.tick(), CareUploadResult.nothing);
    });
  });

  group('who sees the entry', () {
    ProviderContainer container(CareRepository repo) {
      final c = ProviderContainer(
        overrides: [
          careEnabledProvider.overrideWithValue(true),
          careRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a caregiver account sees it', () async {
      final c = container(
        FakeCareRepository(staff: const CareStaffInfo(orgs: [(id: 'o', name: '三峽日照')])),
      );
      await c.read(careStaffProvider.future);
      expect(c.read(careEntryVisibleProvider), isTrue);
    });

    test('anyone else does not, and neither does an offline one', () async {
      final plain = container(FakeCareRepository());
      await plain.read(careStaffProvider.future);
      expect(plain.read(careEntryVisibleProvider), isFalse);

      final offline = container(
        FakeCareRepository(staff: const CareStaffInfo(orgs: [(id: 'o', name: 'x')]))..offline = true,
      );
      await offline.read(careStaffProvider.future);
      expect(offline.read(careEntryVisibleProvider), isFalse);
    });

    test('the feature switched off hides it for everyone', () async {
      final c = ProviderContainer(
        overrides: [
          careEnabledProvider.overrideWithValue(false),
          careRepositoryProvider.overrideWithValue(
            FakeCareRepository(staff: const CareStaffInfo(orgs: [(id: 'o', name: 'x')])),
          ),
        ],
      );
      addTearDown(c.dispose);
      await c.read(careStaffProvider.future);
      expect(c.read(careEntryVisibleProvider), isFalse);
    });
  });

  group('sharing choice', () {
    test('default is off; switching it re-reads the shares', () async {
      final repo = FakeCareRepository(shares: {'org': false});
      final c = ProviderContainer(
        overrides: [
          careEnabledProvider.overrideWithValue(true),
          careRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      expect((await c.read(myCareSharesProvider.future))['org'], isFalse);
      expect(await setCareShareIn(c, 'org', true), isTrue);
      expect((await c.read(myCareSharesProvider.future))['org'], isTrue);
      expect(await setCareShareIn(c, 'org', false), isTrue);
      expect((await c.read(myCareSharesProvider.future))['org'], isFalse);
    });
  });

  testWidgets('station page: fall card first, handled collapses it, tabs switch', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final now = DateTime.now();
    final repo = FakeCareRepository(
      staff: const CareStaffInfo(orgs: [(id: 'o', name: '三峽日照')]),
      overviews: {
        'o': CareOverview(
          orgName: '三峽日照',
          members: [
            row('王阿姨', fall: true, syncAt: now),
            row('陳伯伯', thisMin: 10, lastMin: 20, thisSteps: 1000, lastSteps: 2000, worseWeeks: 3, syncAt: now),
            row('林奶奶', thisMin: 20, lastMin: 20, syncAt: now),
          ],
        ),
      },
    );
    tester.view
      ..physicalSize = const Size(900, 2200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(initialLocation: '/care', routes: [careRoute()]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          careEnabledProvider.overrideWithValue(true),
          careRepositoryProvider.overrideWithValue(repo),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
          path: 'assets/translations/strings.csv',
          assetLoader: CsvAssetLoader(),
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('zh', 'TW'),
          child: Builder(
            builder: (context) => MaterialApp.router(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: appThemeT2(),
              routerConfig: router,
            ),
          ),
        ),
      ),
    );
    await settleTranslations(tester);

    expect(find.text('銀足照護站'), findsOneWidget);
    expect(find.text('三峽日照・3 位長輩'), findsOneWidget);
    expect(find.text('王阿姨偵測到可能跌倒，請前往確認。'), findsOneWidget);
    expect(find.text('已前往處理'), findsOneWidget);

    await tester.tap(find.text('已前往處理'));
    await tester.pumpAndSettle();
    expect(repo.handled, ['o/u-王阿姨']);
    expect(find.text('已前往處理'), findsNothing);

    await tester.tap(find.text('本週交班'));
    await tester.pumpAndSettle();
    // The one with the change comes first; the steady one last.
    final first = tester.getTopLeft(find.text('陳伯伯')).dy;
    final last = tester.getTopLeft(find.text('林奶奶')).dy;
    expect(first, lessThan(last));
    expect(find.text('多項變差'), findsOneWidget);
    expect(find.text('已 3 週'), findsOneWidget);
    expect(find.text('走動時間 ↓50%'), findsOneWidget);
    // No medical words anywhere on the page.
    for (final bad in ['治療', '診斷', '處方']) {
      expect(find.textContaining(bad), findsNothing);
    }
  });
}
