import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/models/mobility_card.dart';
import 'package:silversole/shared/pages/ai_consent_page.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/weekly_summary_provider.dart';

/// The app's own one-line summary of the week, used whenever the AI has not
/// written one: no consent, no connection, the server declined, or the switch
/// is off.
///
/// Made from the same three status words the AI is given ([summary]): "This
/// week mainly: more steps each day" (the existing `mobility_mainly` sentence,
/// up to two changes, in the order steps, rhythm, balance), or "about the same
/// as usual" when none of the three moved.
///
/// With no [summary] (the latest graded week is too old to be this week or
/// last) it falls back to the mobility [card] the page already shows: the same
/// sentence from its changes, or the existing `mobility_pending` words while
/// there are not enough weeks.
String weeklyFallbackSentence(MobilityCard card, WeeklySummary? summary) {
  String sentence({required List<String> changeKeys, required bool isCurrent}) {
    if (changeKeys.isEmpty) {
      return (isCurrent ? 'weekly_ai_same' : 'weekly_ai_same_past').tr();
    }
    final words = [
      for (final key in changeKeys.take(2)) key.tr(),
    ].join('mobility_joiner'.tr());
    return (isCurrent ? 'mobility_mainly' : 'mobility_mainly_past').tr(
      args: [words],
    );
  }

  if (summary != null) {
    String? key(String metric, SummaryState state) => switch (state) {
      SummaryState.better => 'mobility_change_${metric}_up',
      SummaryState.worse => 'mobility_change_${metric}_down',
      _ => null,
    };
    return sentence(
      changeKeys: [
        ?key('dailySteps', summary.steps),
        ?key('strideVariation', summary.rhythm),
        ?key('symmetry', summary.balance),
      ],
      isCurrent: summary.isCurrent,
    );
  }
  switch (card) {
    case MobilityPending(:final weeksSoFar, :final weeksNeeded):
      return weeksSoFar >= weeksNeeded
          ? 'mobility_pending_data'.tr()
          : 'mobility_pending'.tr(args: ['$weeksSoFar']);
    case MobilityGraded(:final changes, :final isCurrentWeek):
      return sentence(
        changeKeys: [
          for (final c in changes)
            'mobility_change_${c.metric.name}_${c.better ? 'up' : 'down'}',
        ],
        isCurrent: isCurrentWeek,
      );
  }
}

/// The card at the very top of the gait tab: one sentence about the week, and
/// what stands behind it.
///
/// Three states, never a warning:
/// - the AI wrote it: its sentence, a small "AI looks at your record once a
///   week", and a tap to open the three plain lines;
/// - not agreed yet (and AI is on in this build): the app's own sentence and
///   one quiet line that opens the consent page;
/// - anything else (declined, offline, the server said no, still loading,
///   AI switched off in this build): the app's own sentence, nothing more.
///
/// Both gait panels put it in their own card shell, as they do the mobility
/// card, so each look draws its own card. [mascot] puts the mascot's head on
/// the left, as if he were saying it; the other looks have none.
class AiWeeklyCardBody extends ConsumerStatefulWidget {
  const AiWeeklyCardBody({
    super.key,
    required this.mobility,
    this.mascot = false,
  });

  /// The card itself, for tests.
  static const cardKey = Key('ai-weekly-card');
  static const sentenceKey = Key('ai-weekly-sentence');
  static const inviteKey = Key('ai-weekly-invite');
  static const linesKey = Key('ai-weekly-lines');
  static const toggleKey = Key('ai-weekly-toggle');

  /// What the page's mobility card says; the fallback sentence is made from it.
  final MobilityCard mobility;

  final bool mascot;

  @override
  ConsumerState<AiWeeklyCardBody> createState() => _AiWeeklyCardBodyState();
}

class _AiWeeklyCardBodyState extends ConsumerState<AiWeeklyCardBody> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final aiOn = ref.watch(aiMissionsEnabledProvider);
    final consent = aiOn ? ref.watch(aiMissionsConsentProvider).value : null;
    final ai = aiOn ? ref.watch(weeklyAiTextProvider).value : null;
    final muted = context.colorScheme.onSurfaceVariant;

    final sentence =
        ai?.headline ??
        weeklyFallbackSentence(
          widget.mobility,
          ref.watch(weeklySummaryProvider),
        );
    final invite = aiOn && ai == null && consent == AiMissionsConsent.unset;

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        Text(
          sentence,
          key: AiWeeklyCardBody.sentenceKey,
          style: context.textTheme.titleLarge,
        ),
        if (ai != null) ...[
          InkWell(
            key: AiWeeklyCardBody.toggleKey,
            onTap: () => setState(() => _open = !_open),
            borderRadius: AppRadius.subR,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [
                  Icon(LucideIcons.sparkles, size: 16, color: muted),
                  Expanded(
                    child: Text(
                      'weekly_ai_note'.tr(),
                      style: context.textTheme.bodySmall?.copyWith(
                        color: muted,
                      ),
                    ),
                  ),
                  Text(
                    (_open ? 'weekly_ai_lines_close' : 'weekly_ai_lines_open')
                        .tr(),
                    style: context.textTheme.labelLarge?.copyWith(
                      color: context.colorScheme.onSurface,
                    ),
                  ),
                  Icon(
                    _open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                    color: context.accent,
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            Column(
              key: AiWeeklyCardBody.linesKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.xs,
              children: [
                for (final line in ai.lines)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.sm,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 9),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: muted,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(line, style: context.textTheme.bodyLarge),
                      ),
                    ],
                  ),
              ],
            ),
        ] else if (invite)
          InkWell(
            key: AiWeeklyCardBody.inviteKey,
            onTap: () => askAiConsent(context, ref),
            borderRadius: AppRadius.subR,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [
                  Icon(LucideIcons.sparkles, size: 16, color: context.accent),
                  Expanded(
                    child: Text(
                      'weekly_ai_invite'.tr(),
                      style: context.textTheme.labelLarge?.copyWith(
                        color: context.colorScheme.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: context.accent,
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    return KeyedSubtree(
      key: AiWeeklyCardBody.cardKey,
      child: widget.mascot
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.md,
              children: [
                Image.asset(
                  'assets/mascot-assets/happy.webp',
                  width: 56,
                  excludeFromSemantics: true,
                ),
                Expanded(child: text),
              ],
            )
          : text,
    );
  }
}

/// The row that opens the week-by-week trends: the one thing added to the
/// bottom of the gait tab for them. Both panels put it in their own card.
class GaitTrendEntryBody extends StatelessWidget {
  const GaitTrendEntryBody({super.key});

  static const entryKey = Key('gait-trend-entry');

  @override
  Widget build(BuildContext context) {
    return Row(
      key: entryKey,
      spacing: AppSpacing.md,
      children: [
        Icon(LucideIcons.chartLine, size: 24, color: context.accent),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'weekly_trend_entry'.tr(),
                style: context.textTheme.titleMedium,
              ),
              Text(
                'weekly_trend_entry_hint'.tr(),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Icon(
          LucideIcons.chevronRight,
          size: 24,
          color: context.colorScheme.onSurfaceVariant,
        ),
      ],
    );
  }
}
