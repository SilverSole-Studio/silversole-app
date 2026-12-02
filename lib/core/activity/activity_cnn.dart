import 'package:silversole/core/ml/conv_net.dart';

/// What the wearer is doing, as far as [ActivityCnn] can tell. [other] is
/// everything the model was not taught to name (jogging, running, cycling,
/// walking uphill, fidgeting on the spot…).
enum ActivityLabel { sit, stand, walk, upstairs, downstairs, other }

/// 1-D CNN activity recogniser (`assets/models/activity_cnn_v1.json`), the
/// deep-learning counterpart of the random forest in `activity_classifier.dart`.
///
/// Input is the same 2 s window at 50 Hz (100 frames) of the two soles' three
/// 0–1 channels (ch0 medial forefoot, ch1 lateral forefoot, ch2 heel), already
/// normalised per wearer.
///
/// Trained on Zenodo 4050390 (Ren et al., PeerJ 2020, doi:10.7717/peerj.10170;
/// 17 young women) and Zenodo 19662017 (Insole-GAITRite dataset, adults),
/// both CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), so expect
/// lower accuracy for people over 65. Not wired into any screen yet.
class ActivityCnn {
  ActivityCnn._(this._net, this.classes);

  factory ActivityCnn.fromJson(String json) {
    final net = ConvNet.fromJson(json);
    final names = (net.meta['classes'] as List).cast<String>();
    return ActivityCnn._(net, names);
  }

  static const int window = 100;

  final ConvNet _net;

  /// Class names in the order [probabilities] returns them.
  final List<String> classes;

  /// Class probabilities for one window; [left] and [right] are 100 frames of
  /// `[ch0, ch1, ch2]`.
  List<double> probabilities(
    List<List<double>> left,
    List<List<double>> right,
  ) {
    if (left.length != window || right.length != window) {
      throw ArgumentError('a window is $window frames');
    }
    final x = <List<double>>[
      for (var c = 0; c < 3; c++) [for (final f in left) f[c]],
      for (var c = 0; c < 3; c++) [for (final f in right) f[c]],
    ];
    return _net.run(x);
  }

  ActivityLabel classify(List<List<double>> left, List<List<double>> right) {
    final p = probabilities(left, right);
    var best = 0;
    for (var i = 1; i < p.length; i++) {
      if (p[i] > p[best]) best = i;
    }
    return ActivityLabel.values.byName(classes[best]);
  }
}
