import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/gait/weekly_summary_client.dart';
import 'package:silversole/core/gait/weekly_trend.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/gait_providers.dart';

/// The client the weekly sentence asks. Replaced by a fake in tests.
final weeklySummaryClientProvider = Provider<WeeklySummaryClient>(
  (ref) => const SupabaseWeeklySummaryClient(),
);

/// The week the sentence is about, or null while there is none (sample page,
/// too little data, the last graded week too old).
///
/// Disposed with the gait tab, like the other gait providers, so the clock is
/// read again on return. Equal summaries do not notify, and the history
/// changes every few minutes while the tab is open.
final weeklySummaryProvider = Provider.autoDispose<WeeklySummary?>((ref) {
  if (!ref.watch(realGaitEnabledProvider)) return null;
  return buildWeeklySummary(ref.watch(gaitHistoryProvider), today: clock.now());
});

/// What the AI wrote for the week on screen.
class WeeklyAiText {
  const WeeklyAiText({required this.headline, required this.lines});

  final String headline;
  final List<String> lines;
}

/// The one-line weekly sentence the AI wrote, or null when the card shows the
/// app's own sentence instead: the switch is off, no consent, no week to talk
/// about, the server could not be reached, or it declined.
///
/// A week is asked for once. The answer — the text, or the server's "no" — is
/// kept on the phone under the week's Monday, so reopening the tab the same
/// week reads it back and never calls the server again. Only "could not be
/// reached" is not kept: the next opening asks again.
///
/// The card does not wait for this: while it loads the card already shows the
/// app's sentence, and the AI one replaces it when it arrives. A change of
/// consent or of the week builds this again; a build that has been replaced
/// writes nothing.
class WeeklyAiTextNotifier extends AsyncNotifier<WeeklyAiText?> {
  /// Bumped by every [build]. `ref.mounted` does not turn false when the
  /// notifier is rebuilt, so this is what tells an old build's answer that it
  /// has been replaced.
  int _generation = 0;

  bool _current(int generation) => ref.mounted && generation == _generation;

  @override
  Future<WeeklyAiText?> build() async {
    final generation = ++_generation;
    if (!ref.watch(aiMissionsEnabledProvider)) return null;
    final consentFuture = ref.watch(aiMissionsConsentProvider.future);
    // Only what decides whether to ask again: the week and its three words.
    // The figures behind them move whenever a day is flushed.
    final key = ref.watch(
      weeklySummaryProvider.select(
        (s) => s == null ? null : (s.weekStart, s.steps, s.rhythm, s.balance),
      ),
    );
    final client = ref.read(weeklySummaryClientProvider);
    if (key == null) return null;
    if (await consentFuture != AiMissionsConsent.yes) return null;
    final summary = ref.read(weeklySummaryProvider);
    if (summary == null || !_current(generation)) return null;

    String? raw;
    try {
      raw = await loadLocalValue(LocalSavableKey.weeklyGaitSummary);
    } catch (_) {
      // Unreadable storage: ask rather than show nothing.
    }
    final cached = WeeklyCache.tryDecode(raw);
    if (cached != null && cached.week == summary.weekStart) {
      return cached.refused
          ? null
          : WeeklyAiText(headline: cached.headline!, lines: cached.lines);
    }

    WeeklyAiResult result;
    try {
      result = await client.summarize(summary);
    } catch (_) {
      result = const WeeklyAiUnreachable();
    }
    // Replaced meanwhile (consent turned off, the tab closed): stale.
    if (!_current(generation)) return null;

    switch (result) {
      case WeeklyAiWritten(:final headline, :final lines):
        await _save(
          WeeklyCache(
            week: summary.weekStart,
            refused: false,
            headline: headline,
            lines: lines,
          ),
        );
        return WeeklyAiText(headline: headline, lines: lines);
      case WeeklyAiRefused():
        await _save(WeeklyCache(week: summary.weekStart, refused: true));
        return null;
      case WeeklyAiUnreachable():
        return null;
    }
  }

  Future<void> _save(WeeklyCache cache) async {
    try {
      await saveLocalValue(LocalSavableKey.weeklyGaitSummary, cache.encode());
    } catch (_) {
      // Not saved: the next opening asks again.
    }
  }
}

final weeklyAiTextProvider =
    AsyncNotifierProvider.autoDispose<WeeklyAiTextNotifier, WeeklyAiText?>(
      WeeklyAiTextNotifier.new,
    );

/// The six trend cards for the last `weeks` weeks (4 or 12), empty while the
/// sample page is showing. Disposed with the page, so the clock is read again
/// on return.
final weeklyTrendsProvider = Provider.autoDispose.family<List<TrendCard>, int>((
  ref,
  weeks,
) {
  if (!ref.watch(realGaitEnabledProvider)) return const [];
  return weeklyTrends(
    ref.watch(gaitShownHistoryProvider),
    today: clock.now(),
    weeks: weeks,
  );
});
