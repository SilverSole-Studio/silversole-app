import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/ble/sole_calibration.dart';
import 'package:silversole/shared/models/app_settings.dart';
import 'package:silversole/shared/models/ble_paired_device_model.dart';
import 'package:silversole/shared/models/connected_sole.dart';
import 'package:silversole/shared/models/foot_side.dart';
import 'package:silversole/shared/providers/connected_sole_provider.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/providers/sole_calibration_provider.dart';

final _now = DateTime.utc(2026, 12, 2, 6);
int get _ms => _now.millisecondsSinceEpoch;
const _day = 24 * 3600 * 1000;

Map<String, Object?> _msg({int? at, String axis = 'pitch', Map? feet}) => {
  'v': 1,
  'at': at ?? _ms,
  'axis': axis,
  'offset': 0.01,
  'feet':
      feet ??
      {
        'left': {'base': 3.0, 'ref': 2000.0, 'id': null},
        'right': {'base': 4.0, 'ref': 1800.0, 'id': null},
      },
};

class _Settings extends SettingsNotifier {
  _Settings(this._s);
  final AppSettings _s;
  @override
  AppSettings build() => _s;
}

BlePairedDevice _sole(String id, FootSide? side) => BlePairedDevice(
  remoteId: 'addr-$id',
  name: 'SilverSole',
  deviceId: id,
  footSide: side,
);

class _Mem {
  String? value;
  int writes = 0;
}

ProviderContainer _boot(
  List<BlePairedDevice> paired,
  List<String> connected,
  _Mem mem,
) {
  final c = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        () => _Settings(AppSettings(pairedDevicesList: paired)),
      ),
      soleCalibStorageProvider.overrideWithValue(
        SoleCalibStorage(
          read: () async => mem.value,
          write: (v) async {
            mem.value = v;
            mem.writes++;
          },
        ),
      ),
    ],
  );
  addTearDown(c.dispose);
  for (final id in connected) {
    c.read(connectedSolesProvider.notifier).set(id, _connected(id));
  }
  return c;
}

ConnectedSole _connected(String id) =>
    ConnectedSole(device: _sole(id, null), dfuSupported: true);

void main() {
  group('parseSoleCalibMessage', () {
    test('a good record parses', () {
      final p = parseSoleCalibMessage(_msg(), _now)!;
      expect(p.axis, 'pitch');
      expect(p.feet.keys, ['left', 'right']);
      expect(p.feet['left']!.ref, 2000.0);
    });

    test('a JSON string parses too', () {
      expect(parseSoleCalibMessage(jsonEncode(_msg()), _now), isNotNull);
    });

    test('bad data gives null and never throws', () {
      for (final bad in <Object?>[
        null,
        42,
        'not json{',
        '[]',
        [],
        {},
        {'v': 1},
        {'v': 2, 'at': _ms},
        _msg(axis: 'yaw'),
        _msg(at: _ms - 3651 * _day),
        _msg(at: _ms + _day),
        _msg(feet: {}),
        _msg(feet: {'left': {}}),
        _msg(feet: {'left': 5}),
        _msg(
          feet: {
            'left': {'base': 'x', 'ref': -1},
          },
        ),
        {'v': 1, 'at': 'x', 'axis': 'pitch', 'feet': {}},
      ]) {
        expect(parseSoleCalibMessage(bad, _now), isNull, reason: '$bad');
      }
    });

    test('a broken foot is dropped, a good one kept', () {
      final p = parseSoleCalibMessage(
        _msg(
          feet: {
            'left': {'base': 'x', 'ref': -5},
            'right': {'base': 1.0, 'ref': null},
          },
        ),
        _now,
      )!;
      expect(p.feet.keys, ['right']);
    });
  });

  group('compose / decode', () {
    SoleCalib c(int at, {String axis = 'pitch'}) =>
        SoleCalib(at: at, axis: axis, base: 3, ref: 2000);

    test('expired records are dropped on decode', () {
      final s = encodeSoleCalibs({'A': c(_ms), 'B': c(_ms - 3651 * _day)});
      expect(decodeSoleCalibs(s, _now).keys, ['A']);
    });

    test('garbage storage gives empty', () {
      for (final s in [null, '', '{bad', '[]', '{"A":5}']) {
        expect(decodeSoleCalibs(s, _now), isEmpty);
      }
    });

    test('another pair of soles never mixes in', () {
      final out = composeSoleCalib(
        {'left': 'X', 'right': 'Y'},
        {'A': c(_ms), 'B': c(_ms)},
        _now,
      );
      expect(out, isNull);
    });

    test('only the connected soles are used, one missing is left out', () {
      final out = composeSoleCalib(
        {'left': 'A', 'right': 'Z'},
        {'A': c(_ms), 'B': c(_ms)},
        _now,
      )!;
      expect((out['feet']! as Map).keys, ['left']);
      expect(out['at'], _ms);
    });

    test('mixed axes: the newest axis wins', () {
      final out = composeSoleCalib(
        {'left': 'A', 'right': 'B'},
        {'A': c(_ms - 1000), 'B': c(_ms, axis: 'roll')},
        _now,
      )!;
      expect(out['axis'], 'roll');
      expect((out['feet']! as Map).keys, ['right']);
    });

    test('the script sets window.__ssCalib and calls setCalib; null too', () {
      expect(soleCalibScript(null), contains('window.__ssCalib=null;'));
      expect(soleCalibScript(null), contains('SoleInput.setCalib'));
      final s = soleCalibScript({'v': 1, 'feet': {}});
      expect(s, contains('window.__ssCalib={"v":1,"feet":{}};'));
    });
  });

  group('SoleCalibNotifier', () {
    final paired = [
      _sole('AAAA', FootSide.left),
      _sole('BBBB', FootSide.right),
    ];

    test(
      'a web save is filed under the connected soles and survives restart',
      () async {
        await withClock(Clock.fixed(_now), () async {
          final mem = _Mem();
          final c = _boot(paired, ['AAAA', 'BBBB'], mem);
          expect(c.read(soleCalibForPagesProvider), isNull);
          expect(
            await c.read(soleCalibProvider.notifier).saveFromWeb(_msg()),
            true,
          );
          final out = c.read(soleCalibForPagesProvider)!;
          expect((out['feet']! as Map)['left']['ref'], 2000.0);
          expect(((out['feet']! as Map)['right'] as Map)['id'], 'BBBB');
          expect(mem.writes, 1);

          // a new app run reads it back
          final c2 = _boot(paired, ['AAAA', 'BBBB'], mem);
          c2.read(soleCalibProvider);
          await Future<void>.delayed(Duration.zero);
          expect(c2.read(soleCalibForPagesProvider), isNotNull);
        });
      },
    );

    test('different soles do not share a calibration', () async {
      await withClock(Clock.fixed(_now), () async {
        final mem = _Mem();
        final c = _boot(paired, ['AAAA', 'BBBB'], mem);
        await c.read(soleCalibProvider.notifier).saveFromWeb(_msg());
        // the wearer now uses another pair
        final other = [
          _sole('CCCC', FootSide.left),
          _sole('DDDD', FootSide.right),
        ];
        final c2 = _boot([...paired, ...other], ['CCCC', 'DDDD'], mem);
        c2.read(soleCalibProvider);
        await Future<void>.delayed(Duration.zero);
        expect(c2.read(soleCalibForPagesProvider), isNull);
        // and back again
        final c3 = _boot([...paired, ...other], ['AAAA'], mem);
        c3.read(soleCalibProvider);
        await Future<void>.delayed(Duration.zero);
        final out = c3.read(soleCalibForPagesProvider)!;
        expect((out['feet']! as Map).keys, ['left']);
      });
    });

    test('kept past 7 days: no real limit any more (user 12/3)', () async {
      final mem = _Mem();
      await withClock(Clock.fixed(_now), () async {
        final c = _boot(paired, ['AAAA', 'BBBB'], mem);
        await c.read(soleCalibProvider.notifier).saveFromWeb(_msg());
      });
      await withClock(Clock.fixed(_now.add(const Duration(days: 8))), () async {
        final c = _boot(paired, ['AAAA', 'BBBB'], mem);
        c.read(soleCalibProvider);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(soleCalibForPagesProvider), isNotNull);
      });
      await withClock(
        Clock.fixed(_now.add(const Duration(days: 3651))),
        () async {
          final c = _boot(paired, ['AAAA', 'BBBB'], mem);
          c.read(soleCalibProvider);
          await Future<void>.delayed(Duration.zero);
          expect(c.read(soleCalibForPagesProvider), isNull);
        },
      );
    });

    test('a single unassigned sole is the "unknown" slot', () async {
      await withClock(Clock.fixed(_now), () async {
        final c = _boot([_sole('AAAA', null)], ['AAAA'], _Mem());
        final ok = await c
            .read(soleCalibProvider.notifier)
            .saveFromWeb(
              _msg(
                feet: {
                  'unknown': {'base': 2.0, 'ref': 1500.0},
                },
              ),
            );
        expect(ok, true);
        expect((c.read(soleCalibForPagesProvider)!['feet']! as Map).keys, [
          'unknown',
        ]);
      });
    });

    test('bad messages and unknown slots store nothing, never throw', () async {
      await withClock(Clock.fixed(_now), () async {
        final mem = _Mem();
        final c = _boot(paired, ['AAAA', 'BBBB'], mem);
        final n = c.read(soleCalibProvider.notifier);
        for (final bad in <Object?>[null, 'x{', 7, [], _msg(axis: 'z')]) {
          expect(await n.saveFromWeb(bad), false);
        }
        expect(
          await n.saveFromWeb(
            _msg(
              feet: {
                'other': {'base': 1.0, 'ref': 9.0},
              },
            ),
          ),
          false,
        );
        expect(mem.writes, 0);
        expect(c.read(soleCalibForPagesProvider), isNull);
      });
    });

    test('storage that throws does not break the save', () async {
      await withClock(Clock.fixed(_now), () async {
        final c = ProviderContainer(
          overrides: [
            settingsProvider.overrideWith(
              () => _Settings(AppSettings(pairedDevicesList: paired)),
            ),
            soleCalibStorageProvider.overrideWithValue(
              SoleCalibStorage(
                read: () async => throw Exception('r'),
                write: (_) async => throw Exception('w'),
              ),
            ),
          ],
        );
        addTearDown(c.dispose);
        c.read(connectedSolesProvider.notifier).set('AAAA', _connected('AAAA'));
        expect(
          await c.read(soleCalibProvider.notifier).saveFromWeb(_msg()),
          true,
        );
        expect(c.read(soleCalibForPagesProvider), isNotNull);
      });
    });
  });
}
