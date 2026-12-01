import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/weekly_summary_provider.dart';

import 'helpers/fake_weekly_summary_client.dart';
import 'helpers/gait_weeks.dart';

/// Monday 2026-11-30 morning: week 3 (11/23) is over, and it is graded better
/// on steps.
final _monday = DateTime(2026, 11, 30, 9);
final _history = {...gaitUsual(3), ...gaitWeek(3, steps: 3900)};
const _week = '2026-11-23';

class _History extends GaitHistoryNotifier {
  _History(this._history);
  final Map<String, DailyGait> _history;

  @override
  Map<String, DailyGait> build() => _history;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final yes = {LocalSavableKey.aiFeaturesConsent.value: 'yes'};

  Future<R> atMonday<R>(Future<R> Function() body) =>
      withClock(Clock.fixed(_monday), body);

  ProviderContainer container({
    bool enabled = true,
    bool real = true,
    required FakeWeeklySummaryClient client,
    Map<String, DailyGait>? history,
  }) {
    final c = ProviderContainer(
      // No automatic retry: it would leave a timer running past the test.
      retry: (_, _) => null,
      overrides: [
        aiMissionsEnabledProvider.overrideWithValue(enabled),
        realGaitEnabledProvider.overrideWithValue(real),
        weeklySummaryClientProvider.overrideWithValue(client),
        gaitHistoryProvider.overrideWith(() => _History(history ?? _history)),
      ],
    );
    addTearDown(c.dispose);
    // The card watches this for as long as the tab is open.
    c.listen(weeklyAiTextProvider, (_, _) {});
    return c;
  }

  Future<WeeklyAiText?> text(ProviderContainer c) =>
      c.read(weeklyAiTextProvider.future);

  Future<WeeklyCache?> cached() async => WeeklyCache.tryDecode(
    await loadLocalValue(LocalSavableKey.weeklyGaitSummary),
  );

  test(
    'flag off: nothing, the client is never touched',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final client = FakeWeeklySummaryClient();
      final c = container(enabled: false, client: client);
      expect(await text(c), isNull);
      expect(client.calls, isEmpty);
      expect(c.exists(aiMissionsConsentProvider), isFalse);
    }),
  );

  test(
    'no answer yet, or a no: nothing is sent',
    () => atMonday(() async {
      final client = FakeWeeklySummaryClient();
      expect(await text(container(client: client)), isNull);
      SharedPreferences.setMockInitialValues({
        LocalSavableKey.aiFeaturesConsent.value: 'no',
      });
      expect(await text(container(client: client)), isNull);
      expect(client.calls, isEmpty);
    }),
  );

  test(
    'the sample page (gait off): nothing is sent',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final client = FakeWeeklySummaryClient();
      expect(await text(container(real: false, client: client)), isNull);
      expect(client.calls, isEmpty);
    }),
  );

  test(
    'no week to talk about yet: nothing is sent',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final client = FakeWeeklySummaryClient();
      final c = container(client: client, history: gaitUsual(2));
      expect(await text(c), isNull);
      expect(client.calls, isEmpty);
    }),
  );

  test(
    'consent yes: asked once with the week, the text is kept',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final client = FakeWeeklySummaryClient();
      final c = container(client: client);
      final t = await text(c);
      expect(t!.headline, '這週走得比平常多。');
      expect(t.lines, hasLength(3));
      expect(client.calls, hasLength(1));
      expect(client.calls.single.weekStart, _week);
      expect(client.calls.single.steps, SummaryState.better);
      final saved = await cached();
      expect(saved!.week, _week);
      expect(saved.refused, isFalse);
    }),
  );

  test(
    'the same week again reads the phone, never the server',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final first = FakeWeeklySummaryClient();
      expect(await text(container(client: first)), isNotNull);
      expect(first.calls, hasLength(1));

      // A later opening (new container = new tab visit), same week.
      final second = FakeWeeklySummaryClient();
      final t = await text(container(client: second));
      expect(t!.headline, '這週走得比平常多。');
      expect(second.calls, isEmpty);
    }),
  );

  test('a new week asks again', () async {
    SharedPreferences.setMockInitialValues(yes);
    final first = FakeWeeklySummaryClient();
    await atMonday(() => text(container(client: first)));
    expect(first.calls, hasLength(1));

    final nextMonday = DateTime(2026, 12, 7, 9);
    final second = FakeWeeklySummaryClient();
    await withClock(
      Clock.fixed(nextMonday),
      () => text(
        container(
          client: second,
          history: {
            ...gaitUsual(3),
            ...gaitWeek(3, steps: 3900),
            ...gaitWeek(4),
          },
        ),
      ),
    );
    expect(second.calls, hasLength(1));
    expect(second.calls.single.weekStart, '2026-11-30');
  });

  test(
    'the server says no: the app sentence, and not asked again this week',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final client = FakeWeeklySummaryClient(result: const WeeklyAiRefused());
      expect(await text(container(client: client)), isNull);
      expect(client.calls, hasLength(1));
      expect((await cached())!.refused, isTrue);

      final again = FakeWeeklySummaryClient();
      expect(await text(container(client: again)), isNull);
      expect(again.calls, isEmpty);
    }),
  );

  test(
    'offline: the app sentence, nothing kept, asked again next opening',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final offline = FakeWeeklySummaryClient(
        result: const WeeklyAiUnreachable(),
      );
      expect(await text(container(client: offline)), isNull);
      expect(await cached(), isNull);

      final back = FakeWeeklySummaryClient();
      expect(await text(container(client: back)), isNotNull);
      expect(back.calls, hasLength(1));
    }),
  );

  test(
    'switching AI off while the answer is on its way: it is dropped',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues(yes);
      final gate = Completer<void>();
      final client = FakeWeeklySummaryClient()..gate = gate;
      final c = container(client: client);
      // Let the build reach the server and wait there.
      await pumpEventQueue();
      expect(client.calls, hasLength(1));

      await c
          .read(aiMissionsConsentProvider.notifier)
          .set(AiMissionsConsent.no);
      // The provider rebuilds on the change; the old answer lands after.
      await pumpEventQueue();
      gate.complete();
      await pumpEventQueue();
      expect(c.read(weeklyAiTextProvider).value, isNull);
      // The stale answer was not kept either.
      expect(await cached(), isNull);
    }),
  );

  test(
    'an old "yes" from the missions-only consent asks again; an old "no" stays no',
    () => atMonday(() async {
      SharedPreferences.setMockInitialValues({
        LocalSavableKey.aiMissionsConsent.value: 'yes',
      });
      final c = container(client: FakeWeeklySummaryClient());
      expect(
        await c.read(aiMissionsConsentProvider.future),
        AiMissionsConsent.unset,
      );

      SharedPreferences.setMockInitialValues({
        LocalSavableKey.aiMissionsConsent.value: 'no',
      });
      final d = container(client: FakeWeeklySummaryClient());
      expect(
        await d.read(aiMissionsConsentProvider.future),
        AiMissionsConsent.no,
      );

      // The new answer wins over the old key.
      SharedPreferences.setMockInitialValues({
        LocalSavableKey.aiMissionsConsent.value: 'no',
        LocalSavableKey.aiFeaturesConsent.value: 'yes',
      });
      final e = container(client: FakeWeeklySummaryClient());
      expect(
        await e.read(aiMissionsConsentProvider.future),
        AiMissionsConsent.yes,
      );
    }),
  );
}
