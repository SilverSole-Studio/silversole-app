import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/pages/care/care_station_page.dart';
import 'package:silversole/shared/providers/care_providers.dart';
import 'package:silversole/shared/widgets/app_card.dart';

/// `/care/member` — one resident: the last 14 days of walking minutes, the
/// three status words against their own usual, and the AI's weekly sentence.
class CareMemberPage extends ConsumerWidget {
  const CareMemberPage({super.key, required this.orgId, required this.userId});

  final String orgId;
  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(careMemberWeekProvider((orgId, userId)));
    final data = week.value;
    return Scaffold(
      backgroundColor: context.careBackground,
      appBar: AppBar(
        backgroundColor: context.careBackground,
        title: Text(
          data?.nickname ?? 'care_title'.tr(),
          style: context.textTheme.headlineSmall,
        ),
      ),
      body: SafeArea(
        child: data == null
            ? Center(
                child: week.hasError
                    ? Text(
                        'care_error'.tr(),
                        style: context.textTheme.titleLarge,
                      )
                    : const CircularProgressIndicator(),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.base,
                  AppSpacing.sm,
                  AppSpacing.base,
                  AppSpacing.xxl,
                ),
                children: [
                  Row(
                    spacing: AppSpacing.md,
                    children: [
                      CareAvatar(name: data.nickname, size: 64),
                      Expanded(
                        child: Text(
                          'care_last_sync'.tr(args: [_ago(data.lastSyncAt)]),
                          style: context.textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.base),
                  if (data.aiLine != null) ...[
                    AppCard(
                      tint: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpacing.sm,
                        children: [
                          Text(
                            'care_ai_title'.tr(),
                            style: context.textTheme.titleMedium?.copyWith(
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            data.aiLine!,
                            style: context.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.base),
                  ],
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.md,
                      children: [
                        Text(
                          'care_detail_14'.tr(),
                          style: context.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        _Bars(days: data.fourteen),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.base),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.md,
                      children: [
                        Text(
                          'care_detail_states'.tr(),
                          style: context.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        _StateRow('care_item_steps'.tr(), data.stepsState),
                        _StateRow('care_item_rhythm'.tr(), data.rhythm),
                        _StateRow('care_item_balance'.tr(), data.balance),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  static String _ago(DateTime? at) {
    final a = careAgo(at, clock.now());
    return a.n == 0 ? a.key.tr() : a.key.tr(args: ['${a.n}']);
  }
}

class _StateRow extends StatelessWidget {
  const _StateRow(this.label, this.state);

  final String label;
  final SummaryState state;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (state) {
      SummaryState.better => ('care_state_better'.tr(), AppPalette.success),
      SummaryState.same => ('care_state_same'.tr(), AppPalette.success),
      SummaryState.worse => ('care_state_worse'.tr(), AppPalette.alert),
      SummaryState.oneFoot => (
        'care_state_one_foot'.tr(),
        context.colorScheme.outlineVariant,
      ),
      SummaryState.pending => (
        'care_state_pending'.tr(),
        context.colorScheme.outlineVariant,
      ),
    };
    return Row(
      spacing: AppSpacing.md,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: context.colorScheme.outline, width: 2),
          ),
        ),
        Expanded(child: Text(label, style: context.textTheme.titleLarge)),
        Text(
          text,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// 14 bars of walking minutes, the oldest on the left; a day with no record
/// is a thin grey stub, a day with a possible fall is red.
class _Bars extends StatelessWidget {
  const _Bars({required this.days});

  final List<CareDay?> days;

  @override
  Widget build(BuildContext context) {
    final maxMinutes = days.fold<int>(
      30,
      (m, d) => d != null && d.activeMinutes > m ? d.activeMinutes : m,
    );
    final scheme = context.colorScheme;
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 4,
        children: [
          for (final d in days)
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (d != null)
                    Text(
                      '${d.activeMinutes}',
                      style: const TextStyle(fontSize: 11),
                    ),
                  const SizedBox(height: 2),
                  Container(
                    height: d == null
                        ? 4
                        : (d.activeMinutes / maxMinutes * 110).clamp(6, 110),
                    decoration: BoxDecoration(
                      color: d == null
                          ? scheme.outlineVariant
                          : d.falls > 0
                          ? AppPalette.alert
                          : AppPalette.success,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
