import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/data/save_service.dart';
import 'package:silversole/core/missions/ai_mission_client.dart';

/// Whether the AI features (daily missions, weekly gait sentence) may use
/// Claude at all: [Constants.aiMissions],
/// off in debug builds too. With it off nothing about AI shows and the server
/// is never called.
final aiMissionsEnabledProvider = Provider<bool>((ref) => Constants.aiMissions);

/// The wearer's answer to "may the app send my numbers to have AI write for
/// me?" — one answer for both AI features, the daily missions and the weekly
/// gait sentence. [unset] until they have answered once.
enum AiMissionsConsent {
  unset,
  yes,
  no;

  /// [unset] for nothing or anything this app did not write.
  static AiMissionsConsent decode(String? raw) =>
      AiMissionsConsent.values.asNameMap()[raw] ?? unset;
}

/// The saved [AiMissionsConsent]. Loaded from the phone; a stored value that
/// cannot be read counts as unset, so the wearer is asked again rather than
/// assumed to have agreed.
///
/// The answer lives under `ai_features_consent`. It replaced
/// `ai_missions_consent`, which was an answer to the missions-only text; the
/// list of what is sent has grown since (the weekly gait summary), so:
/// - an old "no" is carried over, because someone who said no is not asked
///   again for something they did not agree to;
/// - an old "yes" counts as unset and is asked again once, with the new page,
///   because they never saw the new item. (Release builds had the whole AI
///   feature switched off until now, so this only touches test builds.)
class AiMissionsConsentNotifier extends AsyncNotifier<AiMissionsConsent> {
  @override
  Future<AiMissionsConsent> build() async {
    try {
      final current = AiMissionsConsent.decode(
        await loadLocalValue(LocalSavableKey.aiFeaturesConsent),
      );
      if (current != AiMissionsConsent.unset) return current;
      final legacy = AiMissionsConsent.decode(
        await loadLocalValue(LocalSavableKey.aiMissionsConsent),
      );
      return legacy == AiMissionsConsent.no
          ? AiMissionsConsent.no
          : AiMissionsConsent.unset;
    } catch (_) {
      return AiMissionsConsent.unset;
    }
  }

  /// Takes effect at once; when the phone cannot save it, it holds for this
  /// run only and the wearer is asked again next time.
  Future<void> set(AiMissionsConsent value) async {
    state = AsyncData(value);
    try {
      await saveLocalValue(LocalSavableKey.aiFeaturesConsent, value.name);
    } catch (_) {
      // Kept in memory only.
    }
  }
}

final aiMissionsConsentProvider =
    AsyncNotifierProvider<AiMissionsConsentNotifier, AiMissionsConsent>(
      AiMissionsConsentNotifier.new,
    );

/// The client the plan asks. Replaced by a fake in tests.
final aiMissionClientProvider = Provider<AiMissionClient>(
  (ref) => const SupabaseAiMissionClient(),
);
