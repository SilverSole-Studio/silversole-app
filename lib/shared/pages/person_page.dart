import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/active_aging/aa_repository.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/care_providers.dart';
import 'package:silversole/shared/providers/friends_provider.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/widgets/friends/friend_widgets.dart';
import 'package:silversole/core/app_icon/app_icon_choice.dart';
import 'package:silversole/shared/pages/app_icon_page.dart';
import 'package:silversole/shared/pages/theme_picker_page.dart';
import 'package:silversole/shared/providers/theme_variant_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/settings_row.dart';
import 'package:silversole/shared/widgets/fitness/fitness_profile_editor.dart';
import '../providers/auth_provider.dart';

class PersonPage extends ConsumerStatefulWidget {
  const PersonPage({super.key});

  @override
  ConsumerState<PersonPage> createState() => _PersonPageState();
}

/// 我的 (user 2026-12-04：照業界整理): the profile card, the insoles, 銀足樂齡
/// and 照護站 when they apply, the look, and 設定 for everything else.
class _PersonPageState extends ConsumerState<PersonPage> {
  void goToLogin() => context.push('/sign-in');

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authUserProvider);
    final settings = ref.watch(settingsProvider);
    final isSignedIn = user != null;
    final variant = ref.watch(themeVariantProvider);
    final isMascot = variant == AppThemeVariant.mascot;
    final scheme = context.colorScheme;
    final myDevice = settings.preferredDevice;
    final profile = ref.watch(myFriendProfileProvider).value;
    final nickname = profile?.nickname?.trim();
    final hasNickname = nickname != null && nickname.isNotEmpty;
    final aaActive = ref.watch(activeAgingEnabledProvider);
    // 銀足照護站: only an account on some org's caregiver list sees the row.
    final careVisible = isSignedIn && ref.watch(careEntryVisibleProvider);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: Text('person'.tr(), style: context.textTheme.titleLarge),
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
            // 出生年、性別併進這張（user 12/4：不要大卡片、卡片一樣大、業界會整合）：
            // 名字下面一行摘要，點整張卡打開填寫視窗。
            AppCard(
              tint: true,
              onTap: () => showFitnessProfileSheet(context),
              child: Row(
                children: [
                  if (profile != null && hasNickname)
                    FriendAvatar(
                      preset: profile.avatarPreset,
                      photoPath: profile.photoPath,
                      size: 64,
                    )
                  else
                    isMascot
                        ? Image.asset(
                            'assets/mascot-assets/happy.webp',
                            height: 72,
                            fit: BoxFit.contain,
                          )
                        : Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.user,
                              size: 28,
                              color: scheme.primary,
                            ),
                          ),
                  const SizedBox(width: AppSpacing.base),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.xs,
                      children: [
                        Text(
                          hasNickname
                              ? nickname
                              : (user?.email ?? 'not_signed_in'.tr()),
                          style: context.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          _profileLine(ref.watch(fitnessProfileProvider)),
                          style: context.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),

            SettingsGroup(
              title: 'my_insoles'.tr(),
              children: [
                SettingsRow(
                  icon: LucideIcons.footprints,
                  title: 'my_devices'.tr(),
                  subtitle: myDevice?.name ?? 'not_binding'.tr(),
                  showChevron: true,
                  onTap: () => context.push('/my-devices'),
                ),
              ],
            ),
            // 銀足樂齡（2026-11-16 user：入口直接打開，不要邀請碼）：登入的人都看得到、
            // 點了直接進；沒登入點了先去登入（場次存在自己的帳號）。被公司停權的帳號
            // 伺服器回 not active，這列就不出現。
            if (Constants.activeAgingOnSupabase && (aaActive || !isSignedIn))
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: LucideIcons.activity,
                    title: 'aa_title'.tr(),
                    showChevron: true,
                    onTap: () => isSignedIn
                        ? context.push('/active-aging')
                        : context.push('/sign-in'),
                  ),
                ],
              ),
            if (careVisible)
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: LucideIcons.heart,
                    title: 'care_title'.tr(),
                    showChevron: true,
                    onTap: () => context.push('/care'),
                  ),
                ],
              ),
            if (!isSignedIn)
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: LucideIcons.logIn,
                    title: 'sign_in'.tr(),
                    showChevron: true,
                    onTap: goToLogin,
                  ),
                ],
              ),
            // 主題和 App 圖示放同一張卡（user 12/4）。Light or dark comes with
            // the look; there is no separate dark-mode switch.
            SettingsGroup(
              title: 'appearance'.tr(),
              merged: true,
              children: [
                SettingsRow(
                  icon: LucideIcons.palette,
                  title: 'switch_theme'.tr(),
                  subtitle: themeNameKey(variant).tr(),
                  showChevron: true,
                  onTap: () => context.push('/themes'),
                ),
                SettingsRow(
                  icon: LucideIcons.smartphone,
                  title: 'app_icon'.tr(),
                  subtitle:
                      (ref.watch(appIconChoiceProvider).value ??
                              AppIconChoice.standard)
                          .nameKey
                          .tr(),
                  showChevron: true,
                  onTap: () => context.push('/app-icon'),
                ),
              ],
            ),
            SettingsGroup(
              children: [
                SettingsRow(
                  icon: LucideIcons.settings,
                  title: 'settings'.tr(),
                  showChevron: true,
                  onTap: () => context.push('/settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 「1950 年生・女」, or the ask when neither is filled.
String _profileLine(FitnessProfile p) {
  final parts = [
    if (p.birthYear case final y?) 'profile_born'.tr(args: ['$y']),
    if (p.sex case final s? when s != FitnessSex.undisclosed)
      fitnessSexLabel(s),
  ];
  return parts.isEmpty ? 'profile_fill'.tr() : parts.join('・');
}
