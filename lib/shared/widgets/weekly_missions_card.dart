import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/missions/weekly_missions.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/weekly_missions_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';

/// 本週任務 for the looks other than the mascot one (which draws its own, in
/// `home_body_t2.dart`): the five goals of the week and the three chests of
/// gold, drawn with the look's own card and colours ([AppCard] styles itself
/// per theme). user 2026-12-04：其他外觀也加週任務.
class WeeklyMissionsCard extends ConsumerWidget {
  const WeeklyMissionsCard({super.key, this.showTitle = true});

  static const cardKey = Key('weekly-missions');

  /// Whether the card carries its own 本週任務 heading; off where the look
  /// puts a section heading above it.
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(weeklyProgressProvider);
    final opened = ref.watch(walletGrantsProvider);
    final scheme = context.colorScheme;
    final done = week.doneGoals;
    final total = WeeklyGoal.values.length;

    return AppCard(
      key: cardKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTitle) ...[
            Text('weekly_mission'.tr(), style: context.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  'missions_done_count'.tr(args: ['$done', '$total']),
                  style: context.textTheme.titleMedium,
                ),
              ),
              Text(
                'weekly_reset_hint'.tr(),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: done / total,
              minHeight: 12,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              for (var i = 0; i < weeklyChests.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _Chest(
                    index: i,
                    ready: week.openable.contains(i),
                    opened: opened.has(WalletGrant.chestId(week.week, i)),
                    left: weeklyChests[i].goals - done,
                    onOpen: () => openWeeklyChest(context, ref, week, i),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          for (final g in WeeklyGoal.values)
            _GoalLine(goal: g, have: week.have[g] ?? 0),
        ],
      ),
    );
  }
}

/// Opens chest [chest] of [week] and says what was in it. Shared by every
/// look's weekly board.
Future<void> openWeeklyChest(
  BuildContext context,
  WidgetRef ref,
  WeeklyProgress week,
  int chest,
) async {
  final ok = await ref.read(walletGrantsProvider.notifier).open(week, chest);
  if (!ok || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Image.asset('assets/mascot-assets/fx/fx_coin.webp', height: 72),
      title: Text(
        'weekly_chest_got_title'.tr(args: ['${weeklyChests[chest].gold}']),
        textAlign: TextAlign.center,
      ),
      content: Text('weekly_chest_got_body'.tr(), textAlign: TextAlign.center),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('friends_got_it'.tr()),
        ),
      ],
    ),
  );
}

class _Chest extends StatelessWidget {
  const _Chest({
    required this.index,
    required this.ready,
    required this.opened,
    required this.left,
    required this.onOpen,
  });

  final int index;
  final bool ready;
  final bool opened;
  final int left;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final canOpen = ready && !opened;
    final chest = weeklyChests[index];
    final fg = canOpen ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      button: canOpen,
      child: Material(
        color: canOpen
            ? scheme.primary
            : opened
            ? scheme.secondaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: canOpen ? onOpen : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Column(
              children: [
                Icon(
                  opened ? LucideIcons.coins : LucideIcons.gift,
                  size: 28,
                  color: ready ? fg : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 4),
                Text(
                  'weekly_chest_gold'.tr(args: ['${chest.gold}']),
                  style: context.textTheme.titleSmall?.copyWith(color: fg),
                  maxLines: 1,
                ),
                Text(
                  opened
                      ? 'weekly_chest_opened'.tr()
                      : ready
                      ? 'weekly_chest_ready'.tr()
                      : 'weekly_chest_need'.tr(args: ['$left']),
                  style: context.textTheme.bodySmall?.copyWith(
                    color: fg,
                    fontWeight: canOpen ? FontWeight.w800 : null,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalLine extends StatelessWidget {
  const _GoalLine({required this.goal, required this.have});

  final WeeklyGoal goal;
  final int have;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final done = have >= goal.need;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            done ? LucideIcons.circleCheck : LucideIcons.circle,
            size: 24,
            color: done ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              goal.labelKey.tr(args: ['${goal.need}']),
              style: context.textTheme.titleMedium?.copyWith(
                color: done ? scheme.onSurfaceVariant : scheme.onSurface,
              ),
            ),
          ),
          Text(
            '$have／${goal.need}',
            style: context.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
