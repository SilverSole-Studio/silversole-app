import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';

String fitnessSexLabel(FitnessSex s) => switch (s) {
  FitnessSex.male => 'fit_sex_male'.tr(),
  FitnessSex.female => 'fit_sex_female'.tr(),
  FitnessSex.undisclosed => 'fit_sex_undisclosed'.tr(),
};

/// Birth year and sex, both optional, with the note that they stay on this
/// phone. Used on 「我的」 and in the sheet the norm line opens.
class FitnessProfileEditor extends ConsumerWidget {
  const FitnessProfileEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(fitnessProfileProvider);
    final notifier = ref.read(fitnessProfileProvider.notifier);
    final maxYear = FitnessProfile.maxBirthYear(clock.now().year);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        // 2026-12-03 user：同齡參考範圍一開始就要填（不再標「選填」；性別可選「不想說」）。
        Text('fit_profile_title'.tr(), style: context.textTheme.titleMedium),
        DropdownMenu<int?>(
          // Rebuilt when the saved value arrives or changes.
          key: ValueKey(profile.birthYear),
          expandedInsets: EdgeInsets.zero,
          label: Text('fit_profile_birth_year'.tr()),
          initialSelection: profile.birthYear,
          menuHeight: 320,
          dropdownMenuEntries: [
            DropdownMenuEntry<int?>(
              value: null,
              label: 'fit_profile_not_set'.tr(),
            ),
            for (var y = maxYear; y >= FitnessProfile.minBirthYear; y--)
              DropdownMenuEntry<int?>(value: y, label: '$y'),
          ],
          onSelected: notifier.setBirthYear,
        ),
        Text(
          'fit_profile_sex'.tr(),
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
        SegmentedButton<FitnessSex>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            for (final s in FitnessSex.values)
              ButtonSegment(
                value: s,
                label: Text(
                  fitnessSexLabel(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          selected: {?profile.sex},
          onSelectionChanged: (s) => notifier.setSex(s.firstOrNull),
        ),
        Text(
          'fit_profile_hint'.tr(),
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The editor in a bottom sheet. With [ask], it is the first-time prompt on
/// the report page: a line saying why, and a 好了 button.
Future<void> showFitnessProfileSheet(BuildContext context, {bool ask = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            if (ask)
              Text(
                'fit_profile_ask'.tr(),
                style: sheetContext.textTheme.titleMedium,
              ),
            const FitnessProfileEditor(),
            if (ask)
              FilledButton(
                key: const Key('fit_profile_done'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: Text('fit_profile_done'.tr()),
              ),
          ],
        ),
      ),
    ),
  );
}
