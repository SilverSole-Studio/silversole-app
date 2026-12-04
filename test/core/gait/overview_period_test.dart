import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/demo_gait_history.dart';
import 'package:silversole/core/gait/overview_period.dart';

void main() {
  final today = DateTime(2026, 12, 3);
  final demo = demoGaitHistory(today);

  test('the demo covers a whole year', () {
    expect(demo.containsKey(gaitDateKey(today)), isTrue);
    expect(
      demo.containsKey(gaitDateKey(today.subtract(const Duration(days: 364)))),
      isTrue,
    );
  });

  test('bar counts per range', () {
    int bars(OverviewRange r) =>
        overviewSummary(demo, today: today, range: r).bars.length;
    expect(bars(OverviewRange.week), 7);
    expect(bars(OverviewRange.month), 30);
    expect(bars(OverviewRange.quarter), 13);
    expect(bars(OverviewRange.year), 12);
  });

  test('week: average over worn days, compared with the week before', () {
    final s = overviewSummary(demo, today: today, range: OverviewRange.week);
    expect(s.wornDays, 6);
    expect(s.avgSteps, isNotNull);
    expect(s.prevAvgSteps, isNotNull);
    expect(s.stepsChangePct, isNotNull);
    expect(s.bars.last.label, '四'); // 2026-12-03 is a Thursday
    expect(s.metrics, hasLength(4));
  });

  test('year: the current month is the last bar and labeled', () {
    final s = overviewSummary(demo, today: today, range: OverviewRange.year);
    expect(s.bars.last.start, DateTime(2026, 12));
    expect(s.bars.last.label, '12月');
    // No year before in the demo: nothing to compare with.
    expect(s.stepsChangePct, isNull);
  });

  test('no days: no average, empty bars, no metrics', () {
    final s = overviewSummary(
      const {},
      today: today,
      range: OverviewRange.month,
    );
    expect(s.avgSteps, isNull);
    expect(s.bars.every((b) => b.steps == null), isTrue);
    expect(s.metrics, isEmpty);
  });
}
