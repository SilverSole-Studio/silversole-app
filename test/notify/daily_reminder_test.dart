import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_plain.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/notify/daily_reminder.dart';
import 'package:silversole/core/notify/reminder_scheduler.dart';

/// The app's own zh_TW strings, read from strings.csv, so the tests check the
/// words a wearer would actually see.
Map<String, String> _zh() {
  final map = <String, String>{};
  for (final line in File(
    'assets/translations/strings.csv',
  ).readAsLinesSync()) {
    final cells = <String>[];
    final b = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ',' && !quoted) {
        cells.add(b.toString());
        b.clear();
      } else {
        b.write(c);
      }
    }
    cells.add(b.toString());
    if (cells.length >= 3) map[cells[0]] = cells[2];
  }
  return map;
}

final _strings = _zh();

String tr(String key, {List<String>? args, Map<String, String>? namedArgs}) {
  var s = _strings[key] ?? (throw StateError('missing string $key'));
  for (final a in args ?? const <String>[]) {
    s = s.replaceFirst('{}', a);
  }
  namedArgs?.forEach((k, v) => s = s.replaceAll('{$k}', v));
  return s;
}

class FakeGateway implements ReminderGateway {
  FakeGateway({this.allowed = true, this.failSchedule = false});

  bool allowed;
  bool failSchedule;
  int cancels = 0;
  final scheduled = <({int id, DateTime at, String title, String body})>[];

  @override
  Future<bool> permissionGranted() async => allowed;

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled.clear();
  }

  @override
  Future<void> schedule({
    required int id,
    required DateTime at,
    required String title,
    required String body,
  }) async {
    if (failSchedule) throw StateError('no');
    scheduled.add((id: id, at: at, title: title, body: body));
  }
}

const _rhythmWhy = FindingExplanation(
  translationKey: 'explain_stride_cv_up',
  args: {'value': '5.1', 'baseline': '3.0', 'diff': '2.1', 'weeks': '1'},
);

MissionPlan _plan({bool weak = true, FindingExplanation? why = _rhythmWhy}) =>
    MissionPlan(
      day: '2026-12-03',
      source: MissionPlanSource.rule,
      items: [
        const MissionPlanItem('foot_check'),
        if (weak)
          MissionPlanItem('rhythm', focus: FocusArea.rhythm, why: why)
        else
          const MissionPlanItem('fish'),
        const MissionPlanItem('quiz'),
      ],
    );

void main() {
  group('reminderTimes', () {
    test('before the time: today comes first', () {
      final t = reminderTimes(DateTime(2026, 12, 2, 8, 30), 9 * 60);
      expect(t.first, DateTime(2026, 12, 2, 9));
      expect(t.length, reminderDaysAhead);
      expect(t[1], DateTime(2026, 12, 3, 9));
    });

    test('at or after the time: tomorrow comes first', () {
      expect(
        reminderTimes(DateTime(2026, 12, 2, 9), 9 * 60).first,
        DateTime(2026, 12, 3, 9),
      );
      expect(
        reminderTimes(DateTime(2026, 12, 2, 21, 5), 9 * 60).first,
        DateTime(2026, 12, 3, 9),
      );
    });

    test('a chosen time and a month end', () {
      final t = reminderTimes(DateTime(2026, 12, 30, 22), 7 * 60 + 45, days: 3);
      expect(t, [
        DateTime(2026, 12, 31, 7, 45),
        DateTime(2027, 1, 1, 7, 45),
        DateTime(2027, 1, 2, 7, 45),
      ]);
    });
  });

  group('ReminderSettings', () {
    test('round trip, and anything unreadable gives the defaults', () {
      const s = ReminderSettings(
        enabled: true,
        minutes: 7 * 60 + 30,
        asked: true,
      );
      expect(ReminderSettings.decode(s.encode()), s);
      expect(ReminderSettings.decode(null), const ReminderSettings());
      expect(ReminderSettings.decode('nope'), const ReminderSettings());
      expect(
        ReminderSettings.decode('{"enabled":true,"minutes":99999}').minutes,
        defaultReminderMinutes,
      );
      expect(const ReminderSettings().enabled, isFalse);
      expect(const ReminderSettings().minutes, 540);
    });
  });

  group('reminderMessageFor / renderReminder', () {
    test('a weak spot: short game name and one plain sentence, no figures', () {
      final m = reminderMessageFor(_plan());
      expect(m.gameId, 'rhythm');
      expect(m.isPlain, isFalse);
      final text = renderReminder(m, tr);
      expect(text.title, '今天建議練：節奏踩踩');
      expect(text.body, '這週步伐節奏比較不穩，玩一局練練看');
      expect('${text.title}${text.body}', isNot(contains('主要依據')));
      expect('${text.title}${text.body}', isNot(matches(RegExp(r'[0-9%]'))));
    });

    test('the same line whether or not the numbers were available', () {
      expect(
        renderReminder(reminderMessageFor(_plan(why: null)), tr),
        renderReminder(reminderMessageFor(_plan()), tr),
      );
    });

    test('every weak spot has a plain, figure-free line for card and push', () {
      for (final a in FocusArea.values) {
        for (final key in [a.cardLineKey, a.pushBodyKey]) {
          expect(tr(key), isNot(matches(RegExp(r'[0-9%]'))), reason: key);
          expect(tr(key), isNotEmpty);
        }
      }
    });

    test('no weak spot: the missions are ready', () {
      final m = reminderMessageFor(_plan(weak: false));
      expect(m.isPlain, isTrue);
      final text = renderReminder(m, tr);
      expect(text.title, '今天的任務排好了');
      expect(text.body, '打開銀足看看今天要玩什麼');
    });

    test(
      'no wording that is treatment, diagnosis or advice to see a doctor',
      () {
        const banned = ['治療', '診斷', '處方', '風險', '就醫', '醫師', '疾病'];
        for (final key in [
          'push_title_focus',
          'push_title_plain',
          'push_body_plain',
          'reminder_ask_title',
          'reminder_ask_body',
          'reminder_on',
          'explain_effective',
          for (final a in FocusArea.values) ...[
            'effect_area_${_snake(a.name)}',
            a.cardLineKey,
            a.pushBodyKey,
          ],
        ]) {
          for (final word in banned) {
            expect(tr(key), isNot(contains(word)), reason: '$key $word');
          }
        }
      },
    );
  });

  group('syncReminders', () {
    final now = DateTime(2026, 12, 2, 20);
    Future<ReminderSyncResult> run(
      FakeGateway g,
      ReminderSettings s, {
      bool weak = true,
    }) => syncReminders(
      gateway: g,
      settings: s,
      now: now,
      planFor: (_) => _plan(weak: weak),
      tr: tr,
    );

    test(
      'on and allowed: seven days at the chosen time, ids in a row',
      () async {
        final g = FakeGateway();
        final r = await run(
          g,
          const ReminderSettings(enabled: true, minutes: 8 * 60),
        );
        expect(r, ReminderSyncResult.scheduled);
        expect(g.scheduled.length, reminderDaysAhead);
        expect(g.scheduled.first.at, DateTime(2026, 12, 3, 8));
        expect(
          [for (final s in g.scheduled) s.id],
          [for (var i = 0; i < reminderDaysAhead; i++) reminderIdBase + i],
        );
        expect(g.scheduled.first.title, startsWith('今天建議練：'));
      },
    );

    test('no weak spot: the plain line is scheduled', () async {
      final g = FakeGateway();
      await run(g, const ReminderSettings(enabled: true), weak: false);
      expect(g.scheduled.first.title, '今天的任務排好了');
    });

    test('off: everything old is cancelled and nothing is scheduled', () async {
      final g = FakeGateway();
      await run(g, const ReminderSettings(enabled: true));
      expect(g.scheduled, isNotEmpty);
      final r = await run(g, const ReminderSettings());
      expect(r, ReminderSyncResult.off);
      expect(g.scheduled, isEmpty);
    });

    test('on but the system does not allow it: nothing is scheduled', () async {
      final g = FakeGateway(allowed: false);
      final r = await run(g, const ReminderSettings(enabled: true));
      expect(r, ReminderSyncResult.notAllowed);
      expect(g.scheduled, isEmpty);
    });

    test('a phone that refuses to schedule ends quietly', () async {
      final g = FakeGateway(failSchedule: true);
      final r = await run(g, const ReminderSettings(enabled: true));
      expect(r, ReminderSyncResult.notAllowed);
    });

    test('changing the time replaces the old ones', () async {
      final g = FakeGateway();
      await run(g, const ReminderSettings(enabled: true, minutes: 9 * 60));
      await run(g, const ReminderSettings(enabled: true, minutes: 10 * 60));
      expect(g.scheduled.length, reminderDaysAhead);
      expect(g.scheduled.every((s) => s.at.hour == 10), isTrue);
    });
  });
}

String _snake(String camel) =>
    camel.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
