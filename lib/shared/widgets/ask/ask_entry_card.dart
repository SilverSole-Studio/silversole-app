import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/ask_provider.dart';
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

/// 問銀足 inside the report's AI card (user 2026-12-03：問銀足跟 AI 白話結合).
/// A few questions from the fixed bank that fit this week; a tap opens that
/// answer in 問銀足, and the last line opens the whole list. The answers stay
/// the bank's written ones with their sources — no AI writes them.
class AskSuggestions extends ConsumerWidget {
  const AskSuggestions({super.key, required this.codes});

  static const sectionKey = Key('ask-suggestions');

  /// Bank codes, in the order to show; unknown codes are skipped.
  final List<String> codes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bank = ref.watch(qaBankProvider).value;
    final items = [
      for (final c in codes)
        if (bank?.items.where((i) => i.code == c).firstOrNull case final i?) i,
    ];
    final muted = context.colorScheme.onSurfaceVariant;
    return Column(
      key: sectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: AppSpacing.sm,
          children: [
            Icon(
              LucideIcons.messageCircleQuestionMark,
              size: 22,
              color: context.accent,
            ),
            Flexible(
              child: Text(
                'ask_in_ai_title'.tr(),
                style: context.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final item in items)
          _Line(
            text: item.question,
            onTap: () => context.push('/ask?q=${item.code}'),
          ),
        _Line(
          text: 'ask_in_ai_more'.tr(),
          color: muted,
          onTap: () => context.push('/ask'),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.text, required this.onTap, this.color});

  final String text;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: AppRadius.subR,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: context.textTheme.bodyLarge?.copyWith(color: color),
            ),
          ),
          Icon(LucideIcons.chevronRight, size: 20, color: color),
        ],
      ),
    ),
  );
}
