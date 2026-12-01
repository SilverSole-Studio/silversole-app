import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/training_map.dart';
import 'package:silversole/core/missions/mission_catalog.dart';

void main() {
  test('every area has games, all of them real mission games', () {
    for (final area in FocusArea.values) {
      final games = gamesFor(area);
      expect(games, isNotEmpty, reason: '$area');
      expect(games.toSet(), hasLength(games.length), reason: '$area repeats');
      for (final id in games) {
        expect(MissionCatalog.gameIds, contains(id), reason: '$area $id');
      }
    }
  });

  test('the pairing is the agreed one', () {
    expect(trainingMap, {
      FocusArea.walkMore: ['walkgroup'],
      FocusArea.rhythm: ['rhythm', 'bike'],
      FocusArea.leftRight: ['canoe', 'fish', 'ski'],
      FocusArea.steadiness: ['ski', 'canoe', 'hop'],
      FocusArea.rearfootHeavy: ['hop', 'walkgroup'],
    });
  });

  test('the strings are there, in both languages, without health words', () {
    final rows = <String, List<String>>{};
    for (final line in File(
      'assets/translations/strings.csv',
    ).readAsLinesSync()) {
      final parts = line.split(',');
      if (parts.length == 3) rows[parts[0]] = parts;
    }
    const banned = ['治療', '診斷', '處方', '復健', '風險', '預防', '退化'];
    for (final area in FocusArea.values) {
      final row = rows[area.translationKey];
      expect(row, isNotNull, reason: area.translationKey);
      expect(row![1], isNotEmpty);
      expect(row[2], isNotEmpty);
      for (final word in banned) {
        expect(row[2], isNot(contains(word)), reason: area.translationKey);
      }
    }
  });
}
