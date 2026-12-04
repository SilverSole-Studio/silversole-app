import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/park/park_log.dart';

final _today = DateTime(2026, 12, 2);

Map<String, Object?> payload({
  String date = '2026-12-02',
  Object? chair = 12,
  Object? left = 8.4,
  Object? right = 10,
}) => {
  'date': date,
  'chairStands': chair,
  'oneLeg': {'left': left, 'right': right},
  'source': 'sole',
};

void main() {
  group('ParkRecord.tryParse', () {
    test('reads what the game sends', () {
      final r = ParkRecord.tryParse(payload())!;
      expect(r.date, '2026-12-02');
      expect(r.chairStands, 12);
      expect(r.oneLegLeft, 8.4);
      expect(r.oneLegRight, 10.0);
    });

    test('null means not measured; all null is nothing', () {
      final r = ParkRecord.tryParse(payload(chair: null, left: null))!;
      expect(r.chairStands, isNull);
      expect(r.oneLegLeft, isNull);
      expect(r.oneLegRight, 10.0);
      expect(
        ParkRecord.tryParse(payload(chair: null, left: null, right: null)),
        isNull,
      );
      expect(
        ParkRecord.tryParse({'date': '2026-12-02', 'chairStands': null}),
        isNull,
      );
    });

    test('a bad number is dropped, the good ones stay', () {
      final r = ParkRecord.tryParse(payload(chair: -3, left: 31, right: 'x'));
      expect(r, isNull);
      final r2 = ParkRecord.tryParse(payload(chair: 101, left: -1, right: 30))!;
      expect(r2.chairStands, isNull);
      expect(r2.oneLegLeft, isNull);
      expect(r2.oneLegRight, 30.0);
      final r3 = ParkRecord.tryParse(payload(chair: 12.5, left: double.nan))!;
      expect(r3.chairStands, isNull);
      expect(r3.oneLegLeft, isNull);
      expect(r3.oneLegRight, 10.0);
      final r4 = ParkRecord.tryParse(
        payload(chair: '12', right: null, left: null),
      );
      expect(r4, isNull);
    });

    test('wrong shapes and bad dates are dropped without throwing', () {
      expect(ParkRecord.tryParse(null), isNull);
      expect(ParkRecord.tryParse('park'), isNull);
      expect(ParkRecord.tryParse([1, 2]), isNull);
      expect(ParkRecord.tryParse({'chairStands': 5}), isNull);
      expect(ParkRecord.tryParse(payload(date: '2026-13-40')), isNull);
      expect(ParkRecord.tryParse(payload(date: '2026-2-3')), isNull);
      expect(ParkRecord.tryParse(payload(date: '20261202')), isNull);
      expect(
        ParkRecord.tryParse({
          'date': '2026-12-02',
          'chairStands': 5,
          'oneLeg': 'x',
        })!.chairStands,
        5,
      );
    });
  });

  group('ParkLog', () {
    test('one record per day; the newest measured value wins, unmeasured '
        'fields stay', () {
      var log = const ParkLog();
      log = log.add(
        ParkRecord.tryParse(payload(chair: 10, left: 7, right: 9))!,
        today: _today,
      );
      log = log.add(
        ParkRecord.tryParse(payload(chair: 14, left: null, right: null))!,
        today: _today,
      );
      expect(log.records, hasLength(1));
      final r = log.records.single;
      expect(r.chairStands, 14);
      expect(r.oneLegLeft, 7.0);
      expect(r.oneLegRight, 9.0);
    });

    test('keeps 90 days and ignores a day from the future', () {
      var log = const ParkLog();
      for (final d in ['2026-09-02', '2026-09-03', '2026-12-02']) {
        log = log.add(ParkRecord(date: d, chairStands: 5), today: _today);
      }
      // 90 days counting today go back to 2026-09-04.
      expect(log.byDate.keys, ['2026-12-02']);
      log = log.add(
        const ParkRecord(date: '2026-09-04', chairStands: 6),
        today: _today,
      );
      expect(log.byDate.keys.toSet(), {'2026-09-04', '2026-12-02'});
      log = log.add(
        const ParkRecord(date: '2027-03-01', chairStands: 6),
        today: _today,
      );
      expect(log.byDate.keys.toSet(), {'2026-09-04', '2026-12-02'});
    });

    test('encode and decode round-trip; garbage decodes to empty or skips', () {
      var log = const ParkLog();
      log = log.add(ParkRecord.tryParse(payload())!, today: _today);
      log = log.add(
        const ParkRecord(date: '2026-12-01', chairStands: 9),
        today: _today,
      );
      final back = ParkLog.decode(log.encode(), today: _today);
      expect(back.records, log.records);

      expect(ParkLog.decode(null, today: _today).isEmpty, isTrue);
      expect(ParkLog.decode('{oops', today: _today).isEmpty, isTrue);
      expect(ParkLog.decode('{"a":1}', today: _today).isEmpty, isTrue);
      final mixed = jsonEncode([
        'x',
        {'date': 5},
        {'date': '2026-12-02', 'chairStands': -4},
        {'date': '2026-12-01', 'chairStands': 9},
      ]);
      expect(ParkLog.decode(mixed, today: _today).records.map((r) => r.date), [
        '2026-12-01',
      ]);
    });
  });

  group('ParkSummary', () {
    ParkLog logOf(List<ParkRecord> rs) =>
        rs.fold(const ParkLog(), (l, r) => l.add(r, today: _today));

    test('empty log is empty', () {
      expect(ParkSummary.of(const ParkLog(), today: _today).isEmpty, isTrue);
    });

    test('latest values, and a gain line only when it went up', () {
      final up = ParkSummary.of(
        logOf(const [
          ParkRecord(date: '2026-11-30', chairStands: 10),
          ParkRecord(date: '2026-12-02', chairStands: 13, oneLegLeft: 8.4),
        ]),
        today: _today,
      );
      expect(up.chairStands, 13);
      expect(up.chairGain, 3);
      expect(up.oneLegLeft, 8.4);
      expect(up.oneLegRight, isNull);
      expect(up.trend, [10, 13]);

      final down = ParkSummary.of(
        logOf(const [
          ParkRecord(date: '2026-11-30', chairStands: 13),
          ParkRecord(date: '2026-12-02', chairStands: 10),
        ]),
        today: _today,
      );
      expect(down.chairGain, isNull);

      final same = ParkSummary.of(
        logOf(const [
          ParkRecord(date: '2026-11-30', chairStands: 10),
          ParkRecord(date: '2026-12-02', chairStands: 10),
        ]),
        today: _today,
      );
      expect(same.chairGain, isNull);
    });

    test('the one-leg numbers come from the newest day that has each foot, '
        'and the trend covers 30 days', () {
      final s = ParkSummary.of(
        logOf(const [
          ParkRecord(date: '2026-10-20', chairStands: 4),
          ParkRecord(
            date: '2026-11-20',
            chairStands: 8,
            oneLegLeft: 5,
            oneLegRight: 6,
          ),
          ParkRecord(date: '2026-12-02', oneLegRight: 9),
        ]),
        today: _today,
      );
      expect(s.oneLegLeft, 5.0);
      expect(s.oneLegRight, 9.0);
      expect(s.chairStands, 8);
      expect(s.chairGain, 4);
      expect(s.trend, [8]);
      expect(s.latestDate, '2026-12-02');
    });
  });
}
