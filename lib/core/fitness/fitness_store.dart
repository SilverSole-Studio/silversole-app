import 'dart:convert';

import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/fitness/fitness_types.dart';

/// Birth year and sex, both optional. Kept on the phone only.
class FitnessProfile {
  const FitnessProfile({this.birthYear, this.sex});

  static const empty = FitnessProfile();

  /// Oldest year offered.
  static const minBirthYear = 1900;

  /// Youngest offered: this year (user 2026-12-04：可以填的年太少，照一般 App
  /// 什麼年都能選；同齡參考範圍沒涵蓋的年齡就不顯示)。
  static int maxBirthYear(int thisYear) => thisYear;

  final int? birthYear;
  final FitnessSex? sex;

  /// This year minus the birth year; null when not filled in.
  int? ageIn(int thisYear) => birthYear == null ? null : thisYear - birthYear!;

  FitnessProfile copyWith({Object? birthYear = _keep, Object? sex = _keep}) =>
      FitnessProfile(
        birthYear: identical(birthYear, _keep)
            ? this.birthYear
            : birthYear as int?,
        sex: identical(sex, _keep) ? this.sex : sex as FitnessSex?,
      );

  static const _keep = Object();

  @override
  bool operator ==(Object other) =>
      other is FitnessProfile &&
      other.birthYear == birthYear &&
      other.sex == sex;

  @override
  int get hashCode => Object.hash(birthYear, sex);
}

Future<FitnessProfile> loadFitnessProfile() async {
  final year = int.tryParse(
    await loadLocalValue(LocalSavableKey.profileBirthYear) ?? '',
  );
  return FitnessProfile(
    birthYear: year != null && year >= 1900 && year <= 2200 ? year : null,
    sex: FitnessSex.fromWire(await loadLocalValue(LocalSavableKey.profileSex)),
  );
}

Future<void> saveFitnessProfile(FitnessProfile p) async {
  await saveLocalValue(
    LocalSavableKey.profileBirthYear,
    p.birthYear?.toString() ?? '',
  );
  await saveLocalValue(LocalSavableKey.profileSex, p.sex?.wire ?? '');
}

/// One finished test.
class FitnessResult {
  const FitnessResult({
    required this.test,
    required this.value,
    required this.at,
    required this.foot,
    this.age,
    this.sex,
  });

  final FitnessTest test;

  /// Count, or seconds for the one-leg stand.
  final double value;
  final DateTime at;
  final MeasuredFoot foot;

  /// Age and sex when the result was taken; null if not filled in.
  final int? age;
  final FitnessSex? sex;

  Map<String, Object?> toJson() => {
    'test': test.wire,
    'value': value,
    'at': at.millisecondsSinceEpoch,
    'foot': foot.name,
    'age': age,
    'sex': sex?.wire,
  };

  static FitnessResult? tryFromJson(Object? j) {
    if (j is! Map) return null;
    final test = FitnessTest.fromWire(j['test']);
    final value = j['value'];
    final at = j['at'];
    if (test == null || value is! num || at is! int) return null;
    final age = j['age'];
    return FitnessResult(
      test: test,
      value: value.toDouble(),
      at: DateTime.fromMillisecondsSinceEpoch(at),
      foot: MeasuredFoot.fromWire(j['foot']),
      age: age is int ? age : null,
      sex: FitnessSex.fromWire(j['sex']),
    );
  }
}

/// How many results are kept.
const kFitnessResultsKept = 50;

/// [list] plus [result], newest last, trimmed to the latest
/// [kFitnessResultsKept].
List<FitnessResult> appendFitnessResult(
  List<FitnessResult> list,
  FitnessResult result,
) {
  final all = [...list, result];
  return all.length <= kFitnessResultsKept
      ? all
      : all.sublist(all.length - kFitnessResultsKept);
}

/// The newest result of [test], or null.
FitnessResult? latestFitnessResult(List<FitnessResult> list, FitnessTest test) {
  for (var i = list.length - 1; i >= 0; i--) {
    if (list[i].test == test) return list[i];
  }
  return null;
}

String encodeFitnessResults(List<FitnessResult> list) =>
    jsonEncode([for (final r in list) r.toJson()]);

List<FitnessResult> decodeFitnessResults(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final json = jsonDecode(raw);
    if (json is! List) return const [];
    return [for (final e in json) ?FitnessResult.tryFromJson(e)];
  } on FormatException {
    return const [];
  }
}

Future<List<FitnessResult>> loadFitnessResults() async =>
    decodeFitnessResults(await loadLocalValue(LocalSavableKey.fitnessResults));

Future<void> saveFitnessResults(List<FitnessResult> list) =>
    saveLocalValue(LocalSavableKey.fitnessResults, encodeFitnessResults(list));
