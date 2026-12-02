import 'package:silversole/core/error/result.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/care/care_repository.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_summary.dart';

/// Today's totals for the caregivers, from the stored daily history: steps,
/// minutes of walking, the three status words of the current week (the same
/// ones the weekly sentence uses) and today's possible falls. Nothing raw.
CareDailyUpload buildCareDailyUpload(
  Map<String, DailyGait> history, {
  required DateTime now,
  List<DateTime> falls = const [],
}) {
  final key = gaitDateKey(now);
  final today = history[key];
  final summary = buildWeeklySummary(history, today: now);
  return CareDailyUpload(
    day: key,
    steps: today?.steps ?? 0,
    activeMinutes: ((today?.walkingMs ?? 0) / 60000).round(),
    rhythm: summary?.rhythm ?? SummaryState.pending,
    balance: summary?.balance ?? SummaryState.pending,
    stepsState: summary?.steps ?? SummaryState.pending,
    falls: [for (final f in falls) if (gaitDateKey(f) == key) f],
  );
}

enum CareUploadResult {
  uploaded,

  /// Too soon after the last one; nothing was sent.
  throttled,

  /// No org has sharing switched on; nothing was sent.
  noConsent,

  /// Nothing to send (no data source).
  nothing,

  /// The server could not be reached or refused; the next trigger retries.
  failed,

  /// Another upload is still running.
  busy,
}

/// Sends today's totals now and then, only while some org has sharing on.
///
/// The app calls [tick] about every 15 minutes while it runs and whenever it
/// comes back to the foreground; [force] (a possible fall) goes out at once.
/// A failed attempt (offline) is retried by the next trigger after
/// [retryGap]: the day is simply sent again, so nothing needs catching up.
class CareUploader {
  CareUploader({
    required this.repo,
    required this.hasConsent,
    required this.build,
    required this.now,
    this.onNoConsent,
    this.minGap = const Duration(minutes: 15),
    this.retryGap = const Duration(minutes: 2),
    this.forceGap = const Duration(seconds: 10),
  });

  final CareRepository repo;

  /// Whether any joined org has sharing on (read from the phone's cache of
  /// `care_my_shares`). False on any doubt.
  final Future<bool> Function() hasConsent;

  /// Today's totals, or null when there is nothing to send.
  final CareDailyUpload? Function(DateTime now) build;
  final DateTime Function() now;

  /// The server said there was no consent after all: refresh the cache.
  final void Function()? onNoConsent;
  final Duration minGap;
  final Duration retryGap;
  final Duration forceGap;

  DateTime? _lastSuccess;
  DateTime? _lastAttempt;
  bool _busy = false;

  Future<CareUploadResult> tick({bool force = false}) async {
    if (_busy) return CareUploadResult.busy;
    final t = now();
    final attempt = _lastAttempt;
    final success = _lastSuccess;
    if (force) {
      if (attempt != null && t.difference(attempt) < forceGap) {
        return CareUploadResult.throttled;
      }
    } else {
      if (success != null && t.difference(success) < minGap) {
        return CareUploadResult.throttled;
      }
      if (attempt != null && success != attempt && t.difference(attempt) < retryGap) {
        return CareUploadResult.throttled;
      }
    }

    _busy = true;
    try {
      if (!await hasConsent()) return CareUploadResult.noConsent;
      final upload = build(t);
      if (upload == null) return CareUploadResult.nothing;
      _lastAttempt = t;
      final res = await repo.uploadDaily(upload);
      switch (res) {
        case Ok():
          _lastSuccess = t;
          return CareUploadResult.uploaded;
        case Error(:final error):
          if (error is CareException && error.error == CareError.noConsent) {
            onNoConsent?.call();
            return CareUploadResult.noConsent;
          }
          return CareUploadResult.failed;
      }
    } catch (_) {
      return CareUploadResult.failed;
    } finally {
      _busy = false;
    }
  }
}
