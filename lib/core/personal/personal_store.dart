import 'dart:convert';

import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/personal/online_quantile_norm.dart';
import 'package:silversole/core/personal/personal_head.dart';

/// Phone-side persistence of the per-wearer state (nothing leaves the phone):
/// the percentile estimator under [LocalSavableKey.personalNorm] and the
/// personalised head under [LocalSavableKey.personalHead]. An empty string
/// means "nothing saved" (SharedPreferences wrapper has no remove).
///
/// Versioning: the head's saved state carries the id of the base model its
/// prototypes belong to (`activity_cnn_v1`...). When the app ships a new base
/// model with another id, [loadHead] finds a different id, ignores the old
/// state and returns false, so a personalisation never meets weights it was
/// not made for. The next [saveHead] overwrites it. The estimator does not
/// depend on the model (it only describes the wearer's sensors), so it
/// survives model updates; [resetAll] clears both.
class PersonalStore {
  PersonalStore({
    Future<String?> Function(LocalSavableKey key)? read,
    Future<void> Function(LocalSavableKey key, String value)? write,
  }) : _read = read ?? loadLocalValue,
       _write = write ?? saveLocalValue;

  final Future<String?> Function(LocalSavableKey key) _read;
  final Future<void> Function(LocalSavableKey key, String value) _write;

  /// Not measured on a real sole yet: a raw channel value below [defaultLo]
  /// reads 0 and above [defaultHi] reads 1 while the wearer is still
  /// 「校正中」. Replace with numbers taken from real insoles before wiring up.
  static const List<double> defaultLo = [0, 0, 0];
  static const List<double> defaultHi = [2000, 2000, 2000];

  OnlineQuantileNorm newNorm() =>
      OnlineQuantileNorm(defaultLo: defaultLo, defaultHi: defaultHi);

  /// The saved estimator, or a fresh one (calibrating) if none / unreadable.
  Future<OnlineQuantileNorm> loadNorm() async {
    final s = await _read(LocalSavableKey.personalNorm);
    if (s == null || s.isEmpty) return newNorm();
    try {
      return OnlineQuantileNorm.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return newNorm();
    }
  }

  Future<void> saveNorm(OnlineQuantileNorm norm) =>
      _write(LocalSavableKey.personalNorm, jsonEncode(norm.toJson()));

  /// Restores the saved state into [head] (which carries the current base
  /// model id). False = nothing usable saved; [head] is left as it was.
  Future<bool> loadHead(PersonalHead head) async {
    final s = await _read(LocalSavableKey.personalHead);
    if (s == null || s.isEmpty) return false;
    try {
      return head.loadState(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return false;
    }
  }

  Future<void> saveHead(PersonalHead head) =>
      _write(LocalSavableKey.personalHead, jsonEncode(head.stateToJson()));

  /// 重設個人化: forgets the estimator and the head.
  Future<void> resetAll(PersonalHead? head) async {
    head?.reset();
    await _write(LocalSavableKey.personalNorm, '');
    await _write(LocalSavableKey.personalHead, '');
  }
}
