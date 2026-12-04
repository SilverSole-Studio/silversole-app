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
}
