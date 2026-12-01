import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/coach/coach_card.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/analytics_page.dart';
import 'package:silversole/shared/pages/theme_two/analytics_page_t2.dart';
import 'package:silversole/shared/providers/coach_providers.dart';
import 'package:silversole/shared/widgets/section_card.dart';
import 'package:silversole/shared/widgets/theme_two/mascot_card.dart';

import '../helpers/translations.dart';
import 'coach_test_support.dart';

final explainStride = explainFinding(
  const FocusFinding(
    area: FocusArea.rhythm,
    metric: MobilityMetric.strideVariation,
    score: -1.3,
    grade: MobilityGrade.d,
    value: 0.031,
    baseline: 0.024,
    weeksLow: 2,
  ),
);

/// 2026-11-29, a Sunday in the week of [monday](11).
final today = DateTime(2026, 11, 29);

WeekMobility lowWeek(int n, MobilityMetric m, double value, double baseline) =>
    WeekMobility(
      weekStart: monday(n),
      wornDays: 5,
      values: const {},
      metrics: {
        m: MetricScore(
          metric: m,
          value: value,
          baseline: baseline,
          score: -1.2,
          grade: MobilityGrade.d,
        ),
      },
      score: -1.2,
      grade: MobilityGrade.d,
    );

FocusPractice improvedPractice(
  FocusArea area, {
  required int startedWeek,
  required int improvedWeek,
}) => FocusPractice(
  area: area,
  startedOn: monday(startedWeek),
  startedWeek: monday(startedWeek),
  status: FocusStatus.improved,
  improvedWeek: monday(improvedWeek),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('buildCoachCard', () {
    test('no graded week and no foot check finding is too little data', () {
      expect(
        buildCoachCard(
          weeks: [week(0, grade: null), week(1, grade: null)],
          footCheck: null,
          progress: FocusProgress.empty,
          today: today,
        ),
        isNull,
      );
      expect(
        buildCoachCard(
          weeks: const [],
          footCheck: footCheck(0.5, today),
          progress: FocusProgress.empty,
          today: today,
        ),
        isNull,
      );
    });

    test('graded weeks with nothing low give a card with no picks', () {
      final card = buildCoachCard(
        weeks: [week(0), week(1)],
        footCheck: null,
        progress: FocusProgress.empty,
        today: today,
      )!;
      expect(card.picks, isEmpty);
      expect(card.improved, isEmpty);
    });

    test('at most two picks, each with the first game and its basis', () {
      final w = WeekMobility(
        weekStart: monday(1),
        wornDays: 5,
        values: const {},
        metrics: {
          MobilityMetric.dailySteps: const MetricScore(
            metric: MobilityMetric.dailySteps,
            value: 2850,
            baseline: 3600,
            score: -1.5,
            grade: MobilityGrade.d,
          ),
          MobilityMetric.symmetry: const MetricScore(
            metric: MobilityMetric.symmetry,
            value: 0.9,
            baseline: 0.95,
            score: -1.2,
            grade: MobilityGrade.d,
          ),
          MobilityMetric.doubleSupport: const MetricScore(
            metric: MobilityMetric.doubleSupport,
            value: 0.3,
            baseline: 0.25,
            score: -1.1,
            grade: MobilityGrade.d,
          ),
        },
        score: -1.3,
        grade: MobilityGrade.d,
      );
      final card = buildCoachCard(
        weeks: [week(0), w],
        footCheck: footCheck(0.2, today),
        progress: FocusProgress.empty,
        today: today,
      )!;
      expect(card.picks, hasLength(2));
      expect(card.picks[0].area, FocusArea.walkMore);
      expect(card.picks[0].gameId, 'walkgroup');
      expect(card.picks[0].why!.translationKey, 'explain_steps_down');
      expect(card.picks[1].area, FocusArea.leftRight);
      expect(card.picks[1].gameId, 'canoe');
    });

    test('the foot check pick has a basis from that check', () {
      final card = buildCoachCard(
        weeks: [week(0), week(1)],
        footCheck: footCheck(0.28, today, daysAgo: 2),
        progress: FocusProgress.empty,
        today: today,
      )!;
      expect(card.picks.single.area, FocusArea.rearfootHeavy);
      expect(card.picks.single.gameId, 'hop');
      expect(card.picks.single.why!.args['rear'], '72');
    });

    test('improved shows for 8 weeks, with the weeks it took', () {
      // 2026-11-29 is in the week of monday(11) (2026-11-23).
      final progress = FocusProgress({
        FocusArea.leftRight: improvedPractice(
          FocusArea.leftRight,
          startedWeek: 5,
          improvedWeek: 8,
        ),
        FocusArea.rhythm: improvedPractice(
          FocusArea.rhythm,
          startedWeek: 0,
          improvedWeek: 2,
        ),
      });
      final card = buildCoachCard(
        weeks: [week(10), week(11)],
        footCheck: null,
        progress: progress,
        today: today,
      )!;
      // rhythm was 9 weeks ago: dropped. leftRight was 3 weeks ago: kept.
      expect(card.improved, hasLength(1));
      expect(card.improved.single.area, FocusArea.leftRight);
      expect(card.improved.single.weeks, 3);
    });

    test('improved lasts exactly 8 weeks, and a same-week one counts as 1', () {
      FocusProgress one(int improved, {int started = 0}) => FocusProgress({
        FocusArea.steadiness: improvedPractice(
          FocusArea.steadiness,
          startedWeek: started,
          improvedWeek: improved,
        ),
      });
      CoachCardData? card(FocusProgress p) => buildCoachCard(
        weeks: [week(10), week(11)],
        footCheck: null,
        progress: p,
        today: today,
      );
      expect(card(one(3, started: 2))!.improved, hasLength(1));
      expect(card(one(2, started: 1))!.improved, isEmpty);
      expect(card(one(9, started: 9))!.improved.single.weeks, 1);
    });

    test('an area that is a pick again is not also listed as improved', () {
      final card = buildCoachCard(
        weeks: [week(0), lowWeek(11, MobilityMetric.symmetry, 0.9, 0.95)],
        footCheck: null,
        progress: FocusProgress({
          FocusArea.leftRight: improvedPractice(
            FocusArea.leftRight,
            startedWeek: 5,
            improvedWeek: 8,
          ),
        }),
        today: today,
      )!;
      expect(card.picks.single.area, FocusArea.leftRight);
      expect(card.improved, isEmpty);
    });
  });

  group('the card on the two analytics pages', () {
    final withWeak = CoachCardData(
      picks: [
        CoachPick(area: FocusArea.rhythm, gameId: 'rhythm', why: explainStride),
        const CoachPick(area: FocusArea.rearfootHeavy, gameId: 'hop'),
      ],
    );
    const noneWeak = CoachCardData();
    const improved = CoachCardData(
      improved: [CoachImproved(area: FocusArea.leftRight, weeks: 3)],
    );

    Future<GoRouter> pump(
      WidgetTester tester, {
      required bool mascot,
      required CoachCardData? data,
      Locale locale = const Locale('zh', 'TW'),
    }) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                mascot ? const AnalyticsPageT2() : const AnalyticsPage(),
          ),
          GoRoute(
            path: '/game-webview',
            builder: (_, state) {
              final extra = state.extra! as Map;
              return Scaffold(body: Text('GAME ${extra['url']}'));
            },
          ),
          GoRoute(
            path: '/fitness',
            builder: (_, _) => const Scaffold(body: Text('FITNESS')),
          ),
        ],
      );
      await EasyLocalization.ensureInitialized();
      await tester.runAsync(
        () => tester.pumpWidget(
          ProviderScope(
            overrides: [coachCardProvider.overrideWith((ref) async => data)],
            child: EasyLocalization(
              supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
              startLocale: locale,
              path: 'assets/translations/strings.csv',
              assetLoader: CsvAssetLoader(),
              fallbackLocale: const Locale('en'),
              child: Builder(
                builder: (context) => MaterialApp.router(
                  locale: context.locale,
                  supportedLocales: context.supportedLocales,
                  localizationsDelegates: context.localizationDelegates,
                  theme: mascot ? appThemeT2() : appTheme(Brightness.light),
                  routerConfig: router,
                ),
              ),
            ),
          ),
        ),
      );
      await settleTranslations(tester);
      return router;
    }

    for (final mascot in [false, true]) {
      final theme = mascot ? 'mascot' : 'classic';
      final cardType = mascot ? MascotCard : SectionCard;

      testWidgets('$theme: weak areas show name, basis and a game button', (
        tester,
      ) async {
        await pump(tester, mascot: mascot, data: withWeak);
        expect(find.text('這週建議練'), findsOneWidget);
        expect(find.text('練穩定的節奏'), findsOneWidget);
        expect(
          find.text('主要依據：每步時間差異 3.1%，平常 2.4%，多了 0.7 個百分點，已經 2 週'),
          findsOneWidget,
        );
        expect(find.text('去玩 節奏踩踩'), findsOneWidget);
        // The foot check one has no numbers: no basis line, button remains.
        expect(find.text('練前腳掌出力'), findsOneWidget);
        expect(find.text('去玩 粗哥跑跑'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('coach_why_rearfootHeavy')),
          findsNothing,
        );
        expect(find.textContaining('已改善'), findsNothing);

        // It sits in this theme's card, below the fitness entry card.
        final title = find.text('這週建議練');
        expect(
          find.ancestor(of: title, matching: find.byType(cardType)),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(title).dy,
          greaterThan(tester.getTopLeft(find.text('體適能小測驗')).dy),
        );
      });

      testWidgets('$theme: the button opens the first game', (tester) async {
        await pump(tester, mascot: mascot, data: withWeak);
        await tester.tap(find.byKey(const ValueKey('coach_go_rhythm')));
        await tester.pumpAndSettle();
        expect(find.textContaining('GAME '), findsOneWidget);
        expect(find.textContaining('game/rhythm/'), findsOneWidget);
      });

      testWidgets('$theme: nothing low says so, with no button', (
        tester,
      ) async {
        await pump(tester, mascot: mascot, data: noneWeak);
        expect(find.text('這週建議練'), findsOneWidget);
        expect(find.text('這週各項都在平常範圍，照平常的節奏動就好'), findsOneWidget);
        expect(find.textContaining('去玩'), findsNothing);
      });

      testWidgets('$theme: too little data hides the card', (tester) async {
        await pump(tester, mascot: mascot, data: null);
        expect(find.text('這週建議練'), findsNothing);
        expect(find.text('體適能小測驗'), findsOneWidget);
      });

      testWidgets('$theme: an improvement adds a green line', (tester) async {
        await pump(tester, mascot: mascot, data: improved);
        final line = find.text('練左右平均 已改善：練了 3 週，回到平常範圍');
        expect(line, findsOneWidget);
        final style = tester.widget<Text>(line).style;
        expect(style?.color, isNotNull);
        expect(
          style!.color,
          Theme.of(tester.element(line)).extension<AppTokens>()!.success,
        );
        expect(find.text('這週各項都在平常範圍，照平常的節奏動就好'), findsOneWidget);
      });
    }

    testWidgets('the English card reads well too', (tester) async {
      await pump(
        tester,
        mascot: false,
        data: withWeak,
        locale: const Locale('en'),
      );
      expect(find.text("This week's practice"), findsOneWidget);
      expect(find.text('Play Rhythm Steps'), findsOneWidget);
      expect(
        find.text(
          'Main basis: step timing variation 3.1% (usually 2.4%); '
          '0.7 points higher for 2 weeks in a row now',
        ),
        findsOneWidget,
      );
    });
  });
}
