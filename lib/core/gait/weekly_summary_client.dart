import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// How long the app waits for the server before it keeps its own sentence.
/// The server gives Claude 8 seconds per try and may try twice; this leaves
/// room for the network on both sides.
const weeklySummaryTimeout = Duration(seconds: 20);

/// Sends one request: the body in, the server's JSON out. Throws for anything
/// that is not a 2xx answer. Injectable for tests.
typedef WeeklySummaryInvoke =
    Future<Object?> Function(Map<String, Object?> body);

Future<Object?> _invokeSupabase(Map<String, Object?> body) async {
  // Any non-2xx answer arrives as a FunctionException.
  final res = await Supabase.instance.client.functions.invoke(
    'weekly-gait-summary',
    body: body,
  );
  return res.data;
}

/// Asks the server (and through it Claude) for the week's one-line summary.
///
/// An interface so tests can put a fake in its place; the real one is
/// [SupabaseWeeklySummaryClient].
abstract class WeeklySummaryClient {
  /// The answer for [summary]. Never throws.
  Future<WeeklyAiResult> summarize(WeeklySummary summary);
}

/// Calls the `weekly-gait-summary` Edge Function with the signed-in wearer's
/// token.
class SupabaseWeeklySummaryClient implements WeeklySummaryClient {
  const SupabaseWeeklySummaryClient({WeeklySummaryInvoke? invoke})
    : _invoke = invoke ?? _invokeSupabase;

  final WeeklySummaryInvoke _invoke;

  @override
  Future<WeeklyAiResult> summarize(WeeklySummary summary) async {
    final Object? data;
    try {
      data = await _invoke(summary.toBody()).timeout(weeklySummaryTimeout);
    } catch (_) {
      // Signed out, offline, too slow or a non-2xx answer: no reply to go by.
      return const WeeklyAiUnreachable();
    }
    return parseWeeklyResponse(data);
  }
}
