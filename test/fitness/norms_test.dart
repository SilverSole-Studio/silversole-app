import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/norms.dart';

// Test fixture only: these numbers are made up for the tests and are not
// norms. The shipped norms are tested against the real file below.
Map<String, Object?> row(
  String test,
  String sex,
  int a,
  int b, {
  num p30 = 8,
  num p70 = 12,
}) => {
  'test': test,
  'sex': sex,
  'ageMin': a,
  'ageMax': b,
  'p10': 1,
  'p30': p30,
  'p50': 10,
  'p70': p70,
  'p90': 20,
  'unit': 'count',
  'source': 'fixture',
  'level': '【測試】',
};

final norms = FitnessNorms.parse(
  jsonEncode([
    row('chair_stand', 'female', 65, 69),
    row('chair_stand', 'female', 70, 74, p30: 6, p70: 10),
    row('chair_stand', 'male', 65, 69),
    row('march_2min', 'female', 65, 69, p30: 60, p70: 90),
  ]),
);

NormLookup look(
  FitnessTest t,
  double v, {
  int? age = 67,
  FitnessSex? sex = FitnessSex.female,
}) => norms.lookup(test: t, value: v, age: age, sex: sex);

void main() {
  // The shipped norms are Wang et al., Healthcare 2024;12(2):213 (table 4),
  // parsed straight from the Europe PMC full text: every row must load, and
  // both tests must cover 65–84 for both sexes in five-year groups.
  test('the shipped file loads in full and covers 65–84 for both sexes', () {
    final raw = File('assets/norms/fitness_norms.json').readAsStringSync();
    final rows = jsonDecode(raw) as List;
    final shipped = FitnessNorms.parse(raw);
    expect(shipped.entries, hasLength(rows.length));
    for (final e in shipped.entries) {
      expect(e.source, contains('Healthcare 2024'));
      expect(e.level, '【原文】');
    }
    for (final t in [FitnessTest.chairStand, FitnessTest.march]) {
      for (final sex in [FitnessSex.male, FitnessSex.female]) {
        for (final age in [65, 69, 70, 74, 75, 79, 80, 84]) {
          expect(shipped.find(t, sex, age), isNotNull, reason: '$t $sex $age');
        }
      }
    }
    // Spot check against the paper: men 75–79 chair stand P30 13.7, P70 20.
    NormBand? band(double v) => shipped
        .lookup(
          test: FitnessTest.chairStand,
          value: v,
          age: 77,
          sex: FitnessSex.male,
        )
        .band;
    expect(band(13.6), NormBand.low);
    expect(band(20), NormBand.typical);
    expect(band(20.5), NormBand.high);
  });

  group('bands', () {
    test('below p30 is low', () {
      expect(look(FitnessTest.chairStand, 7.9).band, NormBand.low);
    });
    test('p30 and p70 themselves are typical', () {
      expect(look(FitnessTest.chairStand, 8).band, NormBand.typical);
      expect(look(FitnessTest.chairStand, 12).band, NormBand.typical);
      expect(look(FitnessTest.chairStand, 10).band, NormBand.typical);
    });
    test('above p70 is high', () {
      expect(look(FitnessTest.chairStand, 12.1).band, NormBand.high);
    });
    test('picks the test, sex and age group', () {
      expect(look(FitnessTest.march, 70).band, NormBand.typical);
      expect(
        look(FitnessTest.chairStand, 7, age: 72).band,
        NormBand.typical, // 70-74 group: p30 is 6
      );
      expect(
        look(FitnessTest.chairStand, 7, sex: FitnessSex.male).band,
        NormBand.low,
      );
    });
  });

  group('age edges', () {
    test('group ends are included', () {
      expect(
        look(FitnessTest.chairStand, 9, age: 65).status,
        NormStatus.compared,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: 69).status,
        NormStatus.compared,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: 70).status,
        NormStatus.compared,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: 74).status,
        NormStatus.compared,
      );
    });
    test('outside the groups is "being prepared"', () {
      expect(
        look(FitnessTest.chairStand, 9, age: 64).status,
        NormStatus.noNorm,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: 75).status,
        NormStatus.noNorm,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: 85).status,
        NormStatus.noNorm,
      );
    });
  });

  group('no comparison', () {
    test('no group in the data', () {
      expect(
        look(FitnessTest.march, 70, sex: FitnessSex.male).status,
        NormStatus.noNorm,
      );
      expect(
        FitnessNorms.empty
            .lookup(
              test: FitnessTest.chairStand,
              value: 10,
              age: 70,
              sex: FitnessSex.female,
            )
            .status,
        NormStatus.noNorm,
      );
    });
    test('missing age or sex asks for the profile', () {
      expect(
        look(FitnessTest.chairStand, 9, age: null).status,
        NormStatus.needProfile,
      );
      expect(
        look(FitnessTest.chairStand, 9, sex: null).status,
        NormStatus.needProfile,
      );
      expect(
        look(FitnessTest.chairStand, 9, age: null, sex: null).status,
        NormStatus.needProfile,
      );
    });
    test('"prefer not to say" is not compared', () {
      expect(
        look(FitnessTest.chairStand, 9, sex: FitnessSex.undisclosed).status,
        NormStatus.skipped,
      );
      expect(
        look(
          FitnessTest.chairStand,
          9,
          age: null,
          sex: FitnessSex.undisclosed,
        ).status,
        NormStatus.skipped,
      );
    });
    test('the one-leg stand has no norm, even if a row exists', () {
      final withRow = FitnessNorms.parse(
        jsonEncode([row('one_leg_stand', 'female', 65, 69)]),
      );
      for (final sex in [null, ...FitnessSex.values]) {
        expect(
          withRow
              .lookup(
                test: FitnessTest.oneLegStand,
                value: 10,
                age: 67,
                sex: sex,
              )
              .status,
          NormStatus.selfOnly,
        );
      }
    });
  });

  group('parsing', () {
    test('garbage gives no norms', () {
      expect(FitnessNorms.parse('not json').entries, isEmpty);
      expect(FitnessNorms.parse('{}').entries, isEmpty);
      expect(FitnessNorms.parse(null).entries, isEmpty);
    });
    test('bad entries are skipped, good ones kept', () {
      final n = FitnessNorms.parse(
        jsonEncode([
          row('chair_stand', 'female', 65, 69),
          {'test': 'chair_stand'},
          row('nope', 'female', 65, 69),
          row('chair_stand', 'undisclosed', 65, 69),
          row('chair_stand', 'female', 70, 65),
          'text',
        ]),
      );
      expect(n.entries, hasLength(1));
      expect(n.entries.single.source, 'fixture');
    });
  });
}
