import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/fitness/norms.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/widgets/fitness/fitness_profile_editor.dart';

String fitnessBandLabel(NormBand b) => switch (b) {
  NormBand.low => 'fit_band_low'.tr(),
  NormBand.typical => 'fit_band_typical'.tr(),
  NormBand.high => 'fit_band_high'.tr(),
};

/// The one line under a result: 同齡參考範圍 偏低／一般／偏高, or why there
/// is none. Tapping the "fill in" line opens the profile sheet.
class FitnessNormLine extends ConsumerWidget {
  const FitnessNormLine({super.key, required this.test, required this.value});

  final FitnessTest test;
  final double value;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final norms = ref.watch(fitnessNormsProvider).value ?? FitnessNorms.empty;
    final profile = ref.watch(fitnessProfileProvider);
    final lookup = norms.lookup(
      test: test,
      value: value,
      age: ref.watch(fitnessAgeProvider),
      sex: profile.sex,
    );
    final style = context.textTheme.titleMedium;
    switch (lookup.status) {
      case NormStatus.compared:
        return Text(
          'fit_norm_label'.tr(args: [fitnessBandLabel(lookup.band!)]),
          style: style?.copyWith(color: context.accent),
          textAlign: TextAlign.center,
        );
      case NormStatus.needProfile:
        return InkWell(
          onTap: () => showFitnessProfileSheet(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'fit_norm_need_profile'.tr(),
              style: style?.copyWith(
                color: context.accent,
                decoration: TextDecoration.underline,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        );
      case NormStatus.skipped:
        return Text(
          'fit_norm_skipped'.tr(),
          style: style,
          textAlign: TextAlign.center,
        );
      case NormStatus.noNorm:
        return Text(
          'fit_norm_none'.tr(),
          style: style,
          textAlign: TextAlign.center,
        );
      case NormStatus.selfOnly:
        return Text(
          'fit_norm_self_only'.tr(),
          style: style,
          textAlign: TextAlign.center,
        );
    }
  }
}
