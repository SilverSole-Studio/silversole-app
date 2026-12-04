import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/models/auth_model.dart';
import 'package:silversole/shared/pages/home_body.dart';
import 'package:silversole/shared/providers/auth_provider.dart';
import 'package:silversole/shared/pages/theme_b/home_body_b.dart';
import 'package:silversole/shared/pages/theme_c/home_body_c.dart';
import 'package:silversole/shared/pages/theme_two/home_body_t2.dart';
import 'package:silversole/shared/models/gait_analysis_data.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/weekly_summary_provider.dart';
import 'package:silversole/shared/widgets/ask/ask_entry_card.dart';
import 'package:silversole/shared/widgets/early_access_tag.dart';
import 'package:silversole/shared/widgets/gait/ai_weekly_card.dart';
import 'package:silversole/shared/widgets/gait/gait_panel.dart';
import 'package:silversole/shared/widgets/gait/gait_panel_t2.dart';

import 'helpers/fake_weekly_summary_client.dart';
import 'helpers/gait_weeks.dart';
import 'helpers/translations.dart';
import 'package:silversole/core/gait/daily_gait.dart';

/// Where to write one PNG per look; unset means no pictures.
final _shots = Platform.environment['EARLY_ACCESS_SHOTS'];

class _SignedOut extends AuthUserNotifier {
  @override
  UserData? build() => null;
}

class _History extends GaitHistoryNotifier {
  @override
  Map<String, DailyGait> build() => {
    ...gaitUsual(3),
    ...gaitWeek(3, steps: 3900),
  };
}

Widget _homeFor(AppThemeVariant v) => switch (v) {
  AppThemeVariant.mascot => const HomeBodyT2(),
  AppThemeVariant.dashboard => const HomeBodyB(),
  AppThemeVariant.journal => const HomeBodyC(),
  _ => const HomeBody(),
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the tag sits on all three features and the old gait banner, '
      'on all five looks, and opens a short note', (tester) async {
    await EasyLocalization.ensureInitialized();
    if (_shots != null) {
      // Real CJK glyphs for the screenshots (tests draw boxes otherwise).
      await tester.runAsync(() async {
        final bytes = await File(
          'C:/Windows/Fonts/NotoSansTC-VF.ttf',
        ).readAsBytes();
        for (final family in [
          'Google Sans',
          'Chiron GoRound TC',
          'LXGW WenKai TC',
        ]) {
          final loader = FontLoader(family)
            ..addFont(Future.value(ByteData.view(bytes.buffer)));
          await loader.load();
        }
      });
      Directory(_shots!).createSync(recursive: true);
    }
    tester.view
      ..physicalSize = const Size(412, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final content = ValueNotifier<Widget>(const SizedBox());
    final theme = ValueNotifier<ThemeData>(appTheme(Brightness.light));
    addTearDown(content.dispose);
    addTearDown(theme.dispose);
    final boundary = GlobalKey();

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
        path: 'assets/translations/strings.csv',
        assetLoader: CsvAssetLoader(),
        fallbackLocale: const Locale('en'),
        startLocale: const Locale('zh', 'TW'),
        child: Builder(
          builder: (context) => ValueListenableBuilder<ThemeData>(
            valueListenable: theme,
            builder: (_, t, _) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: t,
              home: Scaffold(
                backgroundColor: t.scaffoldBackgroundColor,
                body: RepaintBoundary(
                  key: boundary,
                  child: ValueListenableBuilder(
                    valueListenable: content,
                    builder: (_, w, _) => w,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settleTranslations(tester);

    Future<void> mount(AppThemeVariant v, Widget child) async {
      theme.value = appThemeFor(v);
      content.value = ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authUserProvider.overrideWith(_SignedOut.new),
          aiMissionsEnabledProvider.overrideWithValue(true),
          realGaitEnabledProvider.overrideWithValue(true),
          weeklySummaryClientProvider.overrideWithValue(
            FakeWeeklySummaryClient(),
          ),
          gaitHistoryProvider.overrideWith(_History.new),
        ],
        child: child,
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: v.name);
    }

    Future<void> shot(String name) async {
      if (_shots == null) return;
      await tester.runAsync(() async {
        final ro =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await ro.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    for (final v in AppThemeVariant.values) {
      // Today's missions on the home page.
      await mount(v, _homeFor(v));
      expect(
        find.byType(EarlyAccessTag),
        findsOneWidget,
        reason: '${v.name} home',
      );
      expect(find.text('搶先體驗'), findsOneWidget);
      await shot('${v.name}_1_今日任務');

      // Report tab: 問銀足 card, AI weekly line, gait banner.
      await mount(
        v,
        SingleChildScrollView(
          child: Consumer(
            builder: (_, ref, _) {
              final snapshot = ref.watch(
                gaitViewSnapshotProvider(GaitScale.week),
              );
              final mobility = ref.watch(mobilityCardProvider);
              final mascot = v == AppThemeVariant.mascot;
              return Column(
                children: [
                  const AskEntryCard(),
                  mascot
                      ? GaitAnalysisPanelT2(
                          snapshot: snapshot,
                          mobility: mobility,
                        )
                      : GaitAnalysisPanel(
                          snapshot: snapshot,
                          mobility: mobility,
                        ),
                ],
              );
            },
          ),
        ),
      );
      // 問銀足 + AI weekly line + gait "beta" banner.
      expect(
        find.byType(EarlyAccessTag),
        findsNWidgets(3),
        reason: '${v.name} report',
      );
      expect(find.byKey(AiWeeklyCardBody.cardKey), findsOneWidget);
      expect(find.textContaining('測試中'), findsNothing);
      await shot('${v.name}_2_報告頁');
    }

    // Tapping the tag opens the note; the card's own tap is not triggered.
    await mount(AppThemeVariant.techLight, const AskEntryCard());
    await tester.tap(find.byKey(EarlyAccessTag.tagKey));
    await tester.pumpAndSettle();
    expect(find.text('這是新功能，搶先體驗期間免費。'), findsOneWidget);
    expect(find.textContaining('付費'), findsNothing);
    expect(find.textContaining('訂閱'), findsNothing);
    await tester.tap(find.text('確認'));
    await tester.pumpAndSettle();
    expect(find.text('這是新功能，搶先體驗期間免費。'), findsNothing);
  });
}
