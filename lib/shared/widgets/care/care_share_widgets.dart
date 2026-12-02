import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/care_providers.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/friends/friend_widgets.dart';

/// The tick box on the "join this centre" sheet: share my walking record with
/// this centre's caregivers. Off until ticked.
class CareShareCheckbox extends StatelessWidget {
  const CareShareCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(AppPaletteT2.cardRadius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          spacing: AppSpacing.md,
          children: [
            Transform.scale(
              scale: 1.5,
              child: Checkbox(
                value: value,
                onChanged: (v) => onChanged(v ?? false),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'care_share_title'.tr(),
                    style: context.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'care_share_hint'.tr(),
                    style: context.textTheme.titleLarge?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On the centre's page: the same choice as a switch, any time, with what is
/// shared, who sees it, how to stop and how long it is kept.
class CareShareSwitch extends ConsumerWidget {
  const CareShareSwitch({super.key, required this.orgId});

  final String orgId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shares = ref.watch(myCareSharesProvider);
    final on = shares.value?[orgId] ?? false;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.base),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'care_share_switch'.tr(),
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Transform.scale(
                scale: 1.2,
                child: Switch(
                  value: on,
                  onChanged: shares.hasValue
                      ? (v) async {
                          final ok = await setCareShare(ref, orgId, v);
                          if (!ok) showFriendMessage('care_share_failed'.tr());
                        }
                      : null,
                ),
              ),
            ],
          ),
          Text(
            on ? 'care_share_on'.tr() : 'care_share_off'.tr(),
            style: context.textTheme.titleLarge,
          ),
          for (final k in const [
            'care_privacy_what',
            'care_privacy_who',
            'care_privacy_stop',
            'care_privacy_keep',
          ])
            Text(
              k.tr(),
              style: context.textTheme.titleLarge?.copyWith(
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
