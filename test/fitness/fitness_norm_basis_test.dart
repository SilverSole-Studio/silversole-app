import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/norms.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/widgets/fitness/fitness_norm_line.dart';

import '../helpers/translations.dart';

class _Profile extends FitnessProfileNotifier {
  _Profile(this.profile);

  final FitnessProfile profile;

  @override
  FitnessProfile build() => profile;
}

FitnessNorms get shipped => FitnessNorms.parse(
  File('assets/norms/fitness_norms.json').readAsStringSync(),
);

FitnessNorms _single({
  String sex = 'female',
  int ageMin = 60,
  int ageMax = 64,
  num p50 = 9.5,
  String source = 'fixture',
}) => FitnessNorms.parse(
  jsonEncode([
    {
      'test': 'chair_stand',
      'sex': sex,
      'ageMin': ageMin,
      'ageMax': ageMax,
      'p10': 1,
      'p30': 8,
      'p50': p50,
      'p70': 12,
      'p90': 20,
      'unit': 'count',
      'source': source,
      'level': '',
    },
  ]),
);

Future<void> _pump(
  WidgetTester tester, {
  required FitnessNorms norms,
  required FitnessProfile profile,
  required FitnessTest test,
  required double value,
  Locale locale = const Locale('zh', 'TW'),
}) async {
  await EasyLocalization.ensureInitialized();
  await tester.runAsync(
    () => tester.pumpWidget(
      ProviderScope(
        overrides: [
          fitnessNormsProvider.overrideWith((ref) async => norms),
          fitnessProfileProvider.overrideWith(() => _Profile(profile)),
        ],
        child: EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('zh', 'TW')],
          startLocale: locale,
          path: 'assets/translations/strings.csv',
          assetLoader: CsvAssetLoader(),
          fallbackLocale: const Locale('en'),
          child: Builder(
            builder: (context) => MaterialApp(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              home: Scaffold(
                body: FitnessNormLine(test: test, value: value),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await settleTranslations(tester);
  // The norms arrive through a FutureProvider.
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}

String _p50(FitnessNorm n) => n.p50 == n.p50.roundToDouble()
    ? '${n.p50.round()}'
    : n.p50.toStringAsFixed(1);

FitnessProfile _profile(int age, FitnessSex? sex) =>
    FitnessProfile(birthYear: DateTime.now().year - age, sex: sex);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the citation is read from the source text', () {
    final n = shipped.find(FitnessTest.chairStand, FitnessSex.female, 67)!;
    expect(n.citation, 'Healthcare 2024');
    expect(n.isChiayi, isTrue);
    final fixture = _single().entries.single;
    expect(fixture.citation, isNull);
    expect(fixture.isChiayi, isFalse);
  });

  testWidgets('a compared result shows where the range comes from', (
    tester,
  ) async {
    final norm = shipped.find(FitnessTest.chairStand, FitnessSex.female, 67)!;
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(67, FitnessSex.female),
      test: FitnessTest.chairStand,
      value: norm.p50,
    );
    expect(find.text('同齡參考範圍：一般'), findsOneWidget);
    expect(norm.ageMin, 65);
    expect(norm.ageMax, 69);
    expect(
      find.text(
        '依據：嘉義社區長者常模（Healthcare 2024），'
        '同齡女性 65–69 歲中位數 ${_p50(norm)} 次',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the numbers follow the norm that was matched', (tester) async {
    final norm = shipped.find(FitnessTest.march, FitnessSex.male, 78)!;
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(78, FitnessSex.male),
      test: FitnessTest.march,
      value: norm.p50,
    );
    final text = tester.widget<Text>(find.byKey(fitnessNormBasisKey)).data!;
    expect(text, contains('男性 ${norm.ageMin}–${norm.ageMax} 歲'));
    expect(text, contains('中位數 ${_p50(norm)} 次'));
    expect(text, contains('Healthcare 2024'));
  });

  testWidgets('English reads the same way', (tester) async {
    final norm = shipped.find(FitnessTest.chairStand, FitnessSex.female, 67)!;
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(67, FitnessSex.female),
      test: FitnessTest.chairStand,
      value: norm.p50,
      locale: const Locale('en'),
    );
    expect(
      find.text(
        'Basis: Chiayi community-dwelling older adults norms '
        '(Healthcare 2024); same-age females aged 65–69; '
        'median ${_p50(norm)} times',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no profile, no group or no norm for the test: no basis line', (
    tester,
  ) async {
    // Birth year and sex not filled in.
    await _pump(
      tester,
      norms: shipped,
      profile: FitnessProfile.empty,
      test: FitnessTest.chairStand,
      value: 15,
    );
    expect(find.byKey(fitnessNormBasisKey), findsNothing);
    expect(find.textContaining('依據'), findsNothing);

    // Age outside every group.
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(50, FitnessSex.female),
      test: FitnessTest.chairStand,
      value: 15,
    );
    expect(find.byKey(fitnessNormBasisKey), findsNothing);

    // Single-leg stand has no norm.
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(67, FitnessSex.female),
      test: FitnessTest.oneLegStand,
      value: 8,
    );
    expect(find.byKey(fitnessNormBasisKey), findsNothing);

    // Sex "not say".
    await _pump(
      tester,
      norms: shipped,
      profile: _profile(67, FitnessSex.undisclosed),
      test: FitnessTest.chairStand,
      value: 15,
    );
    expect(find.byKey(fitnessNormBasisKey), findsNothing);
  });

  testWidgets('a source with no citation still reads, as plain norms', (
    tester,
  ) async {
    await _pump(
      tester,
      norms: _single(),
      profile: _profile(62, FitnessSex.female),
      test: FitnessTest.chairStand,
      value: 9,
    );
    expect(
      tester.widget<Text>(find.byKey(fitnessNormBasisKey)).data,
      '依據：常模，同齡女性 60–64 歲中位數 9.5 次',
    );
  });
}
