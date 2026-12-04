import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/foot_check_rating.dart';
import 'package:silversole/core/utils/foot_load_balance.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/widgets/theme_two/town_kit.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:silversole/shared/widgets/app_progress_bar.dart';

/// The report a one-minute foot check ends on.
///
/// Everything shown is measured: the band comes from how balanced the load was
/// (see [FootLoadBalance.rating]) and the two sentences name what was actually
/// found. A check that collected too little says so instead of guessing.
///
/// Reached by replacing the session page, so its one way out lands back on the
/// home screen.
class FootCheckResultPage extends StatelessWidget {
  const FootCheckResultPage({super.key, required this.report});

  /// Marks the three-segment indicator for tests, which would otherwise have to
  /// tell it apart from the two distribution bars.
  static const gradeKey = Key('foot-check-grade');

  final FootCheckReport report;

  @override
  Widget build(BuildContext context) {
    final balance = report.balance;

    return Scaffold(
      appBar: AppBar(
        // The action on the right is the only way out, so no back arrow.
        automaticallyImplyLeading: false,
        title: Text(
          'foot_check_result_title'.tr(),
          style: context.textTheme.titleLarge,
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.base),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (report.calib case final calib?) ...[
                _CalibLine(calib),
                const SizedBox(height: AppSpacing.sm),
              ],
              Expanded(
                child: SingleChildScrollView(
                  child: balance == null
                      ? const _NotEnoughData()
                      : _Findings(balance: balance, report: report),
                ),
              ),
              const SizedBox(height: AppSpacing.base),
              // The one way out: a full-width primary button, not a small
              // text link in the corner.
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text('foot_check_finish'.tr()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line on what the minute did for the soles' calibration.
class _CalibLine extends StatelessWidget {
  const _CalibLine(this.calib);

  final StandCalibResult calib;

  @override
  Widget build(BuildContext context) {
    final ok = calib == StandCalibResult.done;
    final color = ok
        ? context.colorScheme.primary
        : context.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? LucideIcons.circleCheck : LucideIcons.info,
          size: 20,
          color: color,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'stand_calib_${calib.name}'.tr(),
            style: context.textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}

class _Findings extends StatelessWidget {
  const _Findings({required this.balance, required this.report});

  final FootLoadBalance balance;
  final FootCheckReport report;

  @override
  Widget build(BuildContext context) {
    final rating = balance.rating;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The mascot congratulates; the classic theme goes straight to the
        // result.
        if (context.isMascot) ...[
          Center(
            child: Image.asset(
              'assets/mascot-assets/applaud.webp',
              height: 120,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'foot_check_done_cheer'.tr(),
            textAlign: TextAlign.center,
            style: context.textTheme.titleLarge,
          ),
          const SizedBox(height: AppSpacing.xl),
        ],
        // A sample clip fed this check: say so, since the band describes the
        // sample and is not kept as the wearer's result.
        if (report.fromSample) ...[
          Text(
            'foot_check_from_sample'.tr(),
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.tokens.dataOrange,
            ),
          ),
          const SizedBox(height: AppSpacing.base),
        ],
        _SectionLabel('foot_check_result_grade'.tr()),
        const SizedBox(height: AppSpacing.md),
        // Three separate segments, same shape as the fall-risk indicator: the
        // band is the score, so there is no number to show.
        Row(
          spacing: AppSpacing.base,
          children: [
            Expanded(
              child: _GradeSegments(
                key: FootCheckResultPage.gradeKey,
                level: rating.level,
                color: _ratingColor(context, rating),
              ),
            ),
            Text(
              rating.labelKey.tr(),
              // Look A draws the verdict as its big outlined figure.
              style: context.isMascot
                  ? townHeroStyle(context, 40)
                  : context.textTheme.titleLarge.bold?.copyWith(
                      color: _ratingColor(context, rating),
                    ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxl),
        _SectionLabel('foot_check_load_section'.tr()),
        const SizedBox(height: AppSpacing.md),
        _SplitBar(
          leftLabel: 'foot_check_forefoot'.tr(),
          rightLabel: 'foot_check_rearfoot'.tr(),
          leftRatio: balance.foreRatio,
        ),
        const SizedBox(height: AppSpacing.base),
        _SplitBar(
          leftLabel: 'foot_check_medial'.tr(),
          rightLabel: 'foot_check_lateral'.tr(),
          leftRatio: balance.medialRatio,
        ),
        const SizedBox(height: AppSpacing.xxl),
        // One finding per axis, in the order the bars above them appear.
        AppCard(
          tint: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.md,
            children: [
              Text(
                balance.foreAft.summaryKey.tr(),
                style: context.textTheme.bodyLarge,
              ),
              Text(
                balance.side.summaryKey.tr(),
                style: context.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: context.textTheme.titleMedium?.copyWith(
        color: context.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Green only when the load is even; a lean is orange, never painted as good
/// (user 12/3：健檢結果不能只有好、很好、非常好).
Color _ratingColor(BuildContext context, FootCheckRating rating) =>
    switch (rating) {
      FootCheckRating.excellent => context.tokens.success,
      FootCheckRating.veryGood => context.colorScheme.onSurfaceVariant,
      FootCheckRating.good => context.tokens.dataOrange,
    };

/// [level] of three segments filled, each its own bar.
class _GradeSegments extends StatelessWidget {
  const _GradeSegments({super.key, required this.level, required this.color});

  final int level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpacing.sm,
      children: [
        for (
          var segment = 1;
          segment <= FootCheckRating.values.length;
          segment++
        )
          Expanded(
            child: AppProgressBar(
              value: segment <= level ? 1 : 0,
              color: color,
            ),
          ),
      ],
    );
  }
}

/// One measured split, named at both ends: `Forefoot 38% ▓▓▓░░░ 62% Rearfoot`.
class _SplitBar extends StatelessWidget {
  const _SplitBar({
    required this.leftLabel,
    required this.rightLabel,
    required this.leftRatio,
  });

  final String leftLabel;
  final String rightLabel;
  final double leftRatio;

  @override
  Widget build(BuildContext context) {
    // Rounded once and subtracted, so the two ends always add up to 100.
    final left = (leftRatio * 100).round();

    return Row(
      spacing: AppSpacing.md,
      children: [
        Expanded(
          flex: 3,
          child: Text(
            '$leftLabel $left%',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.titleSmall,
          ),
        ),
        Expanded(flex: 4, child: AppProgressBar(value: leftRatio, height: 12)),
        Expanded(
          flex: 3,
          child: Text(
            '${100 - left}% $rightLabel',
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textTheme.titleSmall,
          ),
        ),
      ],
    );
  }
}

/// Shown when the check never saw enough load to judge anything — honest about
/// it rather than filling the panel with numbers it does not have.
class _NotEnoughData extends StatelessWidget {
  const _NotEnoughData();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: AppSpacing.base,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: context.colorScheme.surfaceContainerHighest,
            child: Icon(
              LucideIcons.footprints,
              size: 28,
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            'foot_check_no_data_title'.tr(),
            style: context.textTheme.titleLarge,
          ),
          Text(
            'foot_check_no_data_body'.tr(),
            textAlign: TextAlign.center,
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
