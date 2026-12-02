import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/early_access_tag.dart';

/// The small card on the report tab that opens 問銀足 (`/ask`). One widget for
/// every look: [AppCard] draws itself per theme, and it is the quiet weight so
/// it sits under the figures without competing with them.
class AskEntryCard extends StatelessWidget {
  const AskEntryCard({super.key});

  @override
  Widget build(BuildContext context) => AppCard(
    weight: CardWeight.quiet,
    onTap: () => context.push('/ask'),
    child: Row(
      spacing: AppSpacing.md,
      children: [
        Icon(
          LucideIcons.messageCircleQuestionMark,
          size: 28,
          color: context.accent,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: AppSpacing.sm,
                children: [
                  Flexible(
                    child: Text(
                      'ask_title'.tr(),
                      style: context.textTheme.titleMedium,
                    ),
                  ),
                  const EarlyAccessTag(),
                ],
              ),
              Text(
                'ask_entry_sub'.tr(),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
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
