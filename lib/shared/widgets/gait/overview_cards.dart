import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:silversole/core/gait/mobility_grade.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/gait/overview_period.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/widgets/theme_two/mascot_card.dart';

/// 總覽的步數卡：大數字（每天平均幾步）、跟前一段比的一句白話、一張長條圖
/// （虛線＝平均，點長條看那天／那週／那月的數字）。
///
/// user 2026-12-03：趨勢圖不夠直覺，照業界（Apple 健康、Fitbit）的做法。
class OverviewStepsCard extends StatelessWidget {
  const OverviewStepsCard({super.key, required this.summary});

  static const cardKey = Key('overview-steps');

  final OverviewSummary summary;

  @override
  Widget build(BuildContext context) {
    final muted = _pal(context).inkMuted;
    final avg = summary.avgSteps;
    return MascotCard(
      key: cardKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'overview_steps_title'.tr(),
            style: context.textTheme.titleMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 4),
          if (avg == null)
            Text('overview_no_data'.tr(), style: context.textTheme.titleMedium)
          else ...[
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: NumberFormat.decimalPattern().format(avg),
                    style: context.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: _pal(context).ink,
                    ),
                  ),
                  TextSpan(
                    text: ' ${'overview_steps_unit'.tr()}',
                    style: context.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            if (_compare() case final line?) ...[
              const SizedBox(height: 2),
              Text(line, style: context.textTheme.titleMedium),
            ],
            const SizedBox(height: 4),
            Text(
              'overview_worn_days'.tr(args: ['${summary.wornDays}']),
              style: context.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(height: 180, child: _StepsBars(summary: summary)),
          const SizedBox(height: 8),
          Text(
            'overview_bars_hint_${summary.range.name}'.tr(),
            style: context.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  /// 「比前 7 天多走 8%」；差不到 3% 算差不多；前一段沒資料就不講。
  String? _compare() {
    final pct = summary.stepsChangePct;
    if (pct == null) return null;
    final prev = 'overview_prev_${summary.range.name}'.tr();
    if (pct.abs() < 3) return 'overview_steps_same'.tr(args: [prev]);
    return (pct > 0 ? 'overview_steps_more' : 'overview_steps_less').tr(
      args: [prev, '${pct.abs()}'],
    );
  }
}

/// The bar chart. A tap keeps that bar's number up until another bar or the
/// same one is tapped: a tooltip that shows only while the finger is down is
/// gone before an elder has read it.
class _StepsBars extends StatefulWidget {
  const _StepsBars({required this.summary});

  final OverviewSummary summary;

  @override
  State<_StepsBars> createState() => _StepsBarsState();
}

class _StepsBarsState extends State<_StepsBars> {
  int? _picked;

  @override
  void didUpdateWidget(_StepsBars old) {
    super.didUpdateWidget(old);
    if (old.summary.range != widget.summary.range) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final bars = summary.bars;
    final top = bars.fold<int>(0, (m, b) => math.max(m, b.steps ?? 0));
    // A round ceiling a little above the tallest bar.
    // Steps of 2,000 so the middle gridline is a round thousand.
    final maxY = top == 0 ? 2000.0 : ((top * 1.15) / 2000).ceil() * 2000.0;
    final width = switch (summary.range) {
      OverviewRange.week => 22.0,
      OverviewRange.month => 6.0,
      OverviewRange.quarter => 14.0,
      OverviewRange.year => 14.0,
    };
    final fmt = NumberFormat.decimalPattern();
    final ink = _pal(context).ink;
    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxY,
        borderData: FlBorderData(
          show: true,
          border: Border(bottom: BorderSide(color: ink, width: 1.5)),
        ),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: maxY / 2,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: _pal(context).inkFaint, strokeWidth: 1),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            if (summary.avgSteps case final avg?)
              HorizontalLine(
                y: avg.toDouble(),
                color: _pal(context).goldDeep,
                strokeWidth: 2,
                dashArray: const [6, 4],
              ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              interval: maxY / 2,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  fmt.format(v.round()),
                  softWrap: false,
                  style: context.textTheme.bodySmall,
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= bars.length) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  child: Text(
                    bars[i].label,
                    style: context.textTheme.bodySmall,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                  ),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          handleBuiltInTouches: false,
          touchCallback: (event, response) {
            if (event is! FlTapUpEvent) return;
            final i = response?.spot?.touchedBarGroupIndex;
            setState(() => _picked = i == null || i == _picked ? null : i);
          },
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => ink,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (group, _, rod, _) {
              final b = bars[group.x];
              final when = switch (summary.range) {
                OverviewRange.year => '${b.start.year}/${b.start.month}',
                OverviewRange.quarter => 'overview_week_of'.tr(
                  args: ['${b.start.month}/${b.start.day}'],
                ),
                _ => '${b.start.month}/${b.start.day}',
              };
              final value = b.steps == null
                  ? 'overview_bar_none'.tr()
                  : '${fmt.format(b.steps)} ${'overview_steps_unit'.tr()}';
              return BarTooltipItem(
                '$when\n$value',
                TextStyle(
                  color: _pal(context).card,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              );
            },
          ),
        ),
        barGroups: [
          for (var i = 0; i < bars.length; i++)
            BarChartGroupData(
              x: i,
              showingTooltipIndicators: i == _picked ? const [0] : const [],
              barRods: [
                BarChartRodData(
                  toY: (bars[i].steps ?? 0).toDouble(),
                  // 最後一根（今天／這週／這個月）用金色標出來。
                  color: i == bars.length - 1
                      ? _pal(context).gold
                      : _pal(context).safe,
                  width: width,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(width / 3),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 總覽的走路狀況：每個指標一列，名字、數字、一句白話（變好了／差不多／
/// 弱一點），不打 A～E 分數，也不畫小曲線（user 12/3：趨勢圖不夠直覺）。
class OverviewMetricsCard extends StatelessWidget {
  const OverviewMetricsCard({super.key, required this.summary});

  static const cardKey = Key('overview-metrics');

  final OverviewSummary summary;

  static const _nameKeys = {
    MobilityMetric.cadence: 'gait_metric_cadence',
    MobilityMetric.symmetry: 'gait_metric_symmetry',
    MobilityMetric.strideVariation: 'gait_metric_stride_cv',
    MobilityMetric.doubleSupport: 'gait_metric_double_support',
  };

  @override
  Widget build(BuildContext context) {
    final muted = _pal(context).inkMuted;
    return MascotCard(
      key: cardKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'overview_metrics_title'.tr(),
            style: context.textTheme.titleMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 6),
          if (summary.metrics.isEmpty)
            Text('overview_no_data'.tr(), style: context.textTheme.bodyLarge)
          else
            for (final m in summary.metrics) ...[
              const SizedBox(height: 10),
              _MetricLine(
                name: _nameKeys[m.metric]!.tr(),
                value: _value(m),
                move: m.move,
                prev: 'overview_prev_${summary.range.name}'.tr(),
              ),
            ],
          const SizedBox(height: 14),
          Text(
            'mobility_disclaimer'.tr(),
            style: context.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  static String _value(OverviewMetric m) => switch (m.metric) {
    MobilityMetric.cadence => 'overview_cadence_value'.tr(
      args: [m.value.round().toString()],
    ),
    _ => '${(m.value * 100).round()}%',
  };
}

class _MetricLine extends StatelessWidget {
  const _MetricLine({
    required this.name,
    required this.value,
    required this.move,
    required this.prev,
  });

  final String name;
  final String value;
  final OverviewMove? move;
  final String prev;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (move) {
      OverviewMove.better => (_pal(context).safe, Icons.arrow_circle_up),
      OverviewMove.worse => (_pal(context).flame, Icons.error_outline),
      _ => (_pal(context).inkMuted, Icons.remove_circle_outline),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: context.textTheme.titleMedium),
              if (move != null)
                Row(
                  children: [
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'overview_move_${move!.name}'.tr(args: [prev]),
                        style: context.textTheme.bodyMedium?.copyWith(
                          color: _pal(context).ink,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Text(
          value,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// The colours these cards use: the mascot look's own, or the same roles
/// taken from the colour scheme in the other looks (user 12/4：每個外觀都要
/// 對齊), so the cards read in the dark looks too.
class _Pal {
  const _Pal({
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.card,
    required this.gold,
    required this.goldDeep,
    required this.safe,
    required this.flame,
  });

  final Color ink, inkMuted, inkFaint, card, gold, goldDeep, safe, flame;
}

_Pal _pal(BuildContext context) {
  final m = Theme.of(context).extension<MascotColors>();
  if (m != null) {
    return _Pal(
      ink: m.ink,
      inkMuted: m.inkMuted,
      inkFaint: m.inkFaint,
      card: m.card,
      gold: m.gold,
      goldDeep: m.goldDeep,
      safe: m.safe,
      flame: m.flame,
    );
  }
  final s = Theme.of(context).colorScheme;
  return _Pal(
    ink: s.onSurface,
    inkMuted: s.onSurfaceVariant,
    inkFaint: s.outlineVariant,
    card: s.surface,
    gold: s.primary,
    goldDeep: s.tertiary,
    safe: s.primary.withValues(alpha: 0.45),
    flame: s.error,
  );
}
