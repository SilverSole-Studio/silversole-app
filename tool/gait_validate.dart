import 'dart:convert';
import 'dart:io';

import 'package:silversole/core/gait/bout_filter.dart';
import 'package:silversole/core/gait/gait_recording.dart';
import 'package:silversole/core/gait/step_detector.dart';

/// Runs the app's real gait detection over recordings and prints, per file,
/// every contact it keeps — for checking against a reference answer
/// (silversole-ml `scripts/validate_gait.py`). Detection logic is untouched.
///
///     dart run tool/gait_validate.dart rec1.json rec2.json > out.json
///
/// Per file: `steps` is what [replayGaitRecording] (the GaitTracker the app
/// uses) reports; `feet` lists, for each foot, the raw contact count and the
/// contacts the bout filter lets through as `[startMs, endMs, strideMs]`
/// (times relative to the first sample; strideMs is null at a bout's start).
/// `raw` lists every contact the detector reports before the bout filter, as
/// `[startMs, endMs]`.
void main(List<String> paths) {
  final out = <String, Object?>{};
  for (final path in paths) {
    final text = File(path).readAsStringSync();
    final replay = replayGaitRecording(text);
    if (replay == null) {
      stderr.writeln('$path: not a gait recording');
      continue;
    }
    final samples = (jsonDecode(text) as Map)['samples'] as List;
    final t0 = (samples.first as List)[0] as int;
    final feet = <String, Object?>{};
    for (final foot in ['left', 'right']) {
      final detector = StepDetector();
      final bouts = BoutFilter();
      var raw = 0;
      final kept = <List<int?>>[];
      final rawList = <List<int>>[];
      for (final row in samples) {
        final r = row as List;
        if (r[2] != foot) continue;
        final at = DateTime.fromMillisecondsSinceEpoch(r[0] as int);
        final contact = detector.add(at, [
          r[3] as int,
          r[4] as int,
          r[5] as int,
        ]);
        if (contact == null) continue;
        raw++;
        rawList.add([
          contact.start.millisecondsSinceEpoch - t0,
          contact.end.millisecondsSinceEpoch - t0,
        ]);
        for (final b in bouts.add(contact)) {
          kept.add([
            b.contact.start.millisecondsSinceEpoch - t0,
            b.contact.end.millisecondsSinceEpoch - t0,
            b.stride?.inMilliseconds,
          ]);
        }
      }
      feet[foot] = {'raw_contacts': raw, 'raw': rawList, 'contacts': kept};
    }
    final name = path.split(RegExp(r'[\\/]')).last.replaceAll('.json', '');
    out[name] = {
      'samples': replay.samples,
      'raw_contacts_tracker': replay.rawContacts,
      'steps': replay.day.steps,
      'walking_ms': replay.day.walkingMs,
      'feet': feet,
    };
  }
  stdout.writeln(jsonEncode(out));
}
