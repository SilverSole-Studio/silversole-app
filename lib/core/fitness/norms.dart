import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:silversole/core/fitness/fitness_types.dart';

/// Where the norms live. Shipped empty; the numbers are filled in from
/// checked sources, each entry carrying its own `source` and `level`.
const kFitnessNormsAsset = 'assets/norms/fitness_norms.json';

final _citation = RegExp(
  r'\.\s+([A-Z][A-Za-z]+(?: [A-Z][A-Za-z]+)*)\s+(\d{4});',
);

/// One age-sex group of one test.
///
/// ```json
/// {"test":"chair_stand","sex":"female","ageMin":65,"ageMax":69,
///  "p10":0,"p30":0,"p50":0,"p70":0,"p90":0,
///  "unit":"count","source":"出處文字","level":"【原文】"}
/// ```
class FitnessNorm {
  const FitnessNorm({
    required this.test,
    required this.sex,
    required this.ageMin,
    required this.ageMax,
    required this.p10,
    required this.p30,
    required this.p50,
    required this.p70,
    required this.p90,
    required this.unit,
    required this.source,
    required this.level,
  });

  final FitnessTest test;
  final FitnessSex sex;
  final int ageMin;
  final int ageMax;
  final double p10;
  final double p30;
  final double p50;
  final double p70;
  final double p90;
  final String unit;
  final String source;
  final String level;

  bool covers(int age) => age >= ageMin && age <= ageMax;

  /// The short "journal year" of [source] ("Healthcare 2024"), read from the
  /// text that follows the author list; null when the source has none.
  String? get citation {
    final m = _citation.firstMatch(source);
    return m == null ? null : '${m[1]} ${m[2]}';
  }

  /// A group study of Chiayi county residents, by the text the source gives.
  bool get isChiayi => source.contains('嘉義');

  /// Null when the entry is not usable (unknown test or sex, missing number).
  static FitnessNorm? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final test = FitnessTest.fromWire(json['test']);
    final sex = FitnessSex.fromWire(json['sex']);
    final ageMin = json['ageMin'];
    final ageMax = json['ageMax'];
    double? n(String k) {
      final v = json[k];
      return v is num ? v.toDouble() : null;
    }

    final p10 = n('p10');
    final p30 = n('p30');
    final p50 = n('p50');
    final p70 = n('p70');
    final p90 = n('p90');
    if (test == null ||
        sex == null ||
        sex == FitnessSex.undisclosed ||
        ageMin is! int ||
        ageMax is! int ||
        ageMax < ageMin ||
        p10 == null ||
        p30 == null ||
        p50 == null ||
        p70 == null ||
        p90 == null) {
      return null;
    }
    return FitnessNorm(
      test: test,
      sex: sex,
      ageMin: ageMin,
      ageMax: ageMax,
      p10: p10,
      p30: p30,
      p50: p50,
      p70: p70,
      p90: p90,
      unit: (json['unit'] as String?) ?? '',
      source: (json['source'] as String?) ?? '',
      level: (json['level'] as String?) ?? '',
    );
  }
}

/// 偏低 below p30, 一般 from p30 to p70 (both ends included), 偏高 above p70.
enum NormBand { low, typical, high }

/// What to say about a result against the norms.
enum NormStatus {
  /// Compared: see [NormLookup.band].
  compared,

  /// Birth year or sex not filled in.
  needProfile,

  /// Sex "不想說": not compared.
  skipped,

  /// No group for this age / sex (or no data yet).
  noNorm,

  /// This test has no norm in this version: own records only.
  selfOnly,
}

class NormLookup {
  const NormLookup(this.status, {this.band, this.norm});

  final NormStatus status;
  final NormBand? band;
  final FitnessNorm? norm;
}

class FitnessNorms {
  const FitnessNorms(this.entries);

  static const empty = FitnessNorms([]);

  final List<FitnessNorm> entries;

  /// Bad entries are skipped; text that is not a JSON list gives no norms.
  factory FitnessNorms.parse(String? raw) {
    if (raw == null) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! List) return empty;
      return FitnessNorms([for (final e in json) ?FitnessNorm.tryFromJson(e)]);
    } on FormatException {
      return empty;
    }
  }

  /// The group for [test], [sex] and [age]; the narrowest age range wins if
  /// groups overlap. Null when there is none.
  FitnessNorm? find(FitnessTest test, FitnessSex sex, int age) {
    FitnessNorm? best;
    for (final n in entries) {
      if (n.test != test || n.sex != sex || !n.covers(age)) continue;
      if (best == null || n.ageMax - n.ageMin < best.ageMax - best.ageMin) {
        best = n;
      }
    }
    return best;
  }

  /// [age] is this year minus the birth year; null when not filled in.
  NormLookup lookup({
    required FitnessTest test,
    required double value,
    required int? age,
    required FitnessSex? sex,
  }) {
    if (!test.hasNorms) return const NormLookup(NormStatus.selfOnly);
    if (sex == FitnessSex.undisclosed) {
      return const NormLookup(NormStatus.skipped);
    }
    if (age == null || sex == null) {
      return const NormLookup(NormStatus.needProfile);
    }
    final norm = find(test, sex, age);
    if (norm == null) return const NormLookup(NormStatus.noNorm);
    final band = value < norm.p30
        ? NormBand.low
        : value > norm.p70
        ? NormBand.high
        : NormBand.typical;
    return NormLookup(NormStatus.compared, band: band, norm: norm);
  }
}

/// Reads the bundled norms; a missing or broken file gives none.
Future<FitnessNorms> loadFitnessNorms() async {
  try {
    return FitnessNorms.parse(await rootBundle.loadString(kFitnessNormsAsset));
  } on Exception {
    return FitnessNorms.empty;
  }
}
