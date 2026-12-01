import 'dart:async';

import 'package:fake_async/fake_async.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/gait/weekly_summary_client.dart';

import 'helpers/gait_weeks.dart';

/// The Monday after week [week]: that week is over and the new one has no
/// finished day yet.
DateTime _mondayAfter(int week) =>
    gaitSundayOf(week).add(const Duration(days: 1));

void main() {
  group('buildWeeklySummary', () {
    test('nothing to say until a week has a grade', () {
      expect(buildWeeklySummary(gaitUsual(2), today: _mondayAfter(1)), isNull);
      expect(
        buildWeeklySummary(const <String, DailyGait>{}, today: _mondayAfter(1)),
        isNull,
      );
    });

    test(
      'the latest graded week, three status words, last week on a Monday',
      () {
        final s = buildWeeklySummary({
          ...gaitUsual(3),
          ...gaitWeek(3, steps: 3900),
        }, today: _mondayAfter(3))!;
        expect(s.weekStart, gaitDateKey(DateTime(2026, 11, 23)));
        expect(s.isCurrent, isFalse);
        expect(s.steps, SummaryState.better);
        expect(s.rhythm, SummaryState.same);
        expect(s.balance, SummaryState.same);
        expect(s.wornDays, 5);
        expect(s.baselineWeeks, 3);
        expect(s.allSame, isFalse);
      },
    );

    test('this week once it has a grade, and it is the current one', () {
      // Wednesday of week 3: Monday, Tuesday and the weekend-less 3 days are
      // done, today is left out.
      final wednesday = DateTime(2026, 11, 25, 9);
      final s = buildWeeklySummary({
        ...gaitUsual(3),
        ...gaitWeek(3, days: 3, steps: 2100),
      }, today: wednesday);
      // Only two finished days this week: not graded yet, so last week's grade
      // is the latest, which is the one before this week.
      expect(s!.isCurrent, isFalse);
      expect(s.weekStart, gaitDateKey(DateTime(2026, 11, 16)));

      final thursday = DateTime(2026, 11, 26, 9);
      final t = buildWeeklySummary({
        ...gaitUsual(3),
        ...gaitWeek(3, days: 3, steps: 2100),
      }, today: thursday)!;
      expect(t.isCurrent, isTrue);
      expect(t.weekStart, gaitDateKey(DateTime(2026, 11, 23)));
      expect(t.steps, SummaryState.worse);
    });

    test('a graded week older than last week is not asked about', () {
      expect(
        buildWeeklySummary(
          gaitUsual(3),
          // Three weeks after the last worn one.
          today: gaitSundayOf(5),
        ),
        isNull,
      );
    });

    test('one sole: balance says so', () {
      final s = buildWeeklySummary({
        for (var w = 0; w < 4; w++) ...gaitWeek(w, twoSoles: false),
      }, today: _mondayAfter(3));
      // Without the left-right figure only three metrics remain, which is
      // still enough for a grade.
      expect(s, isNotNull);
      expect(s!.balance, SummaryState.oneFoot);
      expect(s.toBody()['balance'], 'one_foot');
    });

    test('all three the same as usual', () {
      final s = buildWeeklySummary(gaitUsual(4), today: _mondayAfter(3))!;
      expect(s.allSame, isTrue);
    });
  });

  group('the request body', () {
    test(
      'only the fields the server takes: no name, no account, no raw data',
      () {
        final s = buildWeeklySummary({
          ...gaitUsual(3),
          ...gaitWeek(3, steps: 3900),
        }, today: _mondayAfter(3))!;
        final body = s.toBody();
        expect(body.keys.toSet(), {
          'week',
          'is_current',
          'wear_days',
          'baseline_weeks',
          'steps',
          'rhythm',
          'balance',
          'metrics',
        });
        expect(body['steps'], 'better');
        final metrics = (body['metrics']! as List).cast<Map<String, Object?>>();
        expect(metrics.map((m) => m['key']), [
          'daily_steps',
          'cadence',
          'walking_min',
          'stride_cv_pct',
          'symmetry_pct',
          'double_support_pct',
        ]);
        final steps = metrics.first;
        expect(steps['week'], 3900);
        expect(steps['usual'], 3000);
        // Ratios go as percent, one decimal.
        final sym = metrics.firstWhere((m) => m['key'] == 'symmetry_pct');
        expect(sym['week'], isA<double>());
        expect(sym['week']! as double, closeTo(95, 0.6));
        // Every key value is a number, a bool or a short fixed word.
        for (final v in body.values) {
          expect(v is num || v is bool || v is String || v is List, isTrue);
        }
      },
    );

    test('a state and its figures agree (what the server checks)', () {
      for (final steps in [2100, 3000, 3900]) {
        final s = buildWeeklySummary({
          ...gaitUsual(3),
          ...gaitWeek(3, steps: steps),
        }, today: _mondayAfter(3))!;
        final m = s.metrics['daily_steps']!;
        switch (s.steps) {
          case SummaryState.better:
            expect(m.week! > m.usual!, isTrue);
          case SummaryState.worse:
            expect(m.week! < m.usual!, isTrue);
          default:
            break;
        }
      }
    });
  });

  group('the cache', () {
    test('round trips a written sentence and a refusal', () {
      const written = WeeklyCache(
        week: '2026-11-23',
        refused: false,
        headline: '這週走得比平常多。',
        lines: ['a', 'b', 'c'],
      );
      final back = WeeklyCache.tryDecode(written.encode())!;
      expect(back.week, '2026-11-23');
      expect(back.refused, isFalse);
      expect(back.headline, '這週走得比平常多。');
      expect(back.lines, ['a', 'b', 'c']);
      final refused = WeeklyCache.tryDecode(
        const WeeklyCache(week: '2026-11-23', refused: true).encode(),
      )!;
      expect(refused.refused, isTrue);
      expect(refused.headline, isNull);
    });

    test('anything else decodes to nothing', () {
      expect(WeeklyCache.tryDecode(null), isNull);
      expect(WeeklyCache.tryDecode('nope'), isNull);
      expect(WeeklyCache.tryDecode('[]'), isNull);
      expect(
        WeeklyCache.tryDecode('{"week":"x","refused":false,"lines":[]}'),
        isNull,
      );
      expect(
        WeeklyCache.tryDecode(
          '{"week":"x","refused":false,"headline":"h","lines":["a"]}',
        ),
        isNull,
      );
    });
  });

  group('parseWeeklyResponse', () {
    test('a sentence and three lines is written', () {
      final r = parseWeeklyResponse({
        'fallback': false,
        'headline': ' 這週走得比平常多。 ',
        'lines': ['一', '二', '三'],
      });
      expect(r, isA<WeeklyAiWritten>());
      expect((r as WeeklyAiWritten).headline, '這週走得比平常多。');
      expect(r.lines, ['一', '二', '三']);
    });

    test('a fallback, or anything off-shape, is refused', () {
      for (final data in <Object?>[
        {'fallback': true, 'reason': 'blocked'},
        null,
        'x',
        {
          'fallback': false,
          'headline': '',
          'lines': ['一', '二', '三'],
        },
        {
          'fallback': false,
          'headline': 'h',
          'lines': ['一', '二'],
        },
        {
          'fallback': false,
          'headline': 'h',
          'lines': ['一', '二', 3],
        },
        {
          'fallback': false,
          'headline': 'h',
          'lines': ['一', '', '三'],
        },
        {
          'fallback': false,
          'headline': 'x' * 200,
          'lines': ['一', '二', '三'],
        },
        {
          'headline': 'h',
          'lines': ['一', '二', '三'],
        },
      ]) {
        expect(
          parseWeeklyResponse(data),
          isA<WeeklyAiRefused>(),
          reason: '$data',
        );
      }
    });
  });

  group('SupabaseWeeklySummaryClient', () {
    final summary = buildWeeklySummary({
      ...gaitUsual(3),
      ...gaitWeek(3, steps: 3900),
    }, today: _mondayAfter(3))!;

    test('sends the body and reads the answer', () async {
      Map<String, Object?>? sent;
      final client = SupabaseWeeklySummaryClient(
        invoke: (body) async {
          sent = body;
          return {
            'fallback': false,
            'headline': '好',
            'lines': ['一', '二', '三'],
          };
        },
      );
      expect(await client.summarize(summary), isA<WeeklyAiWritten>());
      expect(sent, summary.toBody());
    });

    test('an error is unreachable, not refused', () async {
      final client = SupabaseWeeklySummaryClient(
        invoke: (_) async => throw StateError('offline'),
      );
      expect(await client.summarize(summary), isA<WeeklyAiUnreachable>());
    });

    test('too slow is unreachable', () {
      fakeAsync((async) {
        final never = Completer<Object?>();
        final client = SupabaseWeeklySummaryClient(invoke: (_) => never.future);
        WeeklyAiResult? result;
        client.summarize(summary).then((v) => result = v);
        async.elapse(weeklySummaryTimeout + const Duration(seconds: 1));
        expect(result, isA<WeeklyAiUnreachable>());
      });
    });
  });
}
