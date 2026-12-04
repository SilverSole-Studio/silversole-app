import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/ask/qa_bank.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/analytics_page.dart';
import 'package:silversole/shared/pages/ask/ask_routes.dart';
import 'package:silversole/shared/pages/theme_two/analytics_page_t2.dart';
import 'package:silversole/shared/providers/ask_provider.dart';

import '../helpers/translations.dart';

Future<void> _pump(WidgetTester tester, Widget home, {ThemeData? theme}) async {
  final bank = QaBank.fromJsonString(
    File('assets/ask/qa_bank.json').readAsStringSync(),
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      askRoute(),
    ],
  );
  await EasyLocalization.ensureInitialized();
  await tester.runAsync(
    () => tester.pumpWidget(
      ProviderScope(
        overrides: [qaBankProvider.overrideWith((ref) async => bank)],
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
              theme: theme ?? appTheme(Brightness.light),
              routerConfig: router,
            ),
          ),
        ),
      ),
    ),
  );
  await settleTranslations(tester);
}

Future<void> _openAsk(WidgetTester tester) async {
  await _pump(tester, const SizedBox());
  final ctx = tester.element(find.byType(SizedBox).first);
  GoRouter.of(ctx).go('/ask');
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('list, open an answer with its source, search narrows', (
    tester,
  ) async {
    await _openAsk(tester);
    expect(find.text('問銀足'), findsOneWidget);
    expect(find.text('找不到相關問題'), findsNothing);
    expect(find.text('長輩一週要動多久才夠？'), findsOneWidget);

    await tester.tap(find.text('長輩一週要動多久才夠？'));
    await tester.pumpAndSettle();
    expect(find.textContaining('150 到 300 分鐘'), findsOneWidget);
    expect(find.textContaining('WHO（2020）'), findsOneWidget);
    expect(find.text('查看原文'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '臥床');
    await tester.pumpAndSettle();
    expect(find.text('長輩一直躺著休息，會怎樣？'), findsOneWidget);
    expect(find.text('長輩一週要動多久才夠？'), findsNothing);
    expect(find.textContaining('1966'), findsNothing);
  });

  testWidgets('medical wording shows the fixed hand-over card', (tester) async {
    await _openAsk(tester);
    await tester.enterText(find.byType(TextField), '長輩要吃什麼藥');
    await tester.pumpAndSettle();
    expect(find.textContaining('醫療專業人員判斷'), findsOneWidget);
    expect(find.text('1966 長照專線'), findsOneWidget);
    expect(find.text('緊急狀況請打 119'), findsOneWidget);
    expect(find.text('找不到相關問題'), findsOneWidget);
  });

  testWidgets('no match shows the message and the topics; a topic opens its '
      'questions', (tester) async {
    await _openAsk(tester);
    await tester.enterText(find.byType(TextField), '天氣');
    await tester.pumpAndSettle();
    expect(find.text('找不到相關問題'), findsOneWidget);
    expect(find.textContaining('醫療專業人員判斷'), findsNothing);
    // The topic rows under the message (the tag row above has the same names).
    await tester.tap(find.text('看懂銀足').last);
    await tester.pumpAndSettle();
    expect(find.text('找不到相關問題'), findsNothing);
    expect(find.text('銀足怎麼判斷長輩走路有沒有變化？'), findsOneWidget);
    expect(find.text('長輩一週要動多久才夠？'), findsNothing);
  });

  testWidgets('classic report tab has the entry and it opens /ask', (
    tester,
  ) async {
    await _pump(tester, const AnalyticsPage());
    final inCard = find.text('看全部問題');
    final entry = inCard.evaluate().isNotEmpty ? inCard : find.text('問銀足');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('mascot report tab has the entry and it opens /ask', (
    tester,
  ) async {
    await _pump(tester, const AnalyticsPageT2(), theme: appThemeT2());
    // 問銀足 sits inside the AI card when there is one, a separate card when
    // not; either way it opens /ask.
    final inCard = find.text('看全部問題');
    final entry = inCard.evaluate().isNotEmpty ? inCard : find.text('問銀足');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });
}
