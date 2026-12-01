import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/data/save_service.dart';

/// Whether the one AI feature left, the weekly gait sentence, may be used at
/// all: [Constants.aiMissions] (the name is from when the daily missions were
/// written by AI too; they are not any more, the AI coach picks them on the
/// phone and sends nothing). Off in debug builds too. With it off nothing
/// about AI shows and the server is never called.
final aiMissionsEnabledProvider = Provider<bool>((ref) => Constants.aiMissions);

/// The wearer's answer to "may the app send three words about my week to have
/// AI write one sentence?" — the weekly gait sentence. [unset] until they have
/// answered once.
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
/// `ai_missions_consent`, which was an answer to the missions-only text, so:
/// - an old "no" is carried over, because someone who said no is not asked
///   again for something they did not agree to;
/// - an old "yes" counts as unset and is asked again once, with the new page,
///   because what it agreed to (daily missions written by AI) is gone and what
///   is sent now is something else. (Release builds had the whole AI feature
///   switched off until now, so this only touches test builds.)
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
