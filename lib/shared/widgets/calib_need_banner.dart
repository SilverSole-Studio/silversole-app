import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/sole_calibration_provider.dart';

/// One line asking for the one-minute stand when a connected sole was never
/// calibrated or no longer fits its calibration ([soleCalibNeedProvider]);
/// nothing otherwise. A tap starts the stand. For the looks other than the
/// mascot one, whose foot-check card says it in its own hint line.
class CalibNeedBanner extends ConsumerWidget {
  const CalibNeedBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final need = ref.watch(soleCalibNeedProvider);
    if (need == SoleCalibNeed.none) return const SizedBox.shrink();
    final scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Material(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.push('/foot-check'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Icon(LucideIcons.info, color: scheme.onErrorContainer),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    need == SoleCalibNeed.first
                        ? 'stand_calib_need_first'.tr()
                        : 'stand_calib_need_again'.tr(),
                    style: context.textTheme.titleMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                Icon(LucideIcons.chevronRight, color: scheme.onErrorContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
