import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/gait/overview_period.dart';
import 'package:silversole/shared/providers/gait_providers.dart';

/// The report overview for a range: the wearer's days, or the demo year while
/// there are none. Null while gait tracking is off (the bundled sample page
/// has no days). Disposed with the page, so the clock is read again on return.
final overviewSummaryProvider = Provider.autoDispose
    .family<OverviewSummary?, OverviewRange>((ref, range) {
      if (!ref.watch(realGaitEnabledProvider)) return null;
      return overviewSummary(
        ref.watch(gaitShownHistoryProvider),
        today: clock.now(),
        range: range,
      );
    });
