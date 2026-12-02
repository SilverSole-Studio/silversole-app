import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/care/care_repository.dart';
import 'package:silversole/core/care/care_uploader.dart';
import 'package:silversole/core/error/result.dart';
import 'package:silversole/shared/providers/auth_provider.dart';
import 'package:silversole/shared/providers/fall_demo_provider.dart';
import 'package:silversole/shared/providers/fall_event_provider.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Whether the care station exists at all. Release builds need the server
/// side applied (`--dart-define=CARE_BACKEND=supabase`); debug builds run on
/// in-memory demo data.
final careEnabledProvider = Provider<bool>(
  (ref) => Constants.careOnSupabase || kDebugMode,
);

/// The care backend. Tests override it.
final careRepositoryProvider = Provider<CareRepository>((ref) {
  if (Constants.careOnSupabase) {
    // Signing out and in as someone else must not keep the last answer.
    ref.watch(authUserProvider);
    return SupabaseCareRepository.client(Supabase.instance.client);
  }
  return FakeCareRepository();
});

Future<T> _unwrap<T>(Future<Result<T>> call) async => switch (await call) {
  Ok(:final value) => value,
  Error(:final error) => throw error,
};

/// Which orgs this account looks after. [CareStaffInfo.none] while signed out,
/// while the feature is off, or when the server cannot be asked (the entry
/// then stays hidden; it is a hidden entry, never an error).
final careStaffProvider = FutureProvider<CareStaffInfo>((ref) async {
  if (!ref.watch(careEnabledProvider)) return CareStaffInfo.none;
  if (Constants.careOnSupabase && ref.watch(authUserProvider) == null) {
    return CareStaffInfo.none;
  }
  final res = await ref.watch(careRepositoryProvider).amIStaff();
  return switch (res) {
    Ok(:final value) => value,
    Error() => CareStaffInfo.none,
  };
});

/// Whether the 「我的」 page shows 銀足照護站: only for a caregiver account.
final careEntryVisibleProvider = Provider<bool>(
  (ref) => ref.watch(careStaffProvider).value?.isStaff ?? false,
);

/// Org id → whether I share my walking record with that org's caregivers.
/// Re-read after a change ([refreshCareShares]).
final myCareSharesProvider = FutureProvider<Map<String, bool>>((ref) async {
  if (!ref.watch(careEnabledProvider)) return const {};
  if (Constants.careOnSupabase && ref.watch(authUserProvider) == null) {
    return const {};
  }
  return _unwrap(ref.watch(careRepositoryProvider).myShares());
});

final careOverviewProvider = FutureProvider.autoDispose
    .family<CareOverview, String>(
      (ref, orgId) => _unwrap(ref.watch(careRepositoryProvider).overview(orgId)),
    );

/// `(orgId, userId)`.
typedef CareMemberKey = (String, String);

final careMemberWeekProvider = FutureProvider.autoDispose
    .family<CareMemberWeek, CareMemberKey>(
      (ref, key) =>
          _unwrap(ref.watch(careRepositoryProvider).memberWeek(key.$1, key.$2)),
    );

/// Switches sharing with one org's caregivers on or off. True when it went
/// through; the shares are re-read either way.
Future<bool> setCareShare(WidgetRef ref, String orgId, bool share) async {
  final repo = ref.read(careRepositoryProvider);
  final res = await repo.setShare(orgId, share);
  ref.invalidate(myCareSharesProvider);
  return res is Ok;
}

/// The same from outside a widget (the join sheet may be gone by then).
Future<bool> setCareShareIn(
  ProviderContainer container,
  String orgId,
  bool share,
) async {
  final res = await container.read(careRepositoryProvider).setShare(orgId, share);
  container.invalidate(myCareSharesProvider);
  return res is Ok;
}

/// How often the day's totals go up while the app runs.
const careUploadInterval = Duration(minutes: 15);

/// Uploads today's totals for the caregivers: about every 15 minutes while
/// the app runs and when it comes back to the foreground, a possible fall at
/// once. Does nothing (and asks nothing) unless some org has sharing on.
/// Watched once in `App`.
final careUploadProvider = Provider<void>((ref) {
  if (!ref.watch(careEnabledProvider)) return;
  if (Constants.careOnSupabase && ref.watch(authUserProvider) == null) return;
  if (!ref.watch(realGaitEnabledProvider)) return;

  final falls = <DateTime>[];
  final uploader = CareUploader(
    repo: ref.read(careRepositoryProvider),
    now: () => clock.now(),
    hasConsent: () async {
      try {
        final shares = await ref.read(myCareSharesProvider.future);
        return shares.values.any((s) => s);
      } catch (_) {
        // Could not tell: send nothing, and ask again at the next trigger.
        ref.invalidate(myCareSharesProvider);
        return false;
      }
    },
    build: (now) => buildCareDailyUpload(
      ref.read(gaitHistoryProvider),
      now: now,
      falls: falls,
    ),
    onNoConsent: () => ref.invalidate(myCareSharesProvider),
  );

  void run({bool force = false}) => unawaited(uploader.tick(force: force));

  void fall() {
    falls.add(clock.now());
    run(force: true);
  }

  // Both ways the app judges a possible fall: the sole's own notify and the
  // tilt rule (70 degrees held for 3 seconds, weight on the sole).
  final sub = ref.watch(fallEventBusProvider).stream.listen((_) => fall());
  ref.listen(fallDemoProvider, (prev, next) {
    if (next.fallen && !(prev?.fallen ?? false)) fall();
  });
  // The moment sharing is switched on, send today's totals.
  ref.listen(myCareSharesProvider, (prev, next) {
    final was = prev?.value?.values.any((s) => s) ?? false;
    final now = next.value?.values.any((s) => s) ?? false;
    if (now && !was) run(force: true);
  });

  final timer = Timer.periodic(careUploadInterval, (_) => run());
  final lifecycle = AppLifecycleListener(
    onResume: run,
  );
  // First send shortly after the app opens.
  final first = Timer(const Duration(seconds: 20), run);

  ref.onDispose(() {
    unawaited(sub.cancel());
    timer.cancel();
    first.cancel();
    lifecycle.dispose();
  });
});
