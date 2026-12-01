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

/// Finds the small basis line under the band.
const fitnessNormBasisKey = ValueKey('fitness_norm_basis');

/// "依據：嘉義社區長者常模（Healthcare 2024），同齡女性 65–69 歲中位數 17 次",
/// every part read from [norm].
String fitnessNormBasis(FitnessNorm norm) {
  final cite = norm.citation;
  final source = cite == null
      ? 'fit_norm_src_plain'.tr()
      : (norm.isChiayi ? 'fit_norm_src_chiayi' : 'fit_norm_src_generic').tr(
          args: [cite],
        );
  final median = norm.p50 == norm.p50.roundToDouble()
      ? norm.p50.round().toString()
      : norm.p50.toStringAsFixed(1);
  return 'fit_norm_basis'.tr(
    args: [
      source,
      (norm.sex == FitnessSex.male
              ? 'fit_norm_sex_male'
              : 'fit_norm_sex_female')
          .tr(),
      '${norm.ageMin}',
      '${norm.ageMax}',
      (norm.unit == 'count' ? 'fit_value_times' : 'fit_value_seconds').tr(
        args: [median],
      ),
    ],
  );
}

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
        final norm = lookup.norm;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'fit_norm_label'.tr(args: [fitnessBandLabel(lookup.band!)]),
              style: style?.copyWith(color: context.accent),
              textAlign: TextAlign.center,
            ),
            if (norm != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  fitnessNormBasis(norm),
                  key: fitnessNormBasisKey,
                  style: context.textTheme.bodySmall?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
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
