import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/widgets/app_card.dart';

String fitnessTestName(FitnessTest t) => switch (t) {
  FitnessTest.chairStand => 'fit_test_chair'.tr(),
  FitnessTest.oneLegStand => 'fit_test_oneleg'.tr(),
  FitnessTest.march => 'fit_test_march'.tr(),
};

String fitnessTestDesc(FitnessTest t) => switch (t) {
  FitnessTest.chairStand => 'fit_test_chair_desc'.tr(),
  FitnessTest.oneLegStand => 'fit_test_oneleg_desc'.tr(),
  FitnessTest.march => 'fit_test_march_desc'.tr(),
};

/// A result as text: "12 次" or "8.5 秒".
String fitnessValueText(FitnessTest t, double v) => t == FitnessTest.oneLegStand
    ? 'fit_value_seconds'.tr(args: [v.toStringAsFixed(1)])
    : 'fit_value_times'.tr(args: [v.round().toString()]);

IconData _icon(FitnessTest t) => switch (t) {
  FitnessTest.chairStand => LucideIcons.armchair,
  FitnessTest.oneLegStand => LucideIcons.footprints,
  FitnessTest.march => LucideIcons.activity,
};

/// `/fitness` — the three mini tests, each with its last result.
class FitnessHubPage extends ConsumerWidget {
  const FitnessHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final results = ref.watch(fitnessResultsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('fit_title'.tr(), style: context.textTheme.titleLarge),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.base),
          children: [
            Text('fit_hub_intro'.tr(), style: context.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.base),
            for (final t in FitnessTest.values) ...[
              _TestCard(
                test: t,
                last: latestFitnessResult(results, t),
                onTap: () => context.push('/fitness/${t.wire}'),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ],
        ),
      ),
    );
  }
}

class _TestCard extends StatelessWidget {
  const _TestCard({
    required this.test,
    required this.last,
    required this.onTap,
  });

  final FitnessTest test;
  final FitnessResult? last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = last;
    return AppCard(
      onTap: onTap,
      child: Row(
        spacing: AppSpacing.md,
        children: [
          Icon(_icon(test), size: 32, color: context.accent),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xs,
              children: [
                Text(
                  fitnessTestName(test),
                  style: context.textTheme.titleMedium,
                ),
                Text(
                  fitnessTestDesc(test),
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  l == null
                      ? 'fit_not_tested'.tr()
                      : 'fit_last_in_list'.tr(
                          args: [fitnessValueText(test, l.value)],
                        ),
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.accent,
                  ),
                ),
              ],
            ),
          ),
          const Icon(LucideIcons.chevronRight),
        ],
      ),
    );
  }
}
