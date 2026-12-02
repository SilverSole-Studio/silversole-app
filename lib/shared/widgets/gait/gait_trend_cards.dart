import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/gait/weekly_trend.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/models/gait_analysis_data.dart';
import 'package:silversole/shared/providers/weekly_summary_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/gait/gait_charts.dart';
import 'package:silversole/shared/widgets/gait/gait_topic_sheet.dart';

/// Week-by-week trends inside the gait tab's own 4-week / 12-week switch: the
/// same six measures as one kind of card, over the last [weeks] weeks.
///
/// Every point is one whole week. The grey band is the wearer's own usual
/// range (the median of earlier weeks, a step either side — the thresholds the
/// status words use); a line that leaves it is a change. The week still
/// running is a hollow dot on a dashed segment. Each card keeps its ⓘ, which
/// opens the same help sheet as before.
class GaitWeeklyTrendCards extends ConsumerWidget {
  const GaitWeeklyTrendCards({super.key, required this.weeks});

  final int weeks;

  static String cardKey(TrendMetric m) => 'gait-trend-card-${m.name}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(weeklyTrendsProvider(weeks));
    final muted = context.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.base,
      children: [
        for (final card in cards)
          TrendCardView(key: ValueKey(cardKey(card.metric)), card: card),
        if (cards.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [
              Text(
                'weekly_trend_footer'.tr(),
                style: context.textTheme.bodySmall?.copyWith(color: muted),
              ),
              Text(
                'weekly_trend_open_point'.tr(),
                style: context.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
      ],
    );
  }
}

/// One metric's card: name and ⓘ on the left, this week's figure and its
/// status word on the right, the line under them. Every metric is drawn the
/// same way.
class TrendCardView extends StatelessWidget {
  const TrendCardView({super.key, required this.card});

  final TrendCard card;

  /// The help sheet each card's ⓘ opens — the ones the gait tab already has.
  static const _topics = {
    TrendMetric.dailySteps: GaitTopic.steps,
    TrendMetric.cadence: GaitTopic.cadence,
    TrendMetric.walkingMinutes: GaitTopic.steps,
    TrendMetric.strideVariation: GaitTopic.variation,
    TrendMetric.symmetry: GaitTopic.symmetry,
    TrendMetric.doubleSupport: GaitTopic.doubleSupport,
  };

  static const _nameKeys = {
    TrendMetric.dailySteps: 'gait_metric_daily_steps',
    TrendMetric.cadence: 'gait_metric_cadence',
    TrendMetric.walkingMinutes: 'gait_metric_walk_minutes',
    TrendMetric.strideVariation: 'gait_metric_stride_cv',
    TrendMetric.symmetry: 'gait_metric_symmetry',
    TrendMetric.doubleSupport: 'gait_metric_double_support',
  };

  static const _unitKeys = {
    TrendMetric.dailySteps: 'gait_unit_steps',
    TrendMetric.cadence: 'gait_unit_spm',
    TrendMetric.walkingMinutes: 'gait_unit_min',
    TrendMetric.strideVariation: 'gait_unit_percent',
    TrendMetric.symmetry: 'gait_unit_percent',
    TrendMetric.doubleSupport: 'gait_unit_percent',
  };

  /// Status words by direction: better, same, worse.
  static const _stateKeys = {
    TrendMetric.dailySteps: [
      'weekly_state_more',
      'weekly_state_same',
      'weekly_state_less',
    ],
    TrendMetric.walkingMinutes: [
      'weekly_state_more',
      'weekly_state_same',
      'weekly_state_less',
    ],
    TrendMetric.cadence: [
      'weekly_state_faster',
      'weekly_state_same',
      'weekly_state_slower',
    ],
    TrendMetric.strideVariation: [
      'weekly_state_steadier',
      'weekly_state_same',
      'weekly_state_less_steady',
    ],
    TrendMetric.symmetry: [
      'weekly_state_more_even',
      'weekly_state_same',
      'weekly_state_gap_bigger',
    ],
    TrendMetric.doubleSupport: [
      'weekly_state_shorter',
      'weekly_state_same',
      'weekly_state_longer',
    ],
  };

  /// Snap size of the y range, in the card's own units.
  static const _steps = {
    TrendMetric.dailySteps: 500.0,
    TrendMetric.cadence: 5.0,
    TrendMetric.walkingMinutes: 5.0,
    TrendMetric.strideVariation: 0.5,
    TrendMetric.symmetry: 2.0,
    TrendMetric.doubleSupport: 2.0,
  };

  static String stateKey(TrendMetric m, TrendState s) => switch (s) {
    TrendState.better => _stateKeys[m]![0],
    TrendState.same => _stateKeys[m]![1],
    TrendState.worse => _stateKeys[m]![2],
    TrendState.pending => 'weekly_trend_pending',
  };

  String _figure(double v) => switch (card.metric) {
    TrendMetric.dailySteps => NumberFormat.decimalPattern().format(v.round()),
    TrendMetric.cadence || TrendMetric.walkingMinutes => v.round().toString(),
    _ => v.toStringAsFixed(1),
  };

  /// The line's color in each look: ink on the mascot's cream, mint on the
  /// dashboard, ink blue on paper, the brand blue otherwise — all from the
  /// looks' own palettes.
  Color _lineColor(BuildContext context) => switch (context.variant) {
    AppThemeVariant.mascot => context.mascot.ink,
    AppThemeVariant.dashboard => context.tokens.success,
    AppThemeVariant.journal => AppPaletteC.ink,
    _ => context.colorScheme.primary,
  };

  Color _stateColor(BuildContext context) => switch (card.state) {
    TrendState.better => context.tokens.success,
    TrendState.worse => context.tokens.dataOrange,
    _ => context.colorScheme.onSurfaceVariant,
  };

  @override
  Widget build(BuildContext context) {
    final metric = card.metric;
    final muted = context.colorScheme.onSurfaceVariant;
    final stateColor = _stateColor(context);
    final usual = card.usual;
    final half = card.halfBand;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        _nameKeys[metric]!.tr(),
                        style: context.textTheme.titleMedium,
                      ),
                    ),
                    GaitTopicButton(topic: _topics[metric]!),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: AppSpacing.xs,
                children: [
                  if (card.latest != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _figure(card.latest!),
                          style: context.textTheme.headlineMedium.bold,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _unitKeys[metric]!.tr(),
                          style: context.textTheme.labelLarge?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: stateColor.withValues(alpha: 0.14),
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      child: Text(
                        stateKey(metric, card.state).tr(),
                        style: context.textTheme.labelLarge?.copyWith(
                          color:
                              card.state == TrendState.pending ||
                                  card.state == TrendState.same
                              ? muted
                              : stateColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            height: 110,
            child: card.hasLine
                ? GaitTrendChart(
                    values: card.values,
                    color: _lineColor(context),
                    step: _steps[metric]!,
                    openLast: card.openLast,
                    showBottomTitles: false,
                    showGrid: false,
                    reference: usual == null || half == null
                        ? null
                        : GaitReferenceBand(
                            value: usual,
                            uncertainty: half,
                            label: '',
                            showLine: false,
                          ),
                  )
                : Center(
                    child: Text(
                      'weekly_trend_pending'.tr(),
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: muted,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
