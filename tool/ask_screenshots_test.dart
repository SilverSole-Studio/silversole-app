// Renders 問銀足 (the list, an opened answer, the medical hand-over, no match)
// and its entry card on the report tab, in the mascot and two classic looks.
//
//   flutter test tool/ask_screenshots_test.dart
//
// Output: ASK_SHOTS_DIR (default build/ask_shots)/<NN>_<screen>.png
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
import 'package:silversole/core/ask/qa_bank.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/shared/pages/analytics_page.dart';
import 'package:silversole/shared/pages/ask/ask_routes.dart';
import 'package:silversole/shared/pages/theme_two/analytics_page_t2.dart';
import 'package:silversole/shared/providers/ask_provider.dart';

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
    Platform.environment['ASK_SHOTS_DIR'] ?? 'build/ask_shots';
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
  required ThemeData theme,
  required QaBank bank,
  required bool mascot,
}) async {
  tester.view
    ..physicalSize = _viewSize * _dpr
    ..devicePixelRatio = _dpr
    ..padding = const FakeViewPadding(top: _statusBar * _dpr)
    ..viewPadding = const FakeViewPadding(top: _statusBar * _dpr);
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            mascot ? const AnalyticsPageT2() : const AnalyticsPage(),
      ),
      askRoute(),
    ],
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundaryKey,
      child: ProviderScope(
        key: UniqueKey(),
        overrides: [qaBankProvider.overrideWith((ref) async => bank)],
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
              theme: _withCjk(theme),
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // ignore: invalid_use_of_visible_for_testing_member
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

  Future<void> look(
    WidgetTester tester,
    String name,
    ThemeData theme,
    bool mascot,
  ) async {
    addTearDown(tester.view.reset);
    final bank = QaBank.fromJsonString(
      File('assets/ask/qa_bank.json').readAsStringSync(),
    );
    final router = await _pump(
      tester,
      location: '/',
      theme: theme,
      bank: bank,
      mascot: mascot,
    );
    await _shot(tester, '${name}_1_report');

    unawaited(router.push('/ask'));
    await _settle(tester);
    await _shot(tester, '${name}_2_list');

    await tester.tap(find.text('練平衡真的能減少跌倒嗎？'));
    await _settle(tester);
    await _shot(tester, '${name}_3_open');

    await tester.enterText(find.byType(TextField), '長輩要吃什麼藥');
    await _settle(tester);
    await _shot(tester, '${name}_4_medical');

    await tester.enterText(find.byType(TextField), '天氣');
    await _settle(tester);
    await _shot(tester, '${name}_5_notfound');
  }

  testWidgets('mascot', (t) => look(t, 'mascot', appThemeT2(), true));
  testWidgets('techLight', (t) => look(t, 'techLight', appTheme(Brightness.light), false));
  testWidgets('journal', (t) => look(t, 'journal', appThemeC(), false));
}
