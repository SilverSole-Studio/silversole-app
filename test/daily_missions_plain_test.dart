import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/notify/daily_reminder.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/daily_missions_bottom_modal.dart';

/// Bounded pumping: the plan's spinner animates until it has loaded, so
/// `pumpAndSettle` is not used.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A mission the coach picked for a weak spot says it in plain words with no
/// figures; the numbers are one tap away.
void main() {
  testWidgets('first layer has no figures, the (i) opens the basis', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final plan = MissionPlan(
      day: gaitDateKey(DateTime.now()),
      source: MissionPlanSource.rule,
      items: const [
        MissionPlanItem('foot_check'),
        MissionPlanItem(
          'rhythm',
          focus: FocusArea.rhythm,
          proven: true,
          why: FindingExplanation(
            translationKey: 'explain_stride_cv_up',
            args: {
              'value': '4.8',
              'baseline': '3.1',
              'diff': '1.7',
              'weeks': '3',
            },
            weeksKey: 'explain_weeks',
          ),
        ),
        MissionPlanItem('canoe'),
        MissionPlanItem('fish'),
      ],
    );
    SharedPreferences.setMockInitialValues({
      LocalSavableKey.dailyMissionPlan.value: plan.encode(),
      LocalSavableKey.dailyReminder.value: const ReminderSettings(
        asked: true,
      ).encode(),
    });
    {
      await tester.pumpWidget(
        ProviderScope(
          child: EasyLocalization(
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
                home: const Scaffold(body: DailyMissionsSheet()),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.text(
          'Your step rhythm was a bit uneven this week. Play this to practise it\n'
          'This game has worked for your step rhythm before',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('4.8'), findsNothing);
      expect(find.textContaining('Main basis'), findsNothing);
      expect(find.byKey(const Key('mission_why_detail')), findsNothing);
      // Only the coach's mission has the (i).
      expect(find.byKey(const Key('mission_why_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('mission_why_button')));
      await _settle(tester);
      expect(find.byKey(const Key('mission_why_detail')), findsOneWidget);
      expect(find.textContaining('4.8%'), findsOneWidget);
      expect(find.textContaining('Main basis'), findsOneWidget);

      await tester.tap(find.byKey(const Key('mission_why_button')));
      await _settle(tester);
      expect(find.byKey(const Key('mission_why_detail')), findsNothing);
    }
  });
}
