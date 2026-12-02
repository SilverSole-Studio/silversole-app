import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/shared/models/live_telemetry_state.dart';

import 'live_telemetry_notifier.dart';

/// The most often a screen is told about new live telemetry: 10 Hz.
///
/// Each sole notifies at 50 Hz. Rebuilding a page (and the charts and heat map
/// on it) 50 times a second per foot heats the phone and drains the battery
/// for no visible gain — a person cannot read a number that changes every
/// 20 ms. Calculations (step detection, calibration, the fall demo, recording,
/// the games) read [liveTelemetryProvider] or the sample bus, which keep every
/// sample; only what is *drawn* reads this.
const uiTelemetryInterval = Duration(milliseconds: 100);

/// [liveTelemetryProvider] for one sole, handed to the UI at most once per
/// [uiTelemetryInterval] — the newest value always gets through (a trailing
/// update), never an old one.
///
/// While the app is not in the foreground nothing is published at all; the
/// newest value is shown when it comes back. Dropped (and its timer with it)
/// as soon as no screen watches it.
class LiveTelemetryUiNotifier extends Notifier<LiveTelemetryState> {
  LiveTelemetryUiNotifier(this._soleKey);

  final String _soleKey;

  Timer? _timer;
  DateTime? _lastEmit;
  LiveTelemetryState? _pending;
  bool _foreground = true;

  @override
  LiveTelemetryState build() {
    ref.onDispose(() => _timer?.cancel());
    _listenToLifecycle();
    ref.listen(liveTelemetryProvider(_soleKey), (_, next) => _offer(next));
    return ref.read(liveTelemetryProvider(_soleKey));
  }

  void _listenToLifecycle() {
    // No binding in a bare ProviderContainer (plain unit tests): always
    // foreground there.
    final AppLifecycleListener listener;
    try {
      final current = WidgetsBinding.instance.lifecycleState;
      _foreground = current == null || current == AppLifecycleState.resumed;
      listener = AppLifecycleListener(
        onStateChange: (s) {
          final now = s == AppLifecycleState.resumed;
          if (now == _foreground) return;
          _foreground = now;
          if (now) {
            _emitPending();
          } else {
            _timer?.cancel();
            _timer = null;
          }
        },
      );
    } catch (_) {
      return;
    }
    ref.onDispose(listener.dispose);
  }

  void _offer(LiveTelemetryState next) {
    _pending = next;
    if (!_foreground || _timer != null) return;
    final last = _lastEmit;
    final wait = last == null
        ? Duration.zero
        : uiTelemetryInterval - clock.now().difference(last);
    if (wait <= Duration.zero) {
      _emitPending();
    } else {
      _timer = Timer(wait, _emitPending);
    }
  }

  void _emitPending() {
    _timer?.cancel();
    _timer = null;
    final next = _pending;
    if (next == null) return;
    _pending = null;
    _lastEmit = clock.now();
    state = next;
  }
}

final liveTelemetryUiProvider = NotifierProvider.autoDispose
    .family<LiveTelemetryUiNotifier, LiveTelemetryState, String>(
      LiveTelemetryUiNotifier.new,
    );
