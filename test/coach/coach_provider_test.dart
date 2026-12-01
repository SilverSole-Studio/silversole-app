import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_progress_store.dart';
import 'package:silversole/core/gait/daily_gait.dart';
import 'package:silversole/shared/providers/coach_providers.dart';
import 'package:silversole/shared/providers/gait_providers.dart';

import 'coach_test_support.dart';

class _FixedHistory extends GaitHistoryNotifier {
  _FixedHistory(this.history);

  final Map<String, DailyGait> history;

  @override
  Map<String, DailyGait> build() => history;
}

ProviderContainer _container(
  Map<String, DailyGait> history, {
  bool real = true,
}) {
  final c = ProviderContainer(
    overrides: [
      realGaitEnabledProvider.overrideWithValue(real),
      gaitHistoryProvider.overrideWith(() => _FixedHistory(history)),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Three usual weeks from 2026-09-07, then one low week (2026-09-28); the
  // clock is the Tuesday after it, so that week is finished and graded.
  final now = DateTime(2026, 10, 6, 9);
  final history = usualThenAllLow(DateTime(2026, 9, 7));

  test(
    'reading the card also moves the saved practice record forward',
    () async {
      expect((await loadFocusProgress()).practices, isEmpty);

      final card = await withClock(
        Clock.fixed(now),
        () => _container(history).read(coachCardProvider.future),
      );
      expect(card, isNotNull);
      expect(card!.picks, hasLength(2));
      expect(card.picks.every((p) => p.why != null), isTrue);

      final saved = await loadFocusProgress();
      expect(saved.practices.keys, containsAll(card.picks.map((p) => p.area)));
      expect(saved.of(card.picks.first.area)!.startedWeek, '2026-09-28');
    },
  );

  test('reading it again keeps the first start day', () async {
    await withClock(
      Clock.fixed(now),
      () => _container(history).read(coachCardProvider.future),
    );
    final first = (await loadFocusProgress()).of(FocusArea.walkMore)!;
    await withClock(
      Clock.fixed(now.add(const Duration(days: 1))),
      () => _container(history).read(coachCardProvider.future),
    );
    final again = (await loadFocusProgress()).of(FocusArea.walkMore)!;
    expect(again.startedOn, first.startedOn);
  });

  test(
    'the sample page (real gait off) has no card and saves nothing',
    () async {
      final card = await withClock(
        Clock.fixed(now),
        () => _container(history, real: false).read(coachCardProvider.future),
      );
      expect(card, isNull);
      expect((await loadFocusProgress()).practices, isEmpty);
    },
  );

  test('too little history is no card', () async {
    final card = await withClock(
      Clock.fixed(now),
      () => _container(const {}).read(coachCardProvider.future),
    );
    expect(card, isNull);
  });
}
