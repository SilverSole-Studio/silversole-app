import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/ask/qa_bank.dart';

QaBank _bank() =>
    QaBank.fromJsonString(File('assets/ask/qa_bank.json').readAsStringSync());

void main() {
  group('parsing', () {
    test('the bundled bank parses and every item has a known category', () {
      final b = _bank();
      expect(b.items, isNotEmpty);
      expect(b.categories, isNotEmpty);
      final ids = b.categories.map((c) => c.id).toSet();
      for (final i in b.items) {
        expect(ids, contains(i.category), reason: i.code);
        expect(i.question, isNotEmpty);
        expect(i.answer, isNotEmpty);
        expect(i.source, isNotEmpty, reason: '${i.code} needs a source');
      }
      expect(b.items.map((i) => i.code).toSet().length, b.items.length);
      expect(b.medicalKeywords, isNotEmpty);
      expect(b.medicalReply, contains('醫療專業人員'));
    });

    test('missing optional fields fall back to empty', () {
      final b = QaBank.fromJsonString(
        '{"items":[{"code":"X","question":"q","answer":"a"}]}',
      );
      expect(b.items.single.aliases, isEmpty);
      expect(b.items.single.url, isEmpty);
      expect(b.categories, isEmpty);
      expect(b.isMedical('藥'), isFalse);
    });
  });

  group('search', () {
    final b = _bank();

    test('empty query lists everything, a category narrows it', () {
      expect(b.search('').items.length, b.items.length);
      expect(b.search('').medical, isFalse);
      final app = b.search('', category: 'app');
      expect(app.items.every((i) => i.category == 'app'), isTrue);
      expect(app.items, isNotEmpty);
    });

    test('matches the question, an alias and a keyword', () {
      expect(b.search('跌倒').items.map((i) => i.code), contains('K5'));
      expect(b.search('臥床').items.map((i) => i.code), contains('K6'));
      expect(b.search('我媽媽整天不想動').items.map((i) => i.code), contains('K4'));
      expect(b.search('走路 ').items.map((i) => i.code), contains('K1'));
    });

    test('best match comes first', () {
      expect(b.search('肌力活動').items.first.code, 'K3');
    });

    test('nothing related gives an empty list, not a guess', () {
      final r = b.search('天氣');
      expect(r.items, isEmpty);
      expect(r.medical, isFalse);
    });

    test('a single character does not match through keyword fragments', () {
      expect(b.search('坐車去玩').items.map((i) => i.code), isNot(contains('K4')));
    });
  });

  group('medical routing', () {
    final b = _bank();

    test('every keyword of the old rule triggers the hand-over', () {
      for (final k in [
        '藥', '病', '症', '診斷', '治療', '失智', '中風', '帕金森', '巴金森',
        '骨質', '骨折', '開刀', '手術', '復健', '哪一科', '掛號', '檢查報告',
        '血壓', '血糖',
      ]) {
        expect(b.search('長輩$k怎麼辦').medical, isTrue, reason: k);
      }
    });

    test('ordinary walking questions do not trigger it', () {
      for (final q in ['怎麼練平衡', '一週要走多久', '週報怎麼算', '跌倒']) {
        expect(b.search(q).medical, isFalse, reason: q);
      }
    });

    test('medical wording is flagged even when no item matches', () {
      final r = b.search('吃什麼藥');
      expect(r.medical, isTrue);
      expect(r.items, isEmpty);
    });

    test('flag holds inside a category too', () {
      expect(b.search('中風', category: 'move').medical, isTrue);
    });
  });
}
