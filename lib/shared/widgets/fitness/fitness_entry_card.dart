import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/widgets/section_card.dart';
import 'package:silversole/shared/widgets/theme_two/mascot_card.dart';

Widget _body(BuildContext context) => Row(
  spacing: AppSpacing.md,
  children: [
    Icon(LucideIcons.activity, size: 28, color: context.accent),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('fit_title'.tr(), style: context.textTheme.titleMedium),
          Text(
            'fit_entry_sub'.tr(),
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
    const Icon(LucideIcons.chevronRight),
  ],
);

/// The small card at the top of the gait section (classic looks).
class FitnessEntryCard extends StatelessWidget {
  const FitnessEntryCard({super.key});

  @override
  Widget build(BuildContext context) =>
      SectionCard(onTap: () => context.push('/fitness'), child: _body(context));
}

/// The same card in the mascot theme.
class FitnessEntryCardT2 extends StatelessWidget {
  const FitnessEntryCardT2({super.key});

  @override
  Widget build(BuildContext context) =>
      MascotCard(onTap: () => context.push('/fitness'), child: _body(context));
}
