import 'package:silversole/shared/widgets/gait/overview_cards.dart';
import 'package:silversole/shared/widgets/gait/ai_weekly_card.dart';
import 'package:silversole/shared/widgets/fitness/fitness_profile_editor.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';
import 'package:silversole/shared/providers/overview_provider.dart';
import 'package:silversole/shared/models/mobility_card.dart';
import 'package:silversole/core/gait/overview_period.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:silversole/shared/providers/dev_tools_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/pressure_shares.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/models/gait_analysis_data.dart';
import 'package:silversole/shared/providers/coach_providers.dart';
import 'package:silversole/shared/providers/gait_providers.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/widgets/coach/coach_card_view.dart';
import 'package:silversole/shared/widgets/ask/ask_entry_card.dart';
import 'package:silversole/shared/widgets/park/park_log_card.dart';
import 'package:silversole/shared/widgets/foot_pressure_heatmap.dart';
import 'package:silversole/shared/widgets/gait/gait_panel.dart';
import 'package:silversole/shared/widgets/gait/gait_raw_record_button.dart';
import 'package:silversole/shared/widgets/pressure_demo_scope.dart';
import 'package:silversole/shared/widgets/pressure_readouts.dart';
import 'package:silversole/shared/widgets/pressure_share_bars.dart';
import 'package:silversole/shared/widgets/section_card.dart';

/// Analytics, classic theme.
///
/// Gait analysis over three time scales plus the live pressure map, using this
/// theme's own vocabulary: stock [SegmentedButton]s styled by the theme,
/// [SectionCard], and the blue accent for data.
///
/// The pressure map is live BLE FSR data, with its load splits; the raw
/// readings and the sample menu are for developer mode only. The gait figures
/// come from [gaitViewSnapshotProvider]: the wearer's own walking once gait
/// tracking is on, the bundled sample until then. The gait layout itself lives
/// in [GaitAnalysisPanel], shared in shape with the mascot theme's version.
class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key});

  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  /// 0 總覽、1 活力步態、2 足壓分佈 — the same three as the mascot look
  /// (user 2026-12-03 分三個；12/4：每個外觀都要對齊).
  int _tab = 0;
  GaitScale _scale = GaitScale.week;
  OverviewRange _range = OverviewRange.week;

  /// The birth-year prompt is shown at most once per app run.
  static bool _profileAsked = false;

  static final bool _inWidgetTest =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askProfile());
  }

  /// 同齡參考範圍一開始分析就要拿（user 12/3）：報告頁第一次打開時，出生年
  /// 和性別都沒填就請填。Same as the mascot look.
  Future<void> _askProfile() async {
    if (_profileAsked || _inWidgetTest) return;
    await ref.read(fitnessProfileProvider.notifier).ready;
    if (!mounted) return;
    final p = ref.read(fitnessProfileProvider);
    if (p.birthYear != null || p.sex != null) return;
    _profileAsked = true;
    await showFitnessProfileSheet(context, ask: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'analytics_title'.tr(),
          style: context.textTheme.titleLarge,
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.share2),
            tooltip: 'report_share_tooltip'.tr(),
            onPressed: () => context.push('/activity-report'),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.base,
            0,
            AppSpacing.base,
            AppSpacing.xl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.base,
            children: [
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 0, label: Text('report_overview'.tr())),
                  ButtonSegment(value: 1, label: Text('vitality_gait'.tr())),
                  ButtonSegment(
                    value: 2,
                    label: Text('pressure_distribution'.tr()),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              if (_tab == 0)
                _Overview(
                  range: _range,
                  onRange: (r) => setState(() => _range = r),
                )
              // 足壓只要一雙腳，不分左腳／右腳／雙腳（user 12/3）。
              else if (_tab == 2)
                const _PressurePanel(feet: FootView.both)
              else ...[
                SegmentedButton<GaitScale>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    for (final scale in GaitScale.values)
                      ButtonSegment(
                        value: scale,
                        label: Text(
                          scale.labelKey.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  selected: {_scale},
                  onSelectionChanged: (s) => setState(() => _scale = s.first),
                ),
                if (ref.watch(devToolsVisibleProvider))
                  const GaitRawRecordButton(),
                // AI 白話、晨操、教練搬到「總覽」，這裡只留細節（同吉祥物外觀）。
                GaitAnalysisPanel(
                  snapshot: ref.watch(gaitViewSnapshotProvider(_scale)),
                  demo: ref.watch(gaitIsDemoProvider),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 總覽, the same content as the mascot look's: the AI sentence with 問銀足's
/// questions, the range switch, steps and the walking figures, the last foot
/// pressure check, 晨操 and the coach.
class _Overview extends ConsumerWidget {
  const _Overview({required this.range, required this.onRange});

  final OverviewRange range;
  final ValueChanged<OverviewRange> onRange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobility = ref.watch(mobilityCardProvider);
    final demo = ref.watch(gaitIsDemoProvider);
    final coach = ref.watch(coachCardProvider).value;
    final summary = ref.watch(overviewSummaryProvider(range));
    final week = ref.watch(overviewSummaryProvider(OverviewRange.week));
    final pct = week?.stepsChangePct;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.base,
      children: [
        if (demo) const GaitDemoBanner(),
        if (mobility case final MobilityGraded card)
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AiWeeklyCardBody(mobility: card),
                const SizedBox(height: AppSpacing.md),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.sm),
                AskSuggestions(
                  codes: [
                    'K9',
                    if (pct != null && pct >= 3) 'K1' else 'K4',
                    'K8',
                  ],
                ),
              ],
            ),
          ),
        SegmentedButton<OverviewRange>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
          ),
          segments: [
            for (final r in OverviewRange.values)
              ButtonSegment(
                value: r,
                label: Text(r.labelKey.tr(), maxLines: 1),
              ),
          ],
          selected: {range},
          onSelectionChanged: (s) => onRange(s.first),
        ),
        if (summary != null) ...[
          OverviewStepsCard(summary: summary),
          OverviewMetricsCard(summary: summary),
        ],
        if (ref.watch(lastFootCheckProvider) case final last?)
          SectionCard(
            child: Row(
              children: [
                const Icon(LucideIcons.footprints),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'overview_foot_last'.tr(
                      args: [
                        '${last.takenAt.toLocal().month}/${last.takenAt.toLocal().day}',
                        last.rating.labelKey.tr(),
                      ],
                    ),
                    style: context.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        const ParkLogCard(),
        if (coach != null) CoachCardView(data: coach),
        if (mobility is! MobilityGraded) const AskEntryCard(),
      ],
    );
  }
}

// ── Pressure ──────────────────────────────────────────────────────────────

/// The live foot-pressure heat map and the forefoot-heel and inner-outer
/// splits under it, for everyone. The raw sensor readings and the example menu
/// (which replays a canned motion) show only in developer mode.
class _PressurePanel extends ConsumerStatefulWidget {
  const _PressurePanel({required this.feet});

  final FootView feet;

  @override
  ConsumerState<_PressurePanel> createState() => _PressurePanelState();
}

class _PressurePanelState extends ConsumerState<_PressurePanel> {
  final _tracker = PressureShareTracker();

  /// Fires once the newest sample has aged out of the window, so a foot that
  /// goes silent is redrawn blank instead of keeping its last numbers.
  Timer? _staleTimer;

  @override
  void dispose() {
    _staleTimer?.cancel();
    super.dispose();
  }

  void _armStaleTimer() {
    _staleTimer?.cancel();
    _staleTimer = Timer(
      PressureShareWindow.span + const Duration(milliseconds: 300),
      () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final devMode = ref.watch(
      settingsProvider.select((s) => s.firmwareDevMode),
    );
    final feet = widget.feet;
    return PressureDemoScope(
      showMenu: devMode,
      builder: (context, reading, header) {
        final accepted = _tracker.update(
          at: clock.now(),
          rightReading: reading.right,
          rightSource: reading.rightSource ?? reading.right,
          hasRight: reading.hasData,
          leftReading: reading.left,
          leftSource: reading.leftSource,
          isSample: reading.isSample,
        );
        if (accepted) _armStaleTimer();
        // A foot that has gone quiet is drawn blank rather than frozen on its
        // last frame. A playing sample clip is always fresh.
        final rightHeat = reading.isSample || _tracker.right.hasFresh
            ? reading.right
            : const <int>[0, 0, 0];
        final leftHeat =
            reading.left == null || reading.isSample || _tracker.left.hasFresh
            ? reading.left
            : const <int>[0, 0, 0];
        return SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Center(
                child: FootPressureHeatmap(
                  pressure: rightHeat,
                  leftPressure: leftHeat,
                  feet: feet,
                ),
              ),
              const SizedBox(height: AppSpacing.base),
              PressureShareBars(
                feet: feet,
                right: _tracker.right.shares,
                left: _tracker.left.shares,
                rightConnected: reading.hasData,
                leftConnected: reading.left != null,
              ),
              if (devMode) ...[
                const SizedBox(height: AppSpacing.base),
                Text(
                  'pressure_raw_title'.tr(),
                  style: context.textTheme.labelMedium?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                PressureReadouts(
                  feet: feet,
                  right: reading.right,
                  left: reading.left,
                  hasData: reading.hasData,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
