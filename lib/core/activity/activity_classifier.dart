import 'dart:convert';

import 'package:silversole/core/activity/activity_features.dart';

/// What the wearer is doing, as far as the model can tell.
enum Activity { sit, stand, walk, upstairs, downstairs }

/// A small random forest read from `assets/models/activity_v1.json`.
///
/// The model was trained on 17 young women (Ren et al., PeerJ 2020,
/// doi:10.7717/peerj.10170; Zenodo 10.5281/zenodo.4050390; CC BY 4.0,
/// https://creativecommons.org/licenses/by/4.0/), so expect lower accuracy
/// for people over 65. Not wired into any screen yet.
class ActivityClassifier {
  ActivityClassifier._(this.classes, this._trees);

  factory ActivityClassifier.fromJson(String json) {
    final m = jsonDecode(json) as Map<String, dynamic>;
    final names = (m['classes'] as List).cast<String>();
    final trees = [
      for (final t in m['trees'] as List)
        _Tree(
          feature: (t['f'] as List).cast<int>(),
          threshold: [for (final x in t['t'] as List) (x as num).toDouble()],
          left: (t['l'] as List).cast<int>(),
          right: (t['r'] as List).cast<int>(),
          value: [
            for (final row in t['v'] as List)
              [for (final p in row as List) (p as num).toDouble()],
          ],
        ),
    ];
    return ActivityClassifier._(names, trees);
  }

  /// Class names in the order [probabilities] returns them.
  final List<String> classes;
  final List<_Tree> _trees;

  /// Class probabilities (mean of the trees' leaf distributions).
  List<double> probabilities(List<double> features) {
    final p = List<double>.filled(classes.length, 0);
    for (final tree in _trees) {
      final leaf = tree.leaf(features);
      for (var c = 0; c < p.length; c++) {
        p[c] += leaf[c];
      }
    }
    return [for (final v in p) v / _trees.length];
  }

  /// Most likely activity for one window of the two soles' 0–1 channels.
  Activity classify(List<List<double>> left, List<List<double>> right) {
    final p = probabilities(activityFeatures(left, right));
    var best = 0;
    for (var i = 1; i < p.length; i++) {
      if (p[i] > p[best]) best = i;
    }
    return Activity.values.byName(classes[best]);
  }
}

class _Tree {
  const _Tree({
    required this.feature,
    required this.threshold,
    required this.left,
    required this.right,
    required this.value,
  });

  final List<int> feature;
  final List<double> threshold;
  final List<int> left;
  final List<int> right;
  final List<List<double>> value;

  List<double> leaf(List<double> x) {
    var n = 0;
    while (left[n] != -1) {
      n = x[feature[n]] <= threshold[n] ? left[n] : right[n];
    }
    return value[n];
  }
}
