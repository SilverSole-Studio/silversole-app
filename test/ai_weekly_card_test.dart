import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/models/gait_analysis_data.dart';
import 'package:silversole/shared/pages/ai_consent_page.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/weekly_summary_provider.dart';
import 'package:silversole/shared/widgets/gait/ai_weekly_card.dart';
import 'package:silversole/shared/widgets/gait/gait_charts.dart';
import 'package:silversole/shared/widgets/gait/gait_panel.dart';
import 'package:silversole/shared/widgets/gait/gait_panel_t2.dart';
import 'package:silversole/shared/widgets/gait/gait_trend_cards.dart';
import 'package:silversole/shared/widgets/gait/mobility_card_view.dart';

import 'helpers/fake_weekly_summary_client.dart';
import 'helpers/gait_weeks.dart';
import 'helpers/translations.dart';

/// Monday morning: week 11/23 is over and its steps were better than usual.
final _monday = DateTime(2026, 11, 30, 9);
final _history = {...gaitUsual(3), ...gaitWeek(3, steps: 3900)};

const _fallbackSentence = 'That week mainly: more steps each day';
const _aiSentence = '這週走得比平常多。';

class _History extends GaitHistoryNotifier {
  _History(this._history);
  final Map<String, DailyGait> _history;

  @override
  Map<String, DailyGait> build() => _history;
}

final _mascotHead = find.byWidgetPredicate(
  (w) =>
      w is Image &&
      w.image is AssetImage &&
      (w.image as AssetImage).assetName == 'assets/mascot-assets/happy.webp',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // One mount of EasyLocalization for the whole file; every case swaps its own
  // provider scope in beneath it.
  testWidgets('the AI card: three states, both panels, the consent page', (
    tester,
  ) async {
    await EasyLocalization.ensureInitialized();
    final content = ValueNotifier<Widget>(const SizedBox());
    addTearDown(content.dispose);

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
        path: 'assets/translations/strings.csv',
        assetLoader: CsvAssetLoader(),
        fallbackLocale: const Locale('en'),
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            theme: appTheme(Brightness.light),
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: content,
                builder: (_, widget, _) => widget,
              ),
            ),
          ),
        ),
      ),
    );
    await settleTranslations(tester);

    var mounts = 0;
    Future<FakeWeeklySummaryClient> mount({
      required bool mascot,
      bool aiOn = true,
      Map<String, Object> stored = const {},
      FakeWeeklySummaryClient? client,
      Map<String, DailyGait>? history,
      GaitScale scale = GaitScale.week,
    }) async {
      SharedPreferences.setMockInitialValues(stored);
      final fake = client ?? FakeWeeklySummaryClient();
      mounts++;
      content.value = ProviderScope(
        key: ValueKey(mounts),
        retry: (_, _) => null,
        overrides: [
          aiMissionsEnabledProvider.overrideWithValue(aiOn),
          realGaitEnabledProvider.overrideWithValue(true),
          weeklySummaryClientProvider.overrideWithValue(fake),
          gaitHistoryProvider.overrideWith(() => _History(history ?? _history)),
        ],
        child: Theme(
          data: mascot ? appThemeT2() : appTheme(Brightness.light),
          child: Material(
            child: SingleChildScrollView(
              child: Consumer(
                builder: (_, ref, _) {
                  final snapshot = ref.watch(gaitViewSnapshotProvider(scale));
                  final mobility = ref.watch(mobilityCardProvider);
                  return mascot
                      ? GaitAnalysisPanelT2(
                          snapshot: snapshot,
                          mobility: mobility,
                        )
                      : GaitAnalysisPanel(
                          snapshot: snapshot,
                          mobility: mobility,
                        );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      return fake;
    }

    final yes = {LocalSavableKey.aiFeaturesConsent.value: 'yes'};
    final sentence = find.byKey(AiWeeklyCardBody.sentenceKey);
    String shown() => tester.widget<Text>(sentence).data!;

    await withClock(Clock.fixed(_monday), () async {
      // ── AI wrote it: its sentence, a note, three lines behind a tap ──────
      for (final mascot in [false, true]) {
        final client = await mount(mascot: mascot, stored: yes);
        expect(client.calls, hasLength(1), reason: 'mascot=$mascot');
        expect(shown(), _aiSentence);
        expect(
          find.text('AI looks at your record once a week'),
          findsOneWidget,
        );
        expect(find.byKey(AiWeeklyCardBody.linesKey), findsNothing);
        // The AI card leads the page, above the mobility card.
        expect(
          tester.getTopLeft(find.byKey(AiWeeklyCardBody.cardKey)).dy,
          lessThan(tester.getTopLeft(find.byKey(MobilityCardView.cardKey)).dy),
        );
        await tester.ensureVisible(find.byKey(AiWeeklyCardBody.toggleKey));
        await tester.tap(find.byKey(AiWeeklyCardBody.toggleKey));
        await tester.pump();
        expect(find.byKey(AiWeeklyCardBody.linesKey), findsOneWidget);
        expect(find.text('這週走路量比平常多。'), findsOneWidget);
        expect(find.text('今天一起動一動吧。'), findsOneWidget);
        // The mascot's head is on the mascot look only.
        expect(_mascotHead, mascot ? findsOneWidget : findsNothing);
      }

      // ── The app's own sentence: declined by the server, offline ──────────
      for (final result in <WeeklyAiResult>[
        const WeeklyAiRefused(),
        const WeeklyAiUnreachable(),
      ]) {
        await mount(
          mascot: false,
          stored: yes,
          client: FakeWeeklySummaryClient(result: result),
        );
        expect(shown(), _fallbackSentence, reason: '$result');
        expect(find.byKey(AiWeeklyCardBody.toggleKey), findsNothing);
        expect(find.byKey(AiWeeklyCardBody.inviteKey), findsNothing);
      }

      // ── Not agreed yet: the app's sentence and one quiet invitation ──────
      for (final mascot in [false, true]) {
        final client = await mount(mascot: mascot);
        expect(client.calls, isEmpty);
        expect(shown(), _fallbackSentence);
        expect(find.byKey(AiWeeklyCardBody.inviteKey), findsOneWidget);
        expect(find.byKey(AiWeeklyCardBody.toggleKey), findsNothing);
      }

      // Declined earlier: the sentence only, no nagging.
      await mount(
        mascot: false,
        stored: {LocalSavableKey.aiFeaturesConsent.value: 'no'},
      );
      expect(shown(), _fallbackSentence);
      expect(find.byKey(AiWeeklyCardBody.inviteKey), findsNothing);

      // ── AI switched off in this build: the sentence, nothing about AI ────
      final off = await mount(mascot: false, aiOn: false, stored: yes);
      expect(off.calls, isEmpty);
      expect(shown(), _fallbackSentence);
      expect(find.byKey(AiWeeklyCardBody.inviteKey), findsNothing);
      expect(find.byKey(AiWeeklyCardBody.toggleKey), findsNothing);

      // ── Still collecting: no AI card; the mobility card says so ──────────
      await mount(mascot: false, stored: yes, history: gaitUsual(2));
      expect(find.byKey(AiWeeklyCardBody.cardKey), findsNothing);
      expect(find.byKey(MobilityCardView.cardKey), findsOneWidget);

      // ── The invitation opens the consent page; agreeing writes the card ──
      final client = await mount(mascot: false);
      await tester.ensureVisible(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.tap(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.pumpAndSettle();
      // From the card only the AI question is asked.
      expect(find.byKey(const Key('ai_consent_ai')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai_consent_yes')));
      await tester.pumpAndSettle();
      expect(client.calls, hasLength(1));
      expect(shown(), _aiSentence);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocalSavableKey.aiFeaturesConsent.value), 'yes');

      // "Do not agree" saves a no and the page goes away without a warning.
      await mount(mascot: false);
      await tester.ensureVisible(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.tap(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_consent_no')));
      await tester.pumpAndSettle();
      expect(shown(), _fallbackSentence);
      expect(find.byKey(AiWeeklyCardBody.inviteKey), findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getString(
          LocalSavableKey.aiFeaturesConsent.value,
        ),
        'no',
      );

      // Closing the page without answering leaves it unanswered: asked again.
      await mount(mascot: false);
      await tester.ensureVisible(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.tap(find.byKey(AiWeeklyCardBody.inviteKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_consent_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(AiWeeklyCardBody.inviteKey), findsOneWidget);
      expect(
        (await SharedPreferences.getInstance()).getString(
          LocalSavableKey.aiFeaturesConsent.value,
        ),
        isNull,
      );
    });

    // ── First open: one question a page, 「好」／「先不要」, the fine print
    // behind 「了解更多」 ───────────────────────────────────────────────────
    PrivacyChoice? got;
    content.value = ProviderScope(
      key: ValueKey(++mounts),
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              got = await showAiConsentPage(context, firstRun: true),
          child: const Text('open'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.byKey(const Key('ai_consent_close')), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('never your name or account'), findsOneWidget);
    await tester.tap(find.text('Learn more'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('currently Google (Gemini)', skipOffstage: false),
      findsWidgets,
    );
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    // Two equal buttons: "Not now" is as easy to reach as "OK".
    expect(find.widgetWithText(FilledButton, 'OK'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Not now'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('ai_consent_yes'))),
      tester.getSize(find.byKey(const Key('ai_consent_no'))),
    );
    await tester.tap(find.byKey(const Key('ai_consent_yes')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2'), findsOneWidget);
    expect(find.byKey(const Key('ai_consent_improve')), findsOneWidget);
    // Back returns to the first question, which can be answered again.
    await tester.tap(find.byKey(const Key('privacy_back')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.byKey(const Key('privacy_back')), findsNothing);
    await tester.tap(find.byKey(const Key('ai_consent_yes')));
    await tester.pumpAndSettle();
    expect(find.text('2 of 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('improve_consent_no')));
    await tester.pumpAndSettle();
    expect(got, (ai: true, improve: false));
    // None of the words the product does not use.
    for (final banned in ['treatment', 'diagnos', 'prescri']) {
      expect(
        find.textContaining(banned, skipOffstage: false),
        findsNothing,
        reason: banned,
      );
    }

    // ── Trends live in the tab's own switch: week has none, 4 weeks and 12
    // weeks each show the six same-shaped cards, ⓘ opens a sheet ──────────
    final metrics = [
      'dailySteps',
      'cadence',
      'walkingMinutes',
      'strideVariation',
      'symmetry',
      'doubleSupport',
    ];
    // 12 weeks need 28 days worn.
    final longHistory = {..._history, ...gaitWeek(-2), ...gaitWeek(-1)};
    await withClock(Clock.fixed(_monday), () async {
      for (final mascot in [false, true]) {
        await mount(mascot: mascot, stored: yes);
        expect(
          find.byType(GaitWeeklyTrendCards),
          findsNothing,
          reason: 'week, mascot=$mascot',
        );

        for (final scale in [GaitScale.month, GaitScale.quarter]) {
          await mount(
            mascot: mascot,
            stored: yes,
            scale: scale,
            history: longHistory,
          );
          expect(find.byType(GaitWeeklyTrendCards), findsOneWidget);
          for (final m in metrics) {
            expect(
              find.byKey(ValueKey('gait-trend-card-$m'), skipOffstage: false),
              findsOneWidget,
              reason: '$m ${scale.name} mascot=$mascot',
            );
          }
          // The steps are not drawn a second time as a chart of their own.
          expect(
            find.byType(GaitTrendChart, skipOffstage: false),
            findsNWidgets(metrics.length),
          );
          expect(
            find.textContaining(
              'Grey = your own usual range',
              skipOffstage: false,
            ),
            findsOneWidget,
          );
        }
      }

      // The week of 11/23 is better than usual on steps (the first card).
      await mount(mascot: false, stored: yes, scale: GaitScale.month);
      expect(find.text('More than usual'), findsWidgets);

      // Each card's ⓘ opens the existing help sheet, with its evidence part.
      final symmetry = find.byKey(const ValueKey('gait-trend-card-symmetry'));
      await tester.ensureVisible(symmetry);
      await tester.tap(
        find.descendant(of: symmetry, matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Left-right balance'), findsWidgets);
      expect(find.text('Evidence'), findsOneWidget);
    });
  });
}
