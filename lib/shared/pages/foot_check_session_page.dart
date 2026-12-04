import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:collection/collection.dart';
import 'package:silversole/core/ble/sole_calibration.dart';
import 'package:silversole/core/ble/sole_sample_bus.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/foot_load_balance.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/dialogs/basic_dialog.dart';
import 'package:silversole/shared/pages/device_connect_bottom_modal.dart';
import 'package:silversole/shared/providers/ble_foreground_controller.dart';
import 'package:silversole/shared/providers/connected_sole_provider.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/providers/sole_calibration_provider.dart';
import 'package:silversole/shared/widgets/settings_hint.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';
import 'package:silversole/shared/providers/telemetry_process_providers/telemetry_view_provider.dart';
import 'package:silversole/shared/widgets/app_progress_bar.dart';
import 'package:silversole/shared/widgets/foot_pressure_heatmap.dart';
import 'package:silversole/shared/widgets/pressure_demo_scope.dart';

/// The "one-minute foot-pressure check": a 60 s collection session with the
/// live pressure map underneath, ending on [FootCheckResultPage].
///
/// It is also the soles' calibration (user 2026-12-03：校正只要一分鐘還可以順便
/// 量足壓): the raw samples of the minute go through [StandCalibCollector]
/// and make the same "standing straight" record the 健康站 makes, which every
/// game then uses.
///
/// Nothing is uploaded. The band it ends on is kept on the phone
/// ([lastFootCheckProvider]) for the home screen — unless the check had too
/// little data or used a sample clip, which says nothing about the wearer.
///
/// Two separate ways out, because they mean different things: the back button
/// abandons the minute, while "end early" stops collecting and reports on what
/// it has. Both confirm first, and the system back gesture goes through the
/// same confirmation.
class FootCheckSessionPage extends ConsumerStatefulWidget {
  const FootCheckSessionPage({super.key});

  /// How long one check collects for.
  static const sessionLength = Duration(seconds: 60);

  /// Progress refresh. Fast enough that the bar creeps rather than stepping
  /// once a second.
  static const tick = Duration(milliseconds: 200);

  @override
  ConsumerState<FootCheckSessionPage> createState() =>
      _FootCheckSessionPageState();
}

class _FootCheckSessionPageState extends ConsumerState<FootCheckSessionPage> {
  Timer? _timer;
  Duration _elapsed = Duration.zero;

  /// Everything the pressure half has shown, summed up for the report. The
  /// analysis therefore describes exactly what was on screen — including a
  /// sample clip, so a demo with no sole still produces real ratios.
  final _tally = FootPressureTally();

  /// The last reading counted per foot, so a rebuild for any other reason
  /// (the clock ticking, new IMU) cannot count the same reading twice.
  List<int>? _counted;
  List<int>? _countedLeft;

  /// Whether any counted reading was a sample-clip frame.
  bool _sawSample = false;

  double get _progress =>
      (_elapsed.inMilliseconds /
              FootCheckSessionPage.sessionLength.inMilliseconds)
          .clamp(0.0, 1.0);

  /// Starts the minute, once. Not at `initState`: with no sole paired or
  /// connected there is nothing to collect, and a minute that can only end in
  /// "not enough data" is a minute wasted. Once begun, a sole dropping out
  /// does not stop it — the report then says what it got.
  void _startTimer() {
    if (_timer != null || _started) return;
    _started = true;
    _timer = Timer.periodic(FootCheckSessionPage.tick, (_) {
      setState(() => _elapsed += FootCheckSessionPage.tick);
      if (_elapsed >= FootCheckSessionPage.sessionLength) _finish();
    });
  }

  bool _started = false;

  /// The raw samples of the minute, for the calibration.
  final _stand = StandCalibCollector();
  bool _sawSole = false;
  StreamSubscription<SoleSample>? _samples;

  @override
  void initState() {
    super.initState();
    _samples = ref.read(soleSampleBusProvider).stream.listen((s) {
      if (_timer == null) return;
      _sawSole = true;
      _stand.add(
        s.identityKey,
        DateTime.now().millisecondsSinceEpoch,
        pitch: s.data.pitch,
        pressure: s.data.pressure,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _samples?.cancel();
    super.dispose();
  }

  /// Makes and files the calibration from the minute's samples, and says how
  /// it went for the result page (null when no sole sent a usable sample).
  StandCalibResult? _calibrate() {
    _samples?.cancel();
    if (!_sawSole) return null;
    final paired = ref.read(settingsProvider).pairedDevicesList;
    final r = _stand.result(
      DateTime.now().millisecondsSinceEpoch,
      sideOf: (key) =>
          paired.firstWhereOrNull((d) => d.identityKey == key)?.footSide?.name,
    );
    if (r.calibs.isNotEmpty) {
      unawaited(ref.read(soleCalibProvider.notifier).saveMeasured(r.calibs));
    }
    return switch (r.fail) {
      null => StandCalibResult.done,
      StandCalibFail.shaky => StandCalibResult.shaky,
      StandCalibFail.offset => StandCalibResult.offset,
      StandCalibFail.none => null,
    };
  }

  /// Counts the readings from the pressure half, both feet into one tally
  /// (each sole reports hallux, little toe, heel for its own foot, so the
  /// channels add up foot for foot). Before 12/3 only the right foot counted.
  /// Called from `build`, which is safe because it notifies nothing and
  /// ignores a reading already seen.
  void _collect(PressureReading reading) {
    final right = reading.right;
    if (reading.hasData && !identical(right, _counted)) {
      _counted = right;
      _tally.add(right);
      if (reading.isSample) _sawSample = true;
    }
    final left = reading.left;
    if (left != null && !identical(left, _countedLeft)) {
      _countedLeft = left;
      _tally.add(left);
      if (reading.isSample) _sawSample = true;
    }
  }

  /// Hands over to the report with whatever was collected.
  void _finish() {
    if (!mounted) return;
    _timer?.cancel();
    _timer = null;
    final calib = _calibrate();
    final report = FootCheckReport(
      calib: calib,
      balance: _tally.balance,
      samples: _tally.samples,
      collected: _elapsed,
      fromSample: _sawSample,
    );
    final record = FootCheckRecord.fromReport(report, DateTime.now());
    if (record != null) {
      unawaited(ref.read(lastFootCheckProvider.notifier).record(record));
    }
    context.pushReplacement('/foot-check-result', extra: report);
  }

  /// The back button throws the minute away, so it asks first.
  Future<void> _requestAbandon() async {
    await showConfirmLeaveDialog(
      context,
      title: 'foot_check_abandon_title'.tr(),
      text: 'foot_check_quit_content'.tr(),
      confirmText: 'foot_check_abandon_confirm'.tr(),
      confirmType: ConfirmType.delete,
      onConfirm: () {
        if (mounted) Navigator.of(context).pop();
      },
    );
  }

  /// Ending early still reports — it just reports on a shorter minute.
  Future<void> _requestFinishEarly() async {
    await showConfirmLeaveDialog(
      context,
      title: 'foot_check_finish_early_title'.tr(),
      text: 'foot_check_finish_early_content'.tr(),
      confirmText: 'foot_check_quit_confirm'.tr(),
      onConfirm: _finish,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final hasConnected = ref.watch(
      connectedSolesProvider.select((m) => m.isNotEmpty),
    );
    // Developer mode keeps the sample clips usable with no sole.
    final blocked =
        !_started &&
        !settings.firmwareDevMode &&
        (settings.pairedDevicesList.isEmpty || !hasConnected);
    if (!blocked) _startTimer();
    if (blocked) {
      final unpaired = settings.pairedDevicesList.isEmpty;
      return Scaffold(
        appBar: AppBar(
          title: Text(
            'foot_check_session_title'.tr(),
            style: context.textTheme.titleLarge,
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: SettingsHint(
                icon: unpaired
                    ? LucideIcons.bluetoothSearching
                    : LucideIcons.bluetoothOff,
                title: unpaired
                    ? 'foot_check_pair_title'.tr()
                    : 'foot_check_offline_title'.tr(),
                body: unpaired
                    ? 'foot_check_pair_body'.tr()
                    : 'foot_check_offline_body'.tr(),
                buttonLabel: unpaired
                    ? 'foot_check_pair_button'.tr()
                    : 'foot_check_reconnect'.tr(),
                onPressed: unpaired
                    ? () => unawaited(showDeviceConnectBottomModal(context))
                    : () => ref.invalidate(bleForegroundControlProvider),
              ),
            ),
          ),
        ),
      );
    }
    return PopScope(
      // The back gesture must not slip past the confirmation either.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestAbandon());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => unawaited(_requestAbandon())),
          title: Text(
            'foot_check_session_title'.tr(),
            style: context.textTheme.titleLarge,
          ),
          actions: [
            TextButton(
              onPressed: () => unawaited(_requestFinishEarly()),
              child: Text('foot_check_quit'.tr()),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ),
        body: SafeArea(
          top: false,
          child: PressureDemoScope(
            builder: (context, reading, sampleMenu) {
              _collect(reading);
              return Column(
                children: [
                  _SessionHeader(elapsed: _elapsed, progress: _progress),
                  const Divider(height: 1),
                  Expanded(
                    child: _PressureHalf(reading: reading, menu: sampleMenu),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The clock and its bar, pinned to the top of the screen: the progress of the
/// minute is what this half is about. The page is for the wearer, so it shows
/// no sensor readouts (tilt, acceleration, sample counts) — only a hint while
/// no sole data has arrived yet.
class _SessionHeader extends ConsumerWidget {
  const _SessionHeader({required this.elapsed, required this.progress});

  final Duration elapsed;
  final double progress;

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(
      telemetryViewProvider.select((v) => v.recentImu.isEmpty),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.base,
        AppSpacing.sm,
        AppSpacing.base,
        AppSpacing.base,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(_clock(elapsed), style: context.textTheme.displayMedium),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '/ ${_clock(FootCheckSessionPage.sessionLength)}',
                style: context.textTheme.titleMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppProgressBar(value: progress),
          const SizedBox(height: AppSpacing.md),
          Text(
            'foot_check_collecting'.tr(),
            style: context.textTheme.titleMedium?.copyWith(
              color: context.accent,
            ),
          ),
          if (waiting) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'foot_check_waiting'.tr(),
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bottom half: the live plantar pressure map, with the sample-clip menu so a
/// demo works with no sole connected. No raw FSR numbers — the page is for the
/// wearer.
class _PressureHalf extends StatelessWidget {
  const _PressureHalf({required this.reading, required this.menu});

  final PressureReading reading;
  final Widget menu;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.base),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'foot_pressure_distribution'.tr(),
                  style: context.textTheme.titleMedium,
                ),
              ),
              menu,
            ],
          ),
          Expanded(
            child: reading.hasData
                // Right foot only: the sole reports one foot anyway and the
                // pair would squeeze each into half the width.
                ? FootPressureHeatmap(
                    pressure: reading.right,
                    feet: FootView.right,
                  )
                : Center(
                    child: Text(
                      'foot_check_waiting'.tr(),
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
