import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/data/save_service.dart';

/// Whether the wearer agreed that their gait and foot-pressure figures, with
/// name and account removed, may be used to improve the analysis and build
/// same-age reference ranges (user 2026-12-03). Separate from the AI consent
/// and off until ticked; nothing is uploaded on it yet.
class DataImproveConsentNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return await loadLocalValue(LocalSavableKey.dataImproveConsent) == 'yes';
    } catch (_) {
      return false;
    }
  }

  Future<void> set(bool value) async {
    state = AsyncData(value);
    try {
      await saveLocalValue(
        LocalSavableKey.dataImproveConsent,
        value ? 'yes' : 'no',
      );
    } catch (_) {
      // Kept in memory only.
    }
  }
}

final dataImproveConsentProvider =
    AsyncNotifierProvider<DataImproveConsentNotifier, bool>(
      DataImproveConsentNotifier.new,
    );
