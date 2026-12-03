import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/active_aging/aa_repository.dart';
import 'package:silversole/core/auth/auth_service.dart';
import 'package:silversole/core/error/error_logger.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/system_font_scale.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/models/list_tile_data_model.dart';
import 'package:silversole/shared/pages/ai_consent_page.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/models/user_identity.dart';
import 'package:silversole/shared/providers/friends_provider.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/providers/subscription_provider.dart';
import 'package:silversole/shared/widgets/build_material_list.dart';
import 'package:silversole/shared/widgets/aa_unlock.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/delete_account_tile.dart';
import 'package:silversole/shared/widgets/privacy_policy_link.dart';
import 'package:silversole/shared/widgets/reminder_settings_rows.dart';
import 'package:silversole/shared/widgets/settings_row.dart';
import 'package:silversole/shared/providers/data_improve_consent_provider.dart';
import '../../core/error/result.dart';
import '../providers/auth_provider.dart';

/// 設定 (user 2026-12-04：「我的」照業界整理，其他收進設定): text size,
/// reminders, privacy and data, the account, sign out, the version.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// True while the account is being deleted.
  bool _deleting = false;

  void goToLogin() => context.push('/sign-in');

  /// Deletes the account (already confirmed by the user), then leaves the app
  /// signed out on the sign-in page. A failure that left the account in place
  /// keeps the session; one that could not be confirmed has signed out anyway
  /// (see [AuthService.deleteAccount]).
  Future<void> deleteAccount() async {
    if (_deleting || ref.read(authUserProvider) == null) return;
    final authService = ref.read(authServiceProvider);
    final user = ref.read(authUserProvider.notifier);
    final router = GoRouter.of(context);
    setState(() => _deleting = true);
    final res = await authService.deleteAccount();
    if (mounted) setState(() => _deleting = false);
    switch (res) {
      case Ok<void>():
        user.setUser(null);
        showMessage('delete_account_success'.tr());
        router.go('/sign-in');
      case Error<void>(error: AccountDeletionUnconfirmed()):
        user.setUser(null);
        showErrorSnakeBar(res.error.toString());
        router.go('/sign-in');
      case Error<void>():
        showErrorSnakeBar(res.error.toString());
    }
  }

  Future<void> signOut() async {
    // Check is signed in
    final user = ref.read(authUserProvider);
    if (user == null) return;

    // Sign out
    final authService = ref.read(authServiceProvider);
    final res = await authService.supabaseSignOut();
    switch (res) {
      case Ok<void>():
        ref.read(authUserProvider.notifier).setUser(null);
        showMessage('sign_out_success'.tr());
      case Error<void>():
        showErrorSnakeBar(res.error.toString());
    }
  }

  String nextIdentity(String? currentValue) {
    return currentValue == UserIdentity.transmitter.value
        ? UserIdentity.observer.value
        : UserIdentity.transmitter.value;
  }

  Future<void> switchIdentity(String? currentValue) async {
    final old = currentValue ?? UserIdentity.transmitter.value;
    ref.read(settingsProvider.notifier).setIdentity(nextIdentity(old));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider);
    final settings = ref.watch(settingsProvider);
    final isSignedIn = user != null;
    final subscribed = ref.watch(subscriptionActiveProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final profile = ref.watch(myFriendProfileProvider).value;
    final nickname = profile?.nickname?.trim();
    final hasNickname = nickname != null && nickname.isNotEmpty;
    final aaActive = ref.watch(activeAgingEnabledProvider);
    // 銀足照護站: only an account on some org's caregiver list sees the row.

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text('settings'.tr(), style: context.textTheme.titleLarge),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.base,
          AppSpacing.sm,
          AppSpacing.base,
          AppSpacing.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xl,
          children: [
            SettingsGroup(
              title: 'general'.tr(),
              children: [
                _ChoiceCard<AppTextSize>(
                  icon: LucideIcons.type,
                  title: 'text_size'.tr(),
                  value: settings.textSize,
                  onChanged: notifier.setTextSize,
                  options: {
                    AppTextSize.normal: 'text_size_normal'.tr(),
                    AppTextSize.large: 'text_size_large'.tr(),
                  },
                ),
                const ReminderSettingsRows(),
              ],
            ),
            // AI 與改進分析的開關（第一次開 App 的「隱私與資料」頁問過，這裡改）。
            SettingsGroup(
              title: 'privacy_data_title'.tr(),
              children: [
                if (ref.watch(aiMissionsEnabledProvider))
                  const _AiFeaturesRow(),
                const _DataImproveRow(),
                SettingsRow(
                  icon: LucideIcons.shieldCheck,
                  title: 'privacy_policy'.tr(),
                  showChevron: true,
                  onTap: () => openPrivacyPolicy(context),
                ),
              ],
            ),
            // 2026-11-01 user：訂閱 149／月、解鎖遊戲兌換站的實物（畫面先做、還沒接金流）
            // 金流接上前不顯示訂閱入口（kSubscriptionOffered）。
            if (kSubscriptionOffered || (isSignedIn && hasNickname))
              SettingsGroup(
                title: 'account'.tr(),
                children: [
                  // The email, once the card above shows the nickname.
                  if (isSignedIn && hasNickname)
                    SettingsRow(
                      icon: LucideIcons.mail,
                      title: 'email'.tr(),
                      subtitle: user.email,
                    ),
                  if (kSubscriptionOffered)
                    SettingsRow(
                      icon: LucideIcons.crown,
                      title: 'subscription'.tr(),
                      subtitle: subscribed
                          ? 'subscription_active'.tr()
                          : 'subscription_price'.tr(
                              args: ['$kSubscriptionMonthlyPrice'],
                            ),
                      showChevron: true,
                      onTap: () => context.push('/subscription'),
                    ),
                ],
              ),
            if (isSignedIn)
              // Plain words for the two ways to use the app; the stored value
              // stays 'transmitter' / 'observer'.
              buildMaterialList(
                context,
                title: 'identity'.tr(),
                raw: [
                  ListTileData.normal(
                    title: (settings.identity ?? UserIdentity.transmitter.value)
                        .tr(),
                    subtitle: 'identity_tap_to_change'.tr(),
                    icon: LucideIcons.userPlus,
                    onClick: () => switchIdentity(settings.identity),
                    needCheck: true,
                    checkTitle: 'switch_identity'.tr(),
                    checkContent: 'change_identity_check_content'.tr(
                      args: [nextIdentity(settings.identity).tr()],
                    ),
                    trailing: true,
                  ),
                ],
              ),
            // Sign out and delete account sit at the very bottom, apart from
            // everyday settings.
            if (isSignedIn)
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: LucideIcons.logOut,
                    title: 'sign_out'.tr(),
                    onTap: signOut,
                  ),
                  DeleteAccountTile(
                    busy: _deleting,
                    onConfirmed: deleteAccount,
                  ),
                ],
              ),
            // The app version. Seven quick taps ask for a 銀足樂齡 code, but only
            // for a signed-in account that does not have the role yet.
            VersionTag(
              onUnlockTap:
                  isSignedIn && Constants.activeAgingOnSupabase && !aaActive
                  ? () => showAaCodeDialog(context)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The AI features switch: on shows the consent page first (so what is sent
/// is always in front of the wearer when they agree), off stops anything being
/// sent. The only AI feature is the weekly sentence. Only in builds with
/// `AI_MISSIONS` on.
class _AiFeaturesRow extends ConsumerWidget {
  const _AiFeaturesRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consent = ref.watch(aiMissionsConsentProvider).value;
    final on = consent == AiMissionsConsent.yes;
    Future<void> toggle(bool value) async {
      if (!value) {
        await ref
            .read(aiMissionsConsentProvider.notifier)
            .set(AiMissionsConsent.no);
        return;
      }
      await askAiConsent(context, ref);
    }

    return SettingsRow(
      icon: LucideIcons.sparkles,
      title: 'ai_features_title'.tr(),
      subtitle: (on ? 'ai_features_on' : 'ai_features_off').tr(),
      onTap: consent == null ? null : () => toggle(!on),
      trailing: Switch(
        key: const Key('ai_features_switch'),
        value: on,
        onChanged: consent == null ? null : toggle,
      ),
    );
  }
}

/// 2026-12-03 user：資料去識別化後用來改進分析、建立同齡參考範圍；
/// 另外勾、預設不勾、可隨時關。
class _DataImproveRow extends ConsumerWidget {
  const _DataImproveRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(dataImproveConsentProvider).value;
    void toggle(bool value) =>
        ref.read(dataImproveConsentProvider.notifier).set(value);
    return SettingsRow(
      icon: LucideIcons.chartLine,
      title: 'data_improve_title'.tr(),
      subtitle: ((on ?? false) ? 'data_improve_on' : 'data_improve_off').tr(),
      onTap: on == null ? null : () => toggle(!on),
      trailing: Switch(
        key: const Key('data_improve_switch'),
        value: on ?? false,
        onChanged: on == null ? null : toggle,
      ),
    );
  }
}

/// A settings card whose value is one of a few choices, shown as a segmented
/// control so the current choice is visible.
class _ChoiceCard<T> extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 24, color: context.colorScheme.onSurface),
              const SizedBox(width: AppSpacing.md),
              Text(title, style: context.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final entry in options.entries)
                ButtonSegment<T>(value: entry.key, label: Text(entry.value)),
            ],
            selected: {value},
            onSelectionChanged: (picked) => onChanged(picked.first),
          ),
        ],
      ),
    );
  }
}
