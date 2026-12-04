import 'package:clock/clock.dart';
import 'package:flutter/cupertino.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/fitness/fitness_store.dart';
import 'package:silversole/core/fitness/fitness_types.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';

String fitnessSexLabel(FitnessSex s) => switch (s) {
  FitnessSex.male => 'fit_sex_male'.tr(),
  FitnessSex.female => 'fit_sex_female'.tr(),
  FitnessSex.undisclosed => 'fit_sex_undisclosed'.tr(),
};

/// Birth year and sex, both optional, with the note that they stay on this
/// phone. Used on 「我的」 and in the sheet the norm line opens.
class FitnessProfileEditor extends ConsumerWidget {
  const FitnessProfileEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(fitnessProfileProvider);
    final notifier = ref.read(fitnessProfileProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        // 2026-12-03 user：同齡參考範圍一開始就要填（不再標「選填」；性別可選「不想說」）。
        Text('fit_profile_title'.tr(), style: context.textTheme.titleMedium),
        _BirthYearField(
          // Rebuilt when the saved value arrives or changes.
          key: ValueKey(profile.birthYear),
          year: profile.birthYear,
          onChanged: notifier.setBirthYear,
        ),
        Text(
          'fit_profile_sex'.tr(),
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
        SegmentedButton<FitnessSex>(
          showSelectedIcon: false,
          emptySelectionAllowed: true,
          segments: [
            for (final s in FitnessSex.values)
              ButtonSegment(
                value: s,
                label: Text(
                  fitnessSexLabel(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          selected: {?profile.sex},
          onSelectionChanged: (s) => notifier.setSex(s.firstOrNull),
        ),
        Text(
          'fit_profile_hint'.tr(),
          style: context.textTheme.bodyMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The editor in a bottom sheet. With [ask], it is the first-time prompt on
/// the report page: a line saying why, and a 好了 button.
Future<void> showFitnessProfileSheet(BuildContext context, {bool ask = false}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            if (ask)
              Text(
                'fit_profile_ask'.tr(),
                style: sheetContext.textTheme.titleMedium,
              ),
            const FitnessProfileEditor(),
            if (ask)
              FilledButton(
                key: const Key('fit_profile_done'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: Text('fit_profile_done'.tr()),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Where the wheel starts when no year is set yet: most wearers are in their
/// sixties or seventies, so they land a few flicks from their own year.
const _wheelStartYear = 1960;

/// 出生年 as a field that opens a year wheel (user 2026-12-04：改成滾輪選年),
/// the way phones set a birthday.
class _BirthYearField extends StatelessWidget {
  const _BirthYearField({
    super.key,
    required this.year,
    required this.onChanged,
  });

  final int? year;
  final ValueChanged<int?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final maxYear = FitnessProfile.maxBirthYear(clock.now().year);
    final picked = await showModalBottomSheet<({int? year})>(
      context: context,
      // Room for the wheel and both buttons at large text sizes.
      isScrollControlled: true,
      builder: (_) => _YearWheelSheet(
        initial: (year ?? _wheelStartYear).clamp(
          FitnessProfile.minBirthYear,
          maxYear,
        ),
        maxYear: maxYear,
      ),
    );
    if (picked != null) onChanged(picked.year);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('fit_profile_birth_year'),
      borderRadius: AppRadius.controlR,
      onTap: () => _pick(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'fit_profile_birth_year'.tr(),
          suffixIcon: const Icon(Icons.unfold_more),
        ),
        child: Text(
          year?.toString() ?? 'fit_profile_not_set'.tr(),
          style: context.textTheme.bodyLarge,
        ),
      ),
    );
  }
}

/// The wheel: 1900 to this year, big rows for older eyes, 「不填」 to clear.
/// Pops `(year: …)`, or nothing when dismissed.
class _YearWheelSheet extends StatefulWidget {
  const _YearWheelSheet({required this.initial, required this.maxYear});

  final int initial;
  final int maxYear;

  @override
  State<_YearWheelSheet> createState() => _YearWheelSheetState();
}

class _YearWheelSheetState extends State<_YearWheelSheet> {
  late int _year = widget.initial;
  late final _controller = FixedExtentScrollController(
    initialItem: widget.maxYear - widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.maxYear - FitnessProfile.minBirthYear + 1;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.base,
          AppSpacing.base,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            Text(
              'fit_profile_birth_year'.tr(),
              style: context.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            SizedBox(
              height: 240,
              child: CupertinoPicker(
                key: const Key('fit_profile_year_wheel'),
                scrollController: _controller,
                itemExtent: 52,
                magnification: 1.15,
                useMagnifier: true,
                onSelectedItemChanged: (i) =>
                    setState(() => _year = widget.maxYear - i),
                children: [
                  for (var i = 0; i < count; i++)
                    Center(
                      child: Text(
                        '${widget.maxYear - i}',
                        style: context.textTheme.headlineSmall,
                      ),
                    ),
                ],
              ),
            ),
            Row(
              spacing: AppSpacing.md,
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('fit_profile_year_clear'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: () =>
                        Navigator.of(context).pop<({int? year})>((year: null)),
                    child: Text('fit_profile_not_set'.tr()),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    key: const Key('fit_profile_year_ok'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: () =>
                        Navigator.of(context).pop<({int? year})>((year: _year)),
                    child: Text('fit_profile_done'.tr()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
