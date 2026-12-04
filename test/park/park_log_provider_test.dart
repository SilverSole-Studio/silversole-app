import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silversole/core/park/park_log.dart';
import 'package:silversole/shared/providers/park_log_provider.dart';

void main() {
  test('a record is kept under park_log and read back next run; an empty '
      'later report does not wipe it', () async {
    SharedPreferences.setMockInitialValues({});
    final today = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${today.year}-${two(today.month)}-${two(today.day)}';

    var c = ProviderContainer();
    addTearDown(c.dispose);
    expect(
      await c
          .read(parkLogProvider.notifier)
          .record(ParkRecord(date: date, chairStands: 12, oneLegLeft: 8.4)),
      isTrue,
    );
    await c
        .read(parkLogProvider.notifier)
        .record(ParkRecord(date: date, oneLegRight: 10));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('park_log'), isNotNull);

    c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(parkLogProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final r = c.read(parkLogProvider).records.single;
    expect((r.chairStands, r.oneLegLeft, r.oneLegRight), (12, 8.4, 10.0));
  });
}
