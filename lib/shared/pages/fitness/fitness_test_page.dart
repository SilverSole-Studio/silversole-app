import 'dart:async';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/ble/sole_sample_bus.dart';
import 'package:silversole/core/fitness/fitness_demo.dart';
import 'package:silversole/core/fitness/fitness_runner.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/foot_slots.dart';
import 'package:silversole/core/fitness/sole_reading.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/dialogs/basic_dialog.dart';
import 'package:silversole/shared/models/foot_side.dart';
import 'package:silversole/shared/pages/device_connect_bottom_modal.dart';
import 'package:silversole/shared/pages/fitness/fitness_hub_page.dart';
import 'package:silversole/shared/providers/ble_foreground_controller.dart';
import 'package:silversole/shared/providers/connected_sole_provider.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/app_progress_bar.dart';
import 'package:silversole/shared/widgets/fitness/fitness_norm_line.dart';
import 'package:silversole/shared/widgets/settings_hint.dart';

/// `/fitness/:test` — one mini test from the safety reminder to the result.
///
/// All counting is in `lib/core/fitness/`; this page only shows the runner's
/// state and feeds it the live samples ([SoleSampleBus]). Under developer
/// mode with no sole connected it feeds synthetic motion instead.
class FitnessTestPage extends ConsumerStatefulWidget {
  const FitnessTestPage({super.key, required this.test});

  final FitnessTest test;

  @override
  ConsumerState<FitnessTestPage> createState() => _FitnessTestPageState();
}

class _FitnessTestPageState extends ConsumerState<FitnessTestPage> {
  FitnessRunner? _runner;
  StreamSubscription<SoleSample>? _sub;
  Timer? _tick;
  Timer? _demoTimer;
  bool _demo = false;
  bool _saved = false;
  FitnessResult? _previous;

  FitnessTest get _test => widget.test;

  @override
  void dispose() {
    _stopFeeds();
    super.dispose();
  }

  void _stopFeeds() {
    _sub?.cancel();
    _tick?.cancel();
    _demoTimer?.cancel();
    _sub = null;
    _tick = null;
    _demoTimer = null;
  }

  int _connectedCount() => ref.read(connectedSolesProvider).length;

  bool _blocked() {
    final dev = ref.read(settingsProvider).firmwareDevMode;
    final n = _connectedCount();
    if (n == 0 && dev) return false;
    return _test == FitnessTest.oneLegStand ? n < 2 : n < 1;
  }

  void _begin() {
    final connected = ref.read(connectedSolesProvider);
    final paired = ref.read(settingsProvider).pairedDevicesList;
    _demo = connected.isEmpty;
    Map<String, FootSide> slotOf = const {};
    Set<FootSide> feet;
    var guessed = <FootSide>{};
    if (_demo) {
      feet = {FootSide.left, FootSide.right};
    } else {
      final a = assignFeet([
        for (final k in connected.keys)
          (
            key: k,
            side: paired.firstWhereOrNull((d) => d.identityKey == k)?.footSide,
          ),
      ]);
      slotOf = a.slotOf;
      feet = a.slotOf.values.toSet();
      guessed = {for (final k in a.guessed) a.slotOf[k]!};
    }
    final runner = FitnessRunner(
      test: _test,
      feet: feet,
      guessedFeet: guessed,
      now: clock.now,
    );
    runner.onChange = _onChange;
    _runner = runner;
    _saved = false;
    _previous = latestFitnessResult(ref.read(fitnessResultsProvider), _test);

    if (_demo) {
      _demoTimer = Timer.periodic(const Duration(milliseconds: 20), (_) {
        for (final f in FootSide.values) {
          runner.feed(
            SoleReading(
              at: clock.now(),
              foot: f,
              pressure: FitnessDemo.pressure(runner, f),
            ),
          );
        }
      });
    } else {
      _sub = ref.read(soleSampleBusProvider).stream.listen((s) {
        final foot = slotOf[s.identityKey];
        if (foot == null) return;
        runner.feed(
          SoleReading(at: clock.now(), foot: foot, pressure: s.data.pressure),
        );
      });
    }
    _tick = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => runner.tick(),
    );
    runner.start();
  }

  void _onChange() {
    if (!mounted) return;
    final runner = _runner;
    if (runner != null &&
        runner.phase == FitnessPhase.result &&
        !_saved &&
        runner.outcome != null) {
      _saved = true;
      _stopFeeds();
      final o = runner.outcome!;
      unawaited(
        ref
            .read(fitnessResultsProvider.notifier)
            .add(
              FitnessResult(
                test: o.test,
                value: o.value,
                at: clock.now(),
                foot: o.foot,
                age: ref.read(fitnessAgeProvider),
                sex: ref.read(fitnessProfileProvider).sex,
              ),
            ),
      );
    }
    if (runner != null && runner.phase == FitnessPhase.failed) _stopFeeds();
    setState(() {});
  }

  void _restart() {
    _stopFeeds();
    setState(() => _runner = null);
  }

  bool get _inProgress {
    final p = _runner?.phase;
    return p != null &&
        p != FitnessPhase.safety &&
        p != FitnessPhase.result &&
        p != FitnessPhase.failed;
  }

  Future<void> _requestAbort() async {
    await showConfirmLeaveDialog(
      context,
      title: 'fit_abort_title'.tr(),
      text: 'fit_abort_text'.tr(),
      confirmText: 'fit_abort_confirm'.tr(),
      confirmType: ConfirmType.delete,
      onConfirm: () {
        if (mounted) Navigator.of(context).pop();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when soles come and go, so the blocked screen clears itself.
    ref.watch(connectedSolesProvider);
    ref.watch(settingsProvider.select((s) => s.firmwareDevMode));
    final runner = _runner;
    final blocked = runner == null && _blocked();

    return PopScope(
      canPop: !_inProgress,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_requestAbort());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            fitnessTestName(_test),
            style: context.textTheme.titleLarge,
          ),
          actions: [
            if (_inProgress)
              TextButton(
                onPressed: () => unawaited(_requestAbort()),
                child: Text('fit_stop'.tr()),
              ),
          ],
        ),
        body: SafeArea(
          child: blocked
              ? Center(child: SingleChildScrollView(child: _blockedHint()))
              : Padding(
                  padding: const EdgeInsets.all(AppSpacing.base),
                  child: runner == null ? _safety() : _phaseView(runner),
                ),
        ),
      ),
    );
  }

  Widget _blockedHint() {
    final paired = ref.read(settingsProvider).pairedDevicesList;
    final unpaired = paired.isEmpty;
    final needBoth = _test == FitnessTest.oneLegStand && _connectedCount() == 1;
    return SettingsHint(
      icon: unpaired
          ? LucideIcons.bluetoothSearching
          : LucideIcons.bluetoothOff,
      title: unpaired
          ? 'foot_check_pair_title'.tr()
          : 'foot_check_offline_title'.tr(),
      body: needBoth
          ? 'fit_oneleg_both_needed'.tr()
          : (unpaired
                ? 'foot_check_pair_body'.tr()
                : 'foot_check_offline_body'.tr()),
      buttonLabel: unpaired
          ? 'foot_check_pair_button'.tr()
          : 'foot_check_reconnect'.tr(),
      onPressed: unpaired
          ? () => unawaited(showDeviceConnectBottomModal(context))
          : () => ref.invalidate(bleForegroundControlProvider),
    );
  }

  // ── Views ───────────────────────────────────────────────────────────────

  Widget _big(String text) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, style: context.textTheme.displayLarge),
  );

  Widget _line(String text, {bool muted = false, bool title = true}) => Text(
    text,
    textAlign: TextAlign.center,
    style: (title ? context.textTheme.titleLarge : context.textTheme.bodyMedium)
        ?.copyWith(color: muted ? context.colorScheme.onSurfaceVariant : null),
  );

  Widget _button(String label, VoidCallback onPressed, {bool filled = true}) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(60)),
      textStyle: WidgetStatePropertyAll(context.textTheme.titleLarge),
    );
    return filled
        ? FilledButton(style: style, onPressed: onPressed, child: Text(label))
        : OutlinedButton(
            style: style,
            onPressed: onPressed,
            child: Text(label),
          );
  }

  Widget _centered(List<Widget> children) => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.base,
        children: children,
      ),
    ),
  );

  Widget _safety() {
    return _centered([
      AppCard(
        tint: true,
        child: Column(
          spacing: AppSpacing.md,
          children: [
            Icon(LucideIcons.shieldCheck, size: 40, color: context.accent),
            _line('fit_safety'.tr()),
          ],
        ),
      ),
      _line(fitnessTestDesc(_test), muted: true, title: false),
      if (_test == FitnessTest.march)
        _line('fit_march_note'.tr(), muted: true, title: false),
      if (ref.watch(settingsProvider).firmwareDevMode && _connectedCount() == 0)
        _line('fit_demo_banner'.tr(), muted: true, title: false),
      _button('fit_start'.tr(), _begin),
    ]);
  }

  Widget _waiting(FitnessRunner r) {
    final last = r.lastReadingAt;
    final silent = last == null || clock.now().difference(last).inSeconds >= 2;
    return silent
        ? _line('foot_check_waiting'.tr(), muted: true, title: false)
        : const SizedBox.shrink();
  }

  Widget _phaseView(FitnessRunner r) {
    switch (r.phase) {
      case FitnessPhase.safety:
        return _safety();
      case FitnessPhase.countdown:
        return _centered([_big('${r.countdownNumber}')]);
      case FitnessPhase.holdSit:
      case FitnessPhase.holdStand:
        final text = switch ((_test, r.phase)) {
          (FitnessTest.chairStand, FitnessPhase.holdSit) =>
            'fit_chair_sit'.tr(),
          (FitnessTest.chairStand, _) => 'fit_chair_stand'.tr(),
          _ => 'fit_oneleg_stand_both'.tr(),
        };
        return _centered([
          _line(text),
          AppProgressBar(
            value: (r.phaseElapsed.inMilliseconds / (r.holdSeconds * 1000))
                .clamp(0.0, 1.0),
          ),
          _waiting(r),
        ]);
      case FitnessPhase.sitBack:
        return _centered([
          _line('fit_chair_sit_back'.tr()),
          _button('fit_go'.tr(), r.confirmReady),
        ]);
      case FitnessPhase.running:
        final total = _test == FitnessTest.march
            ? r.marchSeconds
            : r.chairSeconds;
        return _centered([
          _big(fitnessValueText(_test, r.liveValue)),
          _line(
            _test == FitnessTest.march
                ? 'fit_march_running'.tr()
                : 'fit_chair_running'.tr(),
          ),
          AppProgressBar(
            value: (r.phaseElapsed.inMilliseconds / (total * 1000)).clamp(
              0.0,
              1.0,
            ),
          ),
          _line(
            'fit_seconds_left'.tr(args: ['${r.secondsLeft ?? 0}']),
            muted: true,
            title: false,
          ),
          if (_test == FitnessTest.march) ...[
            _line('fit_march_note'.tr(), muted: true, title: false),
            if (r.isSingle)
              _line('fit_single_sole_note'.tr(), muted: true, title: false),
          ],
          _waiting(r),
        ]);
      case FitnessPhase.waitLift:
        return _centered([
          _line(
            r.expectedStance == FootSide.left
                ? 'fit_oneleg_lift_right'.tr()
                : 'fit_oneleg_lift_left'.tr(),
          ),
          _waiting(r),
          _button('fit_oneleg_skip'.tr(), r.skipFoot, filled: false),
        ]);
      case FitnessPhase.lifting:
        return _centered([
          _big(fitnessValueText(_test, r.liveValue)),
          _line('fit_oneleg_counting'.tr()),
        ]);
      case FitnessPhase.between:
        final secs = r.legSeconds.values.firstOrNull;
        return _centered([
          if (secs != null) _big(fitnessValueText(_test, secs)),
          _line('fit_oneleg_between'.tr()),
          _button('fit_oneleg_switch'.tr(), r.nextFoot),
        ]);
      case FitnessPhase.failed:
        return _centered([
          Icon(
            LucideIcons.circleAlert,
            size: 48,
            color: context.colorScheme.onSurfaceVariant,
          ),
          _line(switch (r.failure) {
            FitnessFailure.noData => 'fit_fail_no_data'.tr(),
            FitnessFailure.tooLittleChange => 'fit_fail_too_little'.tr(),
            _ => 'fit_fail_no_lift'.tr(),
          }),
          _button('fit_retry'.tr(), _restart),
        ]);
      case FitnessPhase.result:
        return _result(r);
    }
  }

  Widget _result(FitnessRunner r) {
    final o = r.outcome!;
    final prev = _previous;
    return _centered([
      _line('fit_result_title'.tr(), muted: true, title: false),
      _big(fitnessValueText(_test, o.value)),
      _line(
        prev == null
            ? 'fit_result_first'.tr()
            : 'fit_result_last'.tr(args: [fitnessValueText(_test, prev.value)]),
        muted: true,
        title: false,
      ),
      FitnessNormLine(test: _test, value: o.value),
      if (_test == FitnessTest.march) ...[
        _line('fit_march_norm_note'.tr(), muted: true, title: false),
        if (o.singleSole)
          _line('fit_single_sole_note'.tr(), muted: true, title: false),
      ],
      if (_test == FitnessTest.oneLegStand) ...[
        if (o.legSeconds.length == 2)
          _line(
            'fit_oneleg_best_note'.tr(
              args: [
                (o.foot == MeasuredFoot.left ? 'left_foot' : 'right_foot').tr(),
              ],
            ),
            muted: true,
            title: false,
          ),
        if (o.capped)
          _line(
            'fit_oneleg_cap_note'.tr(args: ['${r.oneLegConfig.maxSeconds}']),
            muted: true,
            title: false,
          ),
      ],
      if (o.signalLost)
        _line('fit_signal_lost'.tr(), muted: true, title: false),
      _button('fit_again'.tr(), _restart),
      _button(
        'fit_back'.tr(),
        () => Navigator.of(context).pop(),
        filled: false,
      ),
    ]);
  }
}
