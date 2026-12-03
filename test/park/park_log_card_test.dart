import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/park/park_log.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/models/auth_model.dart';
import 'package:silversole/shared/pages/analytics_page.dart';
import 'package:silversole/shared/pages/theme_two/analytics_page_t2.dart';
import 'package:silversole/shared/providers/auth_provider.dart';
import 'package:silversole/shared/providers/park_log_provider.dart';
import 'package:silversole/shared/widgets/ask/ask_entry_card.dart';
import 'package:silversole/shared/widgets/park/park_log_card.dart';

import '../helpers/translations.dart';

/// Where to write one PNG per look; unset means no pictures.
final _shots = Platform.environment['EARLY_ACCESS_SHOTS'];

class _SignedOut extends AuthUserNotifier {
  @override
  UserData? build() => null;
}

class _Log extends ParkLogNotifier {
  _Log(this.log);

  final ParkLog log;

  @override
  ParkLog build() => log;
}

ParkLog _filled() {
  final today = DateTime.now();
  var log = const ParkLog();
  String day(int back) {
    final d = DateTime(today.year, today.month, today.day - back);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  for (final (back, chair) in [(9, 9), (6, 10), (3, 11), (0, 14)]) {
    log = log.add(
      ParkRecord(
        date: day(back),
        chairStands: chair,
        oneLegLeft: back == 0 ? 8.4 : null,
        oneLegRight: back == 0 ? 10 : null,
      ),
      today: today,
    );
  }
  return log;
}

Widget _pageFor(AppThemeVariant v) => v == AppThemeVariant.mascot
    ? const AnalyticsPageT2()
    : const AnalyticsPage();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the report tab shows 晨操紀錄 where the fitness card was, with '
      '問銀足 right under it, on all five looks', (tester) async {
    await EasyLocalization.ensureInitialized();
    if (_shots != null) {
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
      ..physicalSize = const Size(412, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final content = ValueNotifier<Widget>(const SizedBox());
    final theme = ValueNotifier<ThemeData>(appTheme(Brightness.light));
    addTearDown(content.dispose);
    addTearDown(theme.dispose);
    final boundary = GlobalKey();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ValueListenableBuilder<ThemeData>(
            valueListenable: theme,
            builder: (_, t, _) => Theme(
              data: t,
              child: RepaintBoundary(
                key: boundary,
                child: ValueListenableBuilder(
                  valueListenable: content,
                  builder: (_, w, _) => w,
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/game-webview',
          builder: (_, state) =>
              Scaffold(body: Text('GAME ${(state.extra! as Map)['url']}')),
        ),
        GoRoute(
          path: '/ask',
          builder: (_, _) => const Scaffold(body: Text('ASK')),
        ),
      ],
    );

    await tester.runAsync(
      () => tester.pumpWidget(
        EasyLocalization(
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
              theme: appTheme(Brightness.light),
              routerConfig: router,
            ),
          ),
        ),
      ),
    );
    await settleTranslations(tester);

    Future<void> mount(AppThemeVariant v, ParkLog log) async {
      theme.value = appThemeFor(v);
      content.value = ProviderScope(
        key: UniqueKey(),
        retry: (_, _) => null,
        overrides: [
          authUserProvider.overrideWith(_SignedOut.new),
          parkLogProvider.overrideWith(() => _Log(log)),
        ],
        child: _pageFor(v),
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

    void expectOrder(String v) {
      // The mascot look folds 問銀足 into the AI card above when it has one.
      if (find.byType(AskEntryCard).evaluate().isEmpty) {
        expect(find.byType(AskSuggestions), findsOneWidget, reason: v);
        expect(find.byType(ParkLogCard), findsOneWidget, reason: v);
        return;
      }
      final park = tester.getTopLeft(find.byType(ParkLogCard)).dy;
      final ask = tester.getTopLeft(find.byType(AskEntryCard)).dy;
      expect(find.byType(ParkLogCard), findsOneWidget, reason: v);
      expect(park, lessThan(ask), reason: '$v: 晨操紀錄 above 問銀足');
      expect(
        tester.getBottomLeft(find.byType(ParkLogCard)).dy,
        lessThanOrEqualTo(ask),
        reason: '$v: 問銀足 directly under',
      );
    }

    const banned = ['測驗', '檢測', '評估', '正常', '異常', '同齡', '分'];

    for (final v in AppThemeVariant.values) {
      // With records.
      await mount(v, _filled());
      expectOrder(v.name);
      expect(find.text('晨操紀錄'), findsOneWidget, reason: v.name);
      expect(find.text('體適能小測驗'), findsNothing);
      expect(find.text('14 下'), findsOneWidget, reason: v.name);
      expect(find.text('比上次多 3 下'), findsOneWidget, reason: v.name);
      expect(find.text('左 8.4 秒  右 10 秒'), findsOneWidget, reason: v.name);
      expect(find.byKey(const ValueKey('park_trend')), findsOneWidget);
      expect(find.byKey(const ValueKey('park_empty')), findsNothing);
      final cardText = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(ParkLogCard),
              matching: find.byType(Text),
            ),
          )
          .map((t) => t.data ?? '')
          .join(' ');
      for (final w in banned) {
        expect(cardText.contains(w), isFalse, reason: '${v.name} has $w');
      }
      await shot('${v.name}_有資料');

      // Nothing yet.
      await mount(v, const ParkLog());
      expectOrder(v.name);
      expect(find.byKey(const ValueKey('park_empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('park_gain')), findsNothing);
      await shot('${v.name}_沒資料');
    }

    // Tapping the card opens the park game.
    await mount(AppThemeVariant.values.first, const ParkLog());
    await tester.ensureVisible(find.byType(ParkLogCard));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ParkLogCard));
    await tester.pumpAndSettle();
    expect(find.textContaining('game/park/'), findsOneWidget);
  });
}
