import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/foot_slots.dart';
import 'package:silversole/shared/models/foot_side.dart';

FitnessResult result(int i, {FitnessTest test = FitnessTest.chairStand}) =>
    FitnessResult(
      test: test,
      value: i.toDouble(),
      at: DateTime(2026, 11, 1).add(Duration(days: i)),
      foot: MeasuredFoot.both,
      age: 70,
      sex: FitnessSex.female,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('profile', () {
    test('empty by default', () async {
      expect(await loadFitnessProfile(), FitnessProfile.empty);
    });

    test('saves and loads, and can be cleared', () async {
      await saveFitnessProfile(
        const FitnessProfile(birthYear: 1950, sex: FitnessSex.undisclosed),
      );
      final p = await loadFitnessProfile();
      expect(p.birthYear, 1950);
      expect(p.sex, FitnessSex.undisclosed);
      await saveFitnessProfile(p.copyWith(birthYear: null, sex: null));
      expect(await loadFitnessProfile(), FitnessProfile.empty);
    });

    test('age is this year minus the birth year', () {
      expect(const FitnessProfile(birthYear: 1950).ageIn(2026), 76);
      expect(FitnessProfile.empty.ageIn(2026), isNull);
    });

    test('the offered years end 40 before this year', () {
      expect(FitnessProfile.maxBirthYear(2026), 2026);
      expect(FitnessProfile.minBirthYear, 1900);
    });
  });

  group('results', () {
    test('round trip keeps every field', () async {
      await saveFitnessResults([result(3), result(4, test: FitnessTest.march)]);
      final list = await loadFitnessResults();
      expect(list, hasLength(2));
      expect(list.first.value, 3);
      expect(list.first.age, 70);
      expect(list.first.sex, FitnessSex.female);
      expect(list.first.foot, MeasuredFoot.both);
      expect(list.last.test, FitnessTest.march);
      expect(list.first.at, result(3).at);
    });

    test('keeps the latest 50', () {
      var list = <FitnessResult>[];
      for (var i = 0; i < 60; i++) {
        list = appendFitnessResult(list, result(i));
      }
      expect(list, hasLength(kFitnessResultsKept));
      expect(list.first.value, 10);
      expect(list.last.value, 59);
    });

    test('latest of a test', () {
      final list = [result(1), result(2, test: FitnessTest.march), result(3)];
      expect(latestFitnessResult(list, FitnessTest.chairStand)!.value, 3);
      expect(latestFitnessResult(list, FitnessTest.oneLegStand), isNull);
    });

    test('corrupt text gives an empty list; bad rows are skipped', () {
      expect(decodeFitnessResults('nope'), isEmpty);
      expect(decodeFitnessResults(null), isEmpty);
      expect(
        decodeFitnessResults(
          '[{"test":"x"},{"test":"march_2min","value":5,"at":1}]',
        ),
        hasLength(1),
      );
    });
  });

  group('foot slots', () {
    test('assigned sides are kept', () {
      final a = assignFeet([
        (key: 'a', side: FootSide.left),
        (key: 'b', side: FootSide.right),
      ]);
      expect(a.slotOf, {'a': FootSide.left, 'b': FootSide.right});
      expect(a.guessed, isEmpty);
    });

    test('a lone sole with no side counts as the right foot, guessed', () {
      final a = assignFeet([(key: 'a', side: null)]);
      expect(a.slotOf, {'a': FootSide.right});
      expect(a.guessed, {'a'});
      expect(a.isSingle, isTrue);
    });

    test('an unassigned sole takes the free foot', () {
      final a = assignFeet([
        (key: 'a', side: FootSide.right),
        (key: 'b', side: null),
      ]);
      expect(a.slotOf['b'], FootSide.left);
    });

    test('two soles on the same side do not share a foot', () {
      final a = assignFeet([
        (key: 'a', side: FootSide.left),
        (key: 'b', side: FootSide.left),
      ]);
      expect(a.slotOf.values.toSet(), {FootSide.left, FootSide.right});
    });
  });
}
