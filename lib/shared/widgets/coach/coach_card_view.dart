import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/coach/coach_card.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/missions/mission_catalog.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/widgets/section_card.dart';
import 'package:silversole/shared/widgets/theme_two/mascot_card.dart';

/// The explanation as one translated line.
String explanationText(FindingExplanation e) {
  final main = e.translationKey.tr(namedArgs: e.args);
  final weeks = e.weeksKey;
  return weeks == null ? main : main + weeks.tr(namedArgs: e.args);
}

/// Opens [gameId] the way a daily mission does (same page, same address).
void openCoachGame(BuildContext context, String gameId) {
  GoRouter.of(context).push(
    '/game-webview',
    extra: {
      'url':
          '${Constants.gameUrl}${MissionCatalog.gamePath(gameId, clock.now())}',
      'title': MissionCatalog.titleKey(gameId).tr(),
      'closeOnLeavePath': true,
    },
  );
}

Widget _body(BuildContext context, CoachCardData data) {
  final text = context.textTheme;
  final muted = context.colorScheme.onSurfaceVariant;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpacing.sm,
    children: [
      Row(
        spacing: AppSpacing.sm,
        children: [
          Icon(LucideIcons.target, size: 22, color: context.accent),
          Expanded(
            child: Text('focus_coach_title'.tr(), style: text.titleMedium),
          ),
        ],
      ),
      if (data.picks.isEmpty)
        Text('focus_coach_none'.tr(), style: text.bodyMedium),
      for (final pick in data.picks)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(pick.area.translationKey.tr(), style: text.titleSmall),
            if (pick.why != null)
              Text(
                explanationText(pick.why!),
                key: ValueKey('coach_why_${pick.area.name}'),
                style: text.bodySmall?.copyWith(color: muted),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                key: ValueKey('coach_go_${pick.area.name}'),
                onPressed: () => openCoachGame(context, pick.gameId),
                child: Text(
                  'focus_coach_go'.tr(args: ['focus_game_${pick.gameId}'.tr()]),
                ),
              ),
            ),
          ],
        ),
      for (final done in data.improved)
        Text(
          'focus_coach_improved'.tr(
            args: [done.area.translationKey.tr(), '${done.weeks}'],
          ),
          key: ValueKey('coach_improved_${done.area.name}'),
          style: text.bodyMedium?.copyWith(color: context.tokens.success),
        ),
    ],
  );
}

/// "This week's practice" under the fitness entry card (classic looks).
class CoachCardView extends StatelessWidget {
  const CoachCardView({super.key, required this.data});

  final CoachCardData data;

  @override
  Widget build(BuildContext context) =>
      SectionCard(child: _body(context, data));
}

/// The same card in the mascot theme.
class CoachCardViewT2 extends StatelessWidget {
  const CoachCardViewT2({super.key, required this.data});

  final CoachCardData data;

  @override
  Widget build(BuildContext context) => MascotCard(child: _body(context, data));
}
