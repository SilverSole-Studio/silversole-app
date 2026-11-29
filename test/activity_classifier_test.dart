import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/core/activity/activity_classifier.dart';
import 'package:silversole/core/activity/activity_features.dart';

List<List<double>> _rows(Object? v) => [
  for (final r in v as List) [for (final x in r as List) (x as num).toDouble()],
];

List<double> _nums(Object? v) => [
  for (final x in v as List) (x as num).toDouble(),
];

void main() {
  final fixtures =
      jsonDecode(
            File('test/fixtures/activity_fixtures.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final model = File('assets/models/activity_v1.json').readAsStringSync();
  final cases = (fixtures['cases'] as List).cast<Map<String, dynamic>>();

  test('feature names match the Python side', () {
    expect(
      activityFeatureNames,
      (fixtures['feature_names'] as List).cast<String>(),
    );
  });

  test('features equal the Python values within 1e-6', () {
    for (final c in cases) {
      final got = activityFeatures(_rows(c['left']), _rows(c['right']));
      final want = _nums(c['features']);
      expect(got.length, want.length);
      for (var i = 0; i < want.length; i++) {
        expect(
          got[i],
          closeTo(want[i], 1e-6),
          reason: '${c['label']} ${activityFeatureNames[i]}',
        );
      }
    }
  });

  test('probabilities equal the Python values within 1e-6', () {
    final clf = ActivityClassifier.fromJson(model);
    for (final c in cases) {
      final got = clf.probabilities(
        activityFeatures(_rows(c['left']), _rows(c['right'])),
      );
      final want = _nums(c['probs']);
      for (var i = 0; i < want.length; i++) {
        expect(
          got[i],
          closeTo(want[i], 1e-6),
          reason: '${c['label']} class $i',
        );
      }
    }
  });

  test('classify picks the labelled class on most fixture windows', () {
    final clf = ActivityClassifier.fromJson(model);
    var right = 0;
    for (final c in cases) {
      final a = clf.classify(_rows(c['left']), _rows(c['right']));
      if (a.name == c['label']) right++;
    }
    expect(right, greaterThanOrEqualTo(cases.length - 2));
  });
}
