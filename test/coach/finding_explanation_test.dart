import 'dart:io';

import 'package:easy_localization_loader/easy_localization_loader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/weakness_detector.dart';
import 'package:silversole/core/gait/mobility_grade.dart';

import 'coach_test_support.dart';

List<String> _fields(String line) {
  final out = <String>[];
  final b = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        b.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      out.add(b.toString());
      b.clear();
    } else {
      b.write(c);
    }
  }
  out.add(b.toString());
  return out;
}

final _csv = {
  for (final l in File('assets/translations/strings.csv').readAsLinesSync())
    if (l.contains(',')) _fields(l).first: _fields(l),
};

/// The sentence as the app prints it: [zh] picks the Chinese column.
String say(FindingExplanation e, {bool zh = true}) {
  String fill(String key) {
    var s = _csv[key]![zh ? 2 : 1];
    e.args.forEach((k, v) => s = s.replaceAll('{$k}', v));
    return s;
  }

  return fill(e.translationKey) + (e.weeksKey == null ? '' : fill(e.weeksKey!));
}

FocusFinding weekly(
  MobilityMetric m,
  double value,
  double baseline, {
  int weeksLow = 1,
}) => FocusFinding(
  area: FocusArea.forMetric(m),
  metric: m,
  score: -1,
  grade: MobilityGrade.d,
  value: value,
  baseline: baseline,
  weeksLow: weeksLow,
);

void main() {
  group('one sentence for every kind of finding', () {
    test('stride variation: one-decimal percent and the gap in points', () {
      final e = explainFinding(
        weekly(MobilityMetric.strideVariation, 0.031, 0.024, weeksLow: 2),
      )!;
      expect(say(e), '主要依據：每步時間差異 3.1%，平常 2.4%，多了 0.7 個百分點，已經 2 週');
      expect(
        say(e, zh: false),
        'Main basis: step timing variation 3.1% (usually 2.4%); '
        '0.7 points higher for 2 weeks in a row now',
      );
    });

    test('daily steps: thousands separators and tenths of the usual', () {
      final e = explainFinding(weekly(MobilityMetric.dailySteps, 2850, 3600))!;
      expect(say(e), '主要依據：每天平均 2,850 步，平常 3,600 步，少了約 2 成');
      expect(
        say(e, zh: false),
        'Main basis: 2,850 steps a day on average (usually 3,600); '
        'about 20% fewer',
      );
    });

    test('daily steps: a small gap is worded in steps', () {
      final e = explainFinding(weekly(MobilityMetric.dailySteps, 3500, 3600))!;
      expect(say(e), '主要依據：每天平均 3,500 步，平常 3,600 步，少了 100 步');
    });

    test('cadence is whole steps a minute', () {
      final e = explainFinding(
        weekly(MobilityMetric.cadence, 95.6, 104.2, weeksLow: 3),
      )!;
      expect(say(e), '主要依據：步頻每分鐘 96 步，平常 104 步，少了 8 步，已經 3 週');
    });

    test('left-right balance is a whole percent', () {
      final e = explainFinding(weekly(MobilityMetric.symmetry, 0.917, 0.962))!;
      expect(say(e), '主要依據：左右平衡 92%，平常 96%，少了 4 個百分點');
    });

    test('both-feet time is one-decimal percent', () {
      final e = explainFinding(
        weekly(MobilityMetric.doubleSupport, 0.312, 0.28),
      )!;
      expect(say(e), '主要依據：雙腳同時著地 31.2%，平常 28.0%，多了 3.2 個百分點');
    });

    test('the gap is worked out from the shown figures', () {
      // 3.14 and 2.36 show as 3.1 and 2.4; the gap must read 0.7, not 0.8.
      final e = explainFinding(
        weekly(MobilityMetric.strideVariation, 0.0314, 0.0236),
      )!;
      expect(e.args['value'], '3.1');
      expect(e.args['baseline'], '2.4');
      expect(e.args['diff'], '0.7');
    });

    test('foot check: its day and the heel share', () {
      final today = DateTime(2026, 11, 29);
      final e = explainFinding(
        const FocusFinding(area: FocusArea.rearfootHeavy),
        footCheck: footCheck(0.36, today, daysAgo: 2),
      )!;
      expect(say(e), '主要依據：11/27 足壓檢測腳跟受力 64%');
      expect(
        say(e, zh: false),
        'Main basis: heel load 64% in the 11/27 foot pressure check',
      );
    });

    test('every FocusArea has a sentence', () {
      final today = DateTime(2026, 11, 29);
      final byArea = {
        FocusArea.walkMore: weekly(MobilityMetric.dailySteps, 2850, 3600),
        FocusArea.rhythm: weekly(MobilityMetric.cadence, 90, 100),
        FocusArea.leftRight: weekly(MobilityMetric.symmetry, 0.9, 0.95),
        FocusArea.steadiness: weekly(MobilityMetric.doubleSupport, 0.3, 0.26),
        FocusArea.rearfootHeavy: const FocusFinding(
          area: FocusArea.rearfootHeavy,
        ),
      };
      expect(byArea.keys.toSet(), FocusArea.values.toSet());
      for (final entry in byArea.entries) {
        final e = explainFinding(entry.value, footCheck: footCheck(0.3, today));
        expect(e, isNotNull, reason: entry.key.name);
        expect(say(e!), startsWith('主要依據：'), reason: entry.key.name);
        expect(say(e), isNot(contains('{')), reason: entry.key.name);
      }
    });
  });

  group('weeks in a row', () {
    test('one week adds nothing', () {
      final e = explainFinding(weekly(MobilityMetric.symmetry, 0.9, 0.95))!;
      expect(e.weeksKey, isNull);
      expect(say(e), isNot(contains('已經')));
    });

    test('two weeks or more adds the tail', () {
      final e = explainFinding(
        weekly(MobilityMetric.symmetry, 0.9, 0.95, weeksLow: 4),
      )!;
      expect(say(e), endsWith('，已經 4 週'));
    });
  });

  group('missing data', () {
    test('a weekly finding without its value or usual has no basis', () {
      expect(
        explainFinding(
          const FocusFinding(
            area: FocusArea.leftRight,
            metric: MobilityMetric.symmetry,
            baseline: 0.9,
          ),
        ),
        isNull,
      );
      expect(
        explainFinding(
          const FocusFinding(
            area: FocusArea.leftRight,
            metric: MobilityMetric.symmetry,
            value: 0.9,
          ),
        ),
        isNull,
      );
      expect(
        explainFinding(const FocusFinding(area: FocusArea.leftRight)),
        isNull,
      );
    });

    test('non-finite numbers and a zero usual step count have no basis', () {
      expect(
        explainFinding(weekly(MobilityMetric.cadence, double.nan, 100)),
        isNull,
      );
      expect(explainFinding(weekly(MobilityMetric.dailySteps, 100, 0)), isNull);
    });

    test('the foot check needs a record with a forefoot share', () {
      const finding = FocusFinding(area: FocusArea.rearfootHeavy);
      final today = DateTime(2026, 11, 29);
      expect(explainFinding(finding), isNull);
      expect(
        explainFinding(finding, footCheck: footCheck(null, today)),
        isNull,
      );
    });

    test('a measure that moved the other way is worded as it moved', () {
      final e = explainFinding(
        weekly(MobilityMetric.strideVariation, 0.02, 0.03),
      )!;
      expect(say(e), contains('少了 1.0 個百分點'));
    });

    test('no change at all uses the worse direction, at least one step', () {
      final e = explainFinding(weekly(MobilityMetric.cadence, 100, 100))!;
      expect(say(e), endsWith('少了 1 步'));
    });
  });

  test('the detector hands the value and the usual to the finding', () {
    final w = WeekMobility(
      weekStart: monday(1),
      wornDays: 5,
      values: const {},
      metrics: {
        MobilityMetric.symmetry: const MetricScore(
          metric: MobilityMetric.symmetry,
          value: 0.9,
          baseline: 0.95,
          score: -1.2,
          grade: MobilityGrade.d,
        ),
      },
      score: -1.2,
      grade: MobilityGrade.d,
    );
    final found = detectWeaknesses(
      weeks: [w],
      footCheck: null,
      today: DateTime(2026, 11, 29),
    );
    expect(found.single.value, 0.9);
    expect(found.single.baseline, 0.95);
    expect(say(explainFinding(found.single)!), contains('左右平衡 90%，平常 95%'));
  });

  test('the in-app CSV reader sees three columns in every new row', () {
    // The loader the app uses does not understand quoted commas: a comma in
    // the English text would push the Chinese text out of its column.
    final parsed = CSVParser(
      File('assets/translations/strings.csv').readAsStringSync(),
    );
    final bad = [
      for (final r in parsed.lines.skip(1))
        if (r.length != 3 && r.first != 'update_test') r.first,
    ];
    expect(bad, isEmpty);
  });

  test('formatSteps puts a comma every three digits', () {
    expect(formatSteps(0), '0');
    expect(formatSteps(999), '999');
    expect(formatSteps(1000), '1,000');
    expect(formatSteps(2849.6), '2,850');
    expect(formatSteps(1234567), '1,234,567');
  });

  test('the new strings have both languages and no health-claim words', () {
    const bad = [
      '異常', '風險', '治療', '診斷', '處方', '退化', '預防', '復健', //
      'abnormal', 'risk', 'treat', 'diagnos', 'prescri', 'degenerat',
      'prevent', 'rehab',
    ];
    final keys = _csv.keys.where(
      (k) =>
          k.startsWith('explain_') ||
          k.startsWith('focus_coach_') ||
          k.startsWith('focus_game_') ||
          k.startsWith('fit_norm_basis') ||
          k.startsWith('fit_norm_src_') ||
          k.startsWith('fit_norm_sex_'),
    );
    expect(keys.length, greaterThan(25));
    for (final k in keys) {
      final r = _csv[k]!;
      expect(r, hasLength(3), reason: k);
      for (final text in r.skip(1)) {
        expect(text.trim(), isNotEmpty, reason: k);
        for (final w in bad) {
          expect(text.toLowerCase(), isNot(contains(w)), reason: '$k: $w');
        }
      }
    }
  });
}
