import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/coach/focus_plain.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/missions/mission_plan.dart';
import 'package:silversole/core/missions/rule_planner.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/game_activity_provider.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';
import 'package:silversole/shared/providers/mission_plan_provider.dart';
import 'package:silversole/shared/providers/reminder_provider.dart';
import 'package:silversole/shared/widgets/coach/coach_card_view.dart';

/// Opens the "daily missions" sheet (the home FAB's mission action).
Future<void> showDailyMissionsBottomSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const DailyMissionsSheet(),
  );
}

/// A single daily mission, as the sheet draws it.
class _Mission {
  const _Mission({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.completed = false,
    this.onGo,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// Already done → shows the "done" pill instead of a button.
  final bool completed;

  /// Tapped from the gray "go" button on an incomplete mission. Null when
  /// [completed].
  final VoidCallback? onGo;

  /// The coach's full main basis (the wearer's own figures), shown when the
  /// (i) button is tapped; null when the mission has none.
  final String? detail;
}

/// The icon of each mission in [MissionCatalog].
const _missionIcons = <String, IconData>{
  MissionCatalog.footCheck: LucideIcons.scanLine,
  'walkgroup': LucideIcons.users,
  'bike': LucideIcons.bike,
  'canoe': LucideIcons.ship,
  'fish': LucideIcons.fish,
  'ski': LucideIcons.snowflake,
  'hop': LucideIcons.footprints,
  'rhythm': LucideIcons.music,
  'quiz': LucideIcons.circleQuestionMark,
  'pool': LucideIcons.circleDot,
  MissionCatalog.laojie: LucideIcons.landmark,
};

/// Bottom-sheet body listing today's missions. Incomplete missions show a gray
/// "go" button that routes to where the mission is done (no reward amount —
/// there are no rewards); completed ones show a "done" pill.
///
/// Which missions are listed is today's [MissionPlan]
/// ([todayMissionPlanProvider]): picked from the wearer's own record the first
/// time the sheet opens that day, then kept. A mission is done only when the
/// app itself recorded it: a foot check finished today ([lastFootCheckProvider])
/// or a round of that very game the game page reported today
/// ([gameActivityProvider]). There is no walking mission here: the app has no
/// pedometer of its own to count it with.
///
/// A mission the AI coach picked for a weak spot shows its "main basis" under
/// the title (the wearer's own numbers, fixed sentences, no language model),
/// and a game that has worked for this wearer before says so.
///
/// The first time the sheet is opened it also asks, once, whether to remind
/// the wearer every morning ([ReminderSettingsNotifier]); a no is never asked
/// again, the switch in Settings stays.
class DailyMissionsSheet extends ConsumerStatefulWidget {
  const DailyMissionsSheet({super.key});

  @override
  ConsumerState<DailyMissionsSheet> createState() => _DailyMissionsSheetState();
}

class _DailyMissionsSheetState extends ConsumerState<DailyMissionsSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askFirstTime());
  }

  /// The first time the sheet opens: asks whether to send a reminder every
  /// morning. Closing the dialog any other way than a button leaves it
  /// unanswered and it is asked again next time; the system's own permission
  /// prompt follows only after a yes.
  Future<void> _askFirstTime() async {
    final settings = await ref.read(reminderSettingsProvider.future);
    if (!mounted || settings.asked) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('reminder_ask_dialog'),
        title: Text('reminder_ask_title'.tr()),
        content: Text('reminder_ask_body'.tr()),
        actions: [
          TextButton(
            key: const Key('reminder_ask_no'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('reminder_ask_no'.tr()),
          ),
          FilledButton(
            key: const Key('reminder_ask_yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('reminder_ask_yes'.tr()),
          ),
        ],
      ),
    );
    if (yes == null || !mounted) return;
    final notifier = ref.read(reminderSettingsProvider.notifier);
    if (yes) {
      await notifier.enable();
    } else {
      await notifier.declineFirstAsk();
    }
  }

  /// The line under a mission still to do: for a weak spot the coach found, one
  /// plain sentence with no figures (and, for a game that worked before, one
  /// more fixed line), else the plain default. The numbers behind it are in
  /// [_Mission.detail], opened by the (i) button.
  String _subtitle(MissionPlanItem item, {required bool isCheck}) {
    final focus = item.focus;
    if (focus != null) {
      final line = focus.cardLineKey.tr();
      return item.proven
          ? '$line\n${'explain_effective'.tr(args: [_areaShort(focus).tr()])}'
          : line;
    }
    return item.reason ??
        (isCheck
            ? 'mission_measure_subtitle'.tr()
            : 'mission_game_subtitle'.tr());
  }

  _Mission _mission(
    BuildContext context,
    MissionPlanItem item, {
    required DateTime today,
    required bool done,
  }) {
    final id = item.id;
    final isCheck = id == MissionCatalog.footCheck;
    final title = MissionCatalog.titleKey(id).tr();
    return _Mission(
      icon: _missionIcons[id] ?? LucideIcons.circle,
      title: title,
      // A finished row says so, whatever the plan wrote; the AI's reason is
      // for the missions still to do.
      subtitle: done
          ? 'mission_done'.tr()
          : _subtitle(item, isCheck: isCheck),
      completed: done,
      detail: done || item.why == null ? null : explanationText(item.why!),
      onGo: done
          ? null
          : () {
              final router = GoRouter.of(context);
              Navigator.of(context).pop();
              if (isCheck) {
                router.push('/foot-check');
              } else {
                router.push(
                  '/game-webview',
                  extra: {
                    'url':
                        '${Constants.gameUrl}${MissionCatalog.gamePath(id, today)}',
                    'title': title,
                    // A finished game's "back to the town" leaves this game:
                    // close the page and land back on the home screen.
                    'closeOnLeavePath': true,
                  },
                );
              }
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final footCheck = ref.watch(lastFootCheckProvider);
    final activity = ref.watch(gameActivityProvider);
    final today = clock.now();
    final saved = ref.watch(todayMissionPlanProvider);
    // The plan only fails to load if something unexpected broke: show the
    // rules' pick for today rather than a spinner that never ends.
    final plan =
        saved.value ??
        (saved.hasError
            ? planByRules(
                today: today,
                activity: activity,
                lastFootCheck: footCheck,
              )
            : null);
    final missions = [
      for (final item in plan?.items ?? const <MissionPlanItem>[])
        _mission(
          context,
          item,
          today: today,
          done: MissionCatalog.isCompleted(
            item.id,
            today: today,
            activity: activity,
            lastFootCheck: footCheck,
          ),
        ),
    ];
    final remaining = missions.where((m) => !m.completed).length;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(
                    'daily_missions_title'.tr(),
                    style: context.textTheme.displaySmall,
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (plan != null)
                Text(
                  'daily_missions_subtitle'.tr(args: ['$remaining']),
                  style: context.textTheme.bodyLarge?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: AppSpacing.xl),
              if (plan == null)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                ),
              for (var i = 0; i < missions.length; i++) ...[
                if (i > 0) const Divider(height: AppSpacing.xl),
                _MissionRow(mission: missions[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The short name of a practice theme, for "this game works for you on …".
String _areaShort(FocusArea area) => switch (area) {
  FocusArea.walkMore => 'effect_area_walk_more',
  FocusArea.rhythm => 'effect_area_rhythm',
  FocusArea.leftRight => 'effect_area_left_right',
  FocusArea.steadiness => 'effect_area_steadiness',
  FocusArea.rearfootHeavy => 'effect_area_rearfoot_heavy',
};

class _MissionRow extends StatefulWidget {
  const _MissionRow({required this.mission});

  final _Mission mission;

  @override
  State<_MissionRow> createState() => _MissionRowState();
}

class _MissionRowState extends State<_MissionRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final mission = widget.mission;
    final detail = mission.detail;
    final muted = context.textTheme.bodySmall?.copyWith(
      color: context.colorScheme.onSurfaceVariant,
    );
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Center(
            child: Icon(mission.icon, size: 32, color: context.accent),
          ),
        ),
        const SizedBox(width: AppSpacing.base),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      mission.title,
                      style: context.textTheme.titleMedium,
                    ),
                  ),
                  if (detail != null)
                    IconButton(
                      key: const Key('mission_why_button'),
                      tooltip: 'mission_why_tooltip'.tr(),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        LucideIcons.info,
                        size: 18,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                      onPressed: () => setState(() => _open = !_open),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(mission.subtitle, style: muted),
              if (detail != null && _open) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(detail, key: const Key('mission_why_detail'), style: muted),
              ],
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        _Trailing(mission: mission),
      ],
    );
  }
}

class _Trailing extends StatelessWidget {
  const _Trailing({required this.mission});

  final _Mission mission;

  @override
  Widget build(BuildContext context) {
    if (mission.completed) {
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: ShapeDecoration(
          color: context.tokens.success.withValues(alpha: 0.14),
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'mission_done'.tr(),
              style: context.textTheme.labelLarge?.copyWith(
                color: context.tokens.success,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(LucideIcons.check, size: 16, color: context.tokens.success),
          ],
        ),
      );
    }

    // Incomplete: a neutral gray "go" button (no reward amount) that routes to
    // where the mission is completed.
    return FilledButton(
      onPressed: mission.onGo,
      style: FilledButton.styleFrom(
        backgroundColor: context.colorScheme.surfaceContainerHighest,
        foregroundColor: context.colorScheme.onSurface,
        elevation: 0,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.base),
        textStyle: context.textTheme.labelLarge,
        shape: AppRadius.pillShape,
      ),
      child: Text('mission_go'.tr()),
    );
  }
}
