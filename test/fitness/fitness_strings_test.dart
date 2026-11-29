import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Splits one CSV line into its fields (quotes and doubled quotes handled).
List<String> fields(String line) {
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

void main() {
  final rows = File(
    'assets/translations/strings.csv',
  ).readAsLinesSync().where((l) => l.startsWith('fit_')).map(fields).toList();

  test('every fit_ string has a key, English and Chinese', () {
    expect(rows, isNotEmpty);
    for (final r in rows) {
      expect(r, hasLength(3), reason: r.first);
      expect(r[1].trim(), isNotEmpty, reason: '${r.first} en');
      expect(r[2].trim(), isNotEmpty, reason: '${r.first} zh_TW');
    }
    final keys = rows.map((r) => r.first).toList();
    expect(keys.toSet(), hasLength(keys.length), reason: 'duplicate key');
  });

  test('no health-claim words in the fitness strings', () {
    const zh = ['異常', '風險', '治療', '診斷', '處方', '退化', '預防'];
    const en = [
      'abnormal',
      'risk',
      'treat',
      'diagnos',
      'prescri',
      'degenerat',
      'declin',
      'prevent',
    ];
    for (final r in rows) {
      for (final w in zh) {
        expect(r[2].contains(w), isFalse, reason: '${r.first} has $w');
      }
      for (final w in en) {
        expect(
          r[1].toLowerCase().contains(w),
          isFalse,
          reason: '${r.first} has $w',
        );
      }
    }
  });

  test('the safety reminder and the march note are there', () {
    String zh(String k) => rows.firstWhere((r) => r.first == k)[2];
    expect(zh('fit_safety'), '旁邊放一張穩固的椅子或靠近牆，可以隨時扶。覺得頭暈、不舒服就停。');
    expect(zh('fit_march_note'), '鞋墊只數踩地次數，量不到抬膝高度。');
    expect(zh('fit_march_norm_note'), '常模是抬膝到規定高度才算一次；鞋墊只數踩地次數，數字可能比實際偏多。');
    expect(zh('fit_norm_self_only'), '這項目前只跟自己比');
  });
}
