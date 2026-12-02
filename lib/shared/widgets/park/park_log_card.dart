import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/park/park_log.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/park_log_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/gait/gait_charts.dart';

/// Opens 公園晨操 the way a daily mission opens its game.
void openParkGame(BuildContext context) {
  GoRouter.of(context).push(
    '/game-webview',
    extra: {
      'url': '${Constants.gameUrl}game/park/',
      'title': 'park_game_title'.tr(),
      'closeOnLeavePath': true,
    },
  );
}

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// `yyyy-MM-dd` as `M/d`.
String _shortDate(String date) {
  final d = DateTime.parse(date);
  return '${d.month}/${d.day}';
}

/// 晨操紀錄 on the report tab: what 公園晨操 last got from the player, with the
/// last 30 days as a small line. One widget for every look ([AppCard] draws
/// itself per theme). A tap opens the game. No scores or grades.
class ParkLogCard extends ConsumerWidget {
  const ParkLogCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ParkSummary.of(
      ref.watch(parkLogProvider),
      today: clock.now(),
    );
    final text = context.textTheme;
    final muted = context.colorScheme.onSurfaceVariant;

    Widget row(String label, String value, String? date) => Row(
      children: [
        Expanded(child: Text(label, style: text.bodyMedium)),
        Text(value, style: text.titleMedium),
        if (date != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Text(_shortDate(date), style: text.bodySmall?.copyWith(color: muted)),
        ],
      ],
    );

    final oneLeg = [
      if (summary.oneLegLeft != null)
        'park_left_sec'.tr(args: [_num(summary.oneLegLeft!)]),
      if (summary.oneLegRight != null)
        'park_right_sec'.tr(args: [_num(summary.oneLegRight!)]),
    ];

    return AppCard(
      onTap: () => openParkGame(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Row(
            spacing: AppSpacing.md,
            children: [
              Icon(LucideIcons.sunrise, size: 28, color: context.accent),
              Expanded(child: Text('park_title'.tr(), style: text.titleMedium)),
              const Icon(LucideIcons.chevronRight),
            ],
          ),
          if (summary.isEmpty)
            Text(
              'park_empty'.tr(),
              key: const ValueKey('park_empty'),
              style: text.bodyMedium?.copyWith(color: muted),
            )
          else ...[
            if (summary.chairStands != null)
              row(
                'park_chair'.tr(),
                'park_times'.tr(args: ['${summary.chairStands}']),
                summary.chairDate,
              ),
            if (summary.chairGain != null)
              Text(
                'park_gain'.tr(args: ['${summary.chairGain}']),
                key: const ValueKey('park_gain'),
                style: text.bodyMedium?.copyWith(color: context.tokens.success),
              ),
            if (oneLeg.isNotEmpty)
              row('park_oneleg'.tr(), oneLeg.join('  '), summary.oneLegDate),
            if (summary.trend.length >= 2) ...[
              Text(
                'park_trend'.tr(),
                style: text.bodySmall?.copyWith(color: muted),
              ),
              SizedBox(
                height: 48,
                child: GaitSparkline(
                  key: const ValueKey('park_trend'),
                  values: summary.trend,
                  color: context.accent,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
