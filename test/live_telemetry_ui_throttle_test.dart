import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/shared/models/imu_notify_data_model.dart';
import 'package:silversole/shared/providers/telemetry_process_providers/live_telemetry_notifier.dart';
import 'package:silversole/shared/providers/telemetry_process_providers/live_telemetry_ui_provider.dart';

ImuNotifyDataModel _sample(int n) => ImuNotifyDataModel(
  ax: n,
  ay: 0,
  az: 0,
  gx: 0,
  gy: 0,
  gz: 0,
  pressure: [n, 0, 0],
  batteryPercent: 100,
  isCharging: false,
);

/// Feeds [count] samples at [hz], pumping a frame between each.
Future<void> _feed(
  WidgetTester tester,
  ProviderContainer container, {
  required int count,
  required int hz,
}) async {
  final live = container.read(liveTelemetryProvider('A').notifier);
  final step = Duration(microseconds: 1000000 ~/ hz);
  for (var i = 1; i <= count; i++) {
    live.updateImuNotifyData(_sample(i));
    await tester.pump(step);
  }
}

void main() {
  testWidgets('100 samples in one second: raw rebuilds 100x, UI at most ~11x', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var rawBuilds = 0;
    var uiBuilds = 0;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Column(
          children: [
            Consumer(
              builder: (_, ref, _) {
                ref.watch(liveTelemetryProvider('A'));
                rawBuilds++;
                return const SizedBox();
              },
            ),
            Consumer(
              builder: (_, ref, _) {
                ref.watch(liveTelemetryUiProvider('A'));
                uiBuilds++;
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    rawBuilds = 0;
    uiBuilds = 0;

    await _feed(tester, container, count: 100, hz: 100);
    await tester.pump(uiTelemetryInterval);

    debugPrint('100 samples/s -> raw builds: $rawBuilds, UI builds: $uiBuilds');
    expect(rawBuilds, 100);
    expect(uiBuilds, inInclusiveRange(9, 12));
  });

  testWidgets('the newest sample always reaches the UI (trailing update)', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    // Keeps the autoDispose provider alive.
    final sub = container.listen(liveTelemetryUiProvider('A'), (_, _) {});
    addTearDown(sub.close);

    await _feed(tester, container, count: 7, hz: 50);
    await tester.pump(uiTelemetryInterval);

    final ui = container.read(liveTelemetryUiProvider('A'));
    final raw = container.read(liveTelemetryProvider('A'));
    expect(ui.recentImu.length, 7);
    expect(ui, same(raw));
  });

  testWidgets('nothing is published while the app is in the background', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var uiBuilds = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            ref.watch(liveTelemetryUiProvider('A'));
            uiBuilds++;
            return const SizedBox();
          },
        ),
      ),
    );
    uiBuilds = 0;

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _feed(tester, container, count: 100, hz: 100);
    await tester.pump(uiTelemetryInterval);
    expect(uiBuilds, 0);

    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(uiBuilds, 1);
    expect(
      container.read(liveTelemetryUiProvider('A')),
      same(container.read(liveTelemetryProvider('A'))),
    );
  });
}
