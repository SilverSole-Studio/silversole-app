// Renders the 銀足照護站 screens and the sharing tick box to PNG (mascot look),
// with real fonts and demo data. Not part of the test suite (it lives in
// tool/, which `flutter test` does not pick up by default); run it by hand:
//
//   flutter test tool/care_screenshots_test.dart
//
// Output: CARE_SHOTS_DIR (default build/care_shots)/<NN>_<screen>.png
//
// Themes: `classic` (light), `classic-dark` (the classic theme's default in
// the app, since AppSettings.darkMode defaults to true), `mascot` (light only;
// the app pins mascot to light).
//
// Before the first run: `python -I tool/make_cjk_fonts.py` (static CJK weights).
//
// Not covered: the QR scanner (needs a camera).
import 'dart:async';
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
import 'package:silversole/app.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/care/care_repository.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/shared/pages/care/care_routes.dart';
import 'package:silversole/shared/providers/care_providers.dart';
import 'package:silversole/core/friends/fake_friends_repository.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/friends/enter_code_page.dart';
import 'package:silversole/shared/pages/friends/friends_routes.dart';
import 'package:silversole/shared/providers/friends_provider.dart';

const _viewSize = Size(412, 915);
const _dpr = 2.0;
const _statusBar = 28.0;

class _PreloadedCsvLoader extends AssetLoader {
  _PreloadedCsvLoader(this.parser);
  final CSVParser parser;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      parser.getLanguageMap(locale.toString());
}

late CSVParser _csv;

Future<void> _loadFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    final f = File(p);
    if (!f.existsSync()) throw StateError('font file missing: $p');
    loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  }
  await loader.load();
}

const _cjk = 'HarnessCJK';

ThemeData _withCjk(ThemeData t) {
  TextTheme fix(TextTheme tt) => tt.apply(fontFamily: _cjk);
  return t.copyWith(
    textTheme: fix(t.textTheme),
    primaryTextTheme: fix(t.primaryTextTheme),
  );
}

final _outDir =
    Platform.environment['CARE_SHOTS_DIR'] ?? 'build/care_shots';
final _boundaryKey = GlobalKey();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 120));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
  }
  await tester.pump(const Duration(milliseconds: 300));
}

Future<GoRouter> _pump(
  WidgetTester tester, {
  required String location,
  required FakeCareRepository care,
  FakeFriendsRepository? friends,
}) async {
  tester.view
    ..physicalSize = _viewSize * _dpr
    ..devicePixelRatio = _dpr
    ..padding = const FakeViewPadding(top: _statusBar * _dpr)
    ..viewPadding = const FakeViewPadding(top: _statusBar * _dpr);
  final router = GoRouter(
    initialLocation: location,
    routes: [friendsRoute(enabled: true), careRoute()],
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundaryKey,
      child: ProviderScope(
        key: UniqueKey(),
        overrides: [
          careEnabledProvider.overrideWithValue(true),
          careRepositoryProvider.overrideWithValue(care),
          if (friends != null)
            friendsRepositoryProvider.overrideWithValue(friends),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
          path: 'assets/translations/strings.csv',
          assetLoader: _PreloadedCsvLoader(_csv),
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('zh', 'TW'),
          child: Builder(
            builder: (context) => MaterialApp.router(
              debugShowCheckedModeBanner: false,
              scaffoldMessengerKey: App.scaffoldMessengerKey,
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              theme: _withCjk(appThemeT2()),
              routerConfig: router,
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return router;
}

Future<void> _shot(WidgetTester tester, String name) async {
  await _settle(tester);
  final bytes = await tester.runAsync(() async {
    final boundary =
        _boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  });
  final file = File('$_outDir/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
  // ignore: avoid_print
  print('wrote ${file.path} (${(bytes.length / 1024).round()} KB)');
}

CareMemberRow _row(
  String name, {
  int steps = 1500,
  int minutes = 20,
  double? thisMin,
  double? lastMin,
  double? thisSteps,
  double? lastSteps,
  SummaryState rhythm = SummaryState.same,
  SummaryState balance = SummaryState.same,
  int worseWeeks = 0,
  bool fall = false,
  bool walking = false,
  int syncMinutesAgo = 4,
}) {
  final now = DateTime.now();
  return CareMemberRow(
    userId: 'u-$name',
    nickname: name,
    todaySteps: steps,
    todayActiveMinutes: minutes,
    lastSyncAt: now.subtract(Duration(minutes: syncMinutesAgo)),
    fallPending: fall,
    lastFallAt: fall ? now.subtract(const Duration(minutes: 6)) : null,
    activeIncreasedAt: walking ? now.subtract(const Duration(minutes: 8)) : null,
    rhythm: rhythm,
    balance: balance,
    thisDays: thisMin == null ? 0 : 3,
    lastDays: lastMin == null ? 0 : 6,
    thisAvgMinutes: thisMin,
    lastAvgMinutes: lastMin,
    thisAvgSteps: thisSteps,
    lastAvgSteps: lastSteps,
    worseWeeks: worseWeeks,
  );
}

FakeCareRepository _care() {
  final members = [
    _row('王阿姨', steps: 900, minutes: 16, fall: true, walking: true,
        syncMinutesAgo: 3, thisMin: 16, lastMin: 24, thisSteps: 1800, lastSteps: 2300),
    _row('陳伯伯', steps: 3100, minutes: 38, walking: true, thisMin: 36, lastMin: 37,
        thisSteps: 3000, lastSteps: 3100),
    _row('林奶奶', steps: 1200, minutes: 12, syncMinutesAgo: 41, thisMin: 14, lastMin: 26,
        thisSteps: 1400, lastSteps: 2300, rhythm: SummaryState.worse, worseWeeks: 3),
    _row('張爺爺', steps: 2200, minutes: 25, walking: true, thisMin: 24, lastMin: 25,
        thisSteps: 2300, lastSteps: 2400),
    _row('黃阿嬤', steps: 600, minutes: 8, syncMinutesAgo: 95, thisMin: 9, lastMin: 21,
        thisSteps: 800, lastSteps: 1900, balance: SummaryState.worse,
        rhythm: SummaryState.worse, worseWeeks: 2),
    _row('李伯伯', steps: 1900, minutes: 22, thisMin: 21, lastMin: 24, thisSteps: 2000,
        lastSteps: 2200, syncMinutesAgo: 12),
    _row('吳阿姨', steps: 2500, minutes: 30, walking: true, thisMin: 31, lastMin: 25,
        thisSteps: 2600, lastSteps: 2100),
  ];
  const memberWeek = [20, 22, 25, 24, 0, 0, 26, 24, 21, 19, 15, 14, 12, 12];
  final today = DateTime.now();
  String key(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
  return FakeCareRepository(
    staff: const CareStaffInfo(orgs: [(id: 'org', name: '三峽日照中心')]),
    overviews: {'org': CareOverview(orgName: '三峽日照中心', members: members)},
    weeks: {
      for (final m in members)
        'org/${m.userId}': CareMemberWeek(
          nickname: m.nickname,
          today: key(today),
          lastSyncAt: m.lastSyncAt,
          aiLine: '這週走得比平常少，節奏也比較不穩。',
          rhythm: m.rhythm,
          balance: m.balance,
          stepsState: SummaryState.worse,
          days: [
            for (var i = 0; i < 14; i++)
              if (memberWeek[i] > 0)
                CareDay(
                  day: key(DateTime(today.year, today.month, today.day - (13 - i))),
                  steps: memberWeek[i] * 60,
                  activeMinutes: memberWeek[i],
                  falls: 0,
                ),
          ],
        ),
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    _csv = CSVParser(File('assets/translations/strings.csv').readAsStringSync());
    final flutterRoot =
        Platform.environment['FLUTTER_ROOT'] ?? 'C:/Users/Admin/flutter';
    final pubCache =
        Platform.environment['PUB_CACHE'] ??
        '${Platform.environment['LOCALAPPDATA']}/Pub/Cache';
    final lucide = Directory('$pubCache/hosted/pub.dev')
        .listSync()
        .whereType<Directory>()
        .firstWhere((d) => d.path.contains('lucide_icons_flutter-'));
    await _loadFamily('Google Sans', ['assets/fonts/GoogleSans-VariableFont.ttf']);
    const staticDir = 'build/friends_screenshot_fonts';
    await _loadFamily(
      _cjk,
      Directory(staticDir).existsSync()
          ? [for (final w in [400, 500, 700]) '$staticDir/NotoSansTC-$w.ttf']
          : ['C:/Windows/Fonts/NotoSansTC-VF.ttf'],
    );
    await _loadFamily('MaterialIcons', [
      '$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    ]);
    await _loadFamily('packages/lucide_icons_flutter/Lucide', [
      '${lucide.path}/assets/lucide.ttf',
    ]);
  });

  testWidgets('care station screens', (tester) async {
    addTearDown(tester.view.reset);

    // 01 live, 02 this week's hand-over, 03 one resident.
    final care = _care();
    final router = await _pump(tester, location: '/care', care: care);
    await _shot(tester, '01_care_live');

    await tester.tap(find.text('本週交班'));
    await _settle(tester);
    await _shot(tester, '02_care_week');

    unawaited(router.push('/care/member', extra: ('org', 'u-林奶奶')));
    await _settle(tester);
    await _shot(tester, '03_care_member');

    // 04 the sharing tick box on the join sheet (off by default), 05 ticked.
    final friends = FakeFriendsRepository.seeded(
      latency: Duration.zero,
      simulateQrScan: false,
    );
    await friends.updateProfile(nickname: '王阿姨', avatarPreset: 8);
    final router2 = await _pump(
      tester,
      location: '/friends',
      care: FakeCareRepository(shares: {'org_yingge': false}),
      friends: friends,
    );
    unawaited(router2.push('/friends/code', extra: CodeMode.org));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), FakeFriendsRepository.demoOrgCode);
    await tester.pump(const Duration(milliseconds: 50));
    await _settle(tester);
    await _shot(tester, '04_join_sheet_share_off');
    await tester.tap(find.text('分享我的走路紀錄給這個機構的照服員'));
    await _settle(tester);
    await _shot(tester, '05_join_sheet_share_on');
  });
}
