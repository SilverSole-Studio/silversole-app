import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/norms.dart';

/// Birth year and sex, optional, kept on the phone only.
class FitnessProfileNotifier extends Notifier<FitnessProfile> {
  Completer<void> _ready = Completer<void>();

  /// Completes once the saved profile has been read.
  Future<void> get ready => _ready.future;

  @override
  FitnessProfile build() {
    _ready = Completer<void>();
    _load();
    return FitnessProfile.empty;
  }

  Future<void> _load() async {
    try {
      final loaded = await loadFitnessProfile();
      if (!ref.mounted) return;
      state = loaded;
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  Future<void> setBirthYear(int? year) async {
    state = state.copyWith(birthYear: year);
    await saveFitnessProfile(state);
  }

  Future<void> setSex(FitnessSex? sex) async {
    state = state.copyWith(sex: sex);
    await saveFitnessProfile(state);
  }
}

final fitnessProfileProvider =
    NotifierProvider<FitnessProfileNotifier, FitnessProfile>(
      FitnessProfileNotifier.new,
    );

/// This year minus the birth year; null when not filled in.
final fitnessAgeProvider = Provider<int?>(
  (ref) => ref.watch(fitnessProfileProvider).ageIn(clock.now().year),
);

/// The latest [kFitnessResultsKept] results, oldest first.
class FitnessResultsNotifier extends Notifier<List<FitnessResult>> {
  @override
  List<FitnessResult> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    final loaded = await loadFitnessResults();
    if (!ref.mounted) return;
    state = loaded;
  }

  Future<void> add(FitnessResult r) async {
    state = appendFitnessResult(state, r);
    await saveFitnessResults(state);
  }
}

final fitnessResultsProvider =
    NotifierProvider<FitnessResultsNotifier, List<FitnessResult>>(
      FitnessResultsNotifier.new,
    );

final fitnessNormsProvider = FutureProvider<FitnessNorms>(
  (ref) => loadFitnessNorms(),
);
