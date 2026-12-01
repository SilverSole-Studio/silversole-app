import 'dart:async';

import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/gait/weekly_summary_client.dart';

/// A [WeeklySummaryClient] that remembers what it was asked and answers with
/// [result]. When [gate] is set the answer waits for it, to play a slow server.
class FakeWeeklySummaryClient implements WeeklySummaryClient {
  FakeWeeklySummaryClient({
    this.result = const WeeklyAiWritten(
      headline: '這週走得比平常多。',
      lines: ['這週走路量比平常多。', '步伐節奏跟平常一樣。', '今天一起動一動吧。'],
    ),
    this.gate,
  });

  WeeklyAiResult result;
  Completer<void>? gate;

  final List<WeeklySummary> calls = [];

  @override
  Future<WeeklyAiResult> summarize(WeeklySummary summary) async {
    calls.add(summary);
    final g = gate;
    if (g != null) await g.future;
    return result;
  }
}
