import 'package:silversole/core/ml/conv_net.dart';

/// One foot-on-ground interval found by [GaitTcn], in seconds from the first
/// frame of the series that was analysed.
class StanceInterval {
  const StanceInterval(this.start, this.end);
  final double start;
  final double end;

  @override
  String toString() => 'StanceInterval($start–$end)';
}

/// Per-frame "foot is in a walking stance" probability from one sole's three
/// FSRs, by a small dilated 1-D convolutional network
/// (`assets/models/gait_tcn_v1.json`). It is the learned alternative to the
/// rule-based `StepDetector`; it is **not** used by the app yet.
///
/// Input is 50 Hz, ch0 medial forefoot / ch1 lateral forefoot / ch2 heel,
/// normalised per wearer to 0–1. Trained on Zenodo 19662017 (Insole-GAITRite
/// dataset, CC BY 4.0, https://creativecommons.org/licenses/by/4.0/) with the
/// GAITRite walkway as the answer.
class GaitTcn {
  GaitTcn._(
    this._net,
    this.threshold,
    this.fillGapFrames,
    this.minContactFrames,
  );

  factory GaitTcn.fromJson(String json) {
    final net = ConvNet.fromJson(json);
    final post = net.meta['postprocess'] as Map;
    return GaitTcn._(
      net,
      (net.meta['threshold'] as num).toDouble(),
      post['fill_gap_frames'] as int,
      post['min_contact_frames'] as int,
    );
  }

  static const double sampleRate = 50;

  final ConvNet _net;
  final double threshold;
  final int fillGapFrames;
  final int minContactFrames;

  /// Stance probability per frame; [x] is `[ch0, ch1, ch2]` each of length T.
  List<double> stanceProbability(List<List<double>> x) => _net.run(x);

  /// Thresholds [probability], closes gaps of up to [fillGapFrames] frames and
  /// drops intervals shorter than [minContactFrames] (0.2 s, the rule
  /// detector's minimum contact).
  List<StanceInterval> contacts(List<double> probability) {
    final segs = <List<int>>[];
    var i = 0;
    final n = probability.length;
    while (i < n) {
      if (probability[i] > threshold) {
        var j = i;
        while (j < n && probability[j] > threshold) {
          j++;
        }
        if (segs.isNotEmpty && i - segs.last[1] <= fillGapFrames) {
          segs.last[1] = j;
        } else {
          segs.add([i, j]);
        }
        i = j;
      } else {
        i++;
      }
    }
    return [
      for (final s in segs)
        if (s[1] - s[0] >= minContactFrames)
          StanceInterval(s[0] / sampleRate, s[1] / sampleRate),
    ];
  }
}
