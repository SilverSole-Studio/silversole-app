import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:silversole/shared/providers/dev_tools_provider.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
import 'package:silversole/shared/widgets/gait/gait_panel_t2.dart';
import 'package:silversole/shared/widgets/gait/ai_weekly_card.dart';
import 'package:silversole/core/gait/overview_period.dart';
import 'package:silversole/shared/providers/overview_provider.dart';
import 'package:silversole/shared/widgets/gait/overview_cards.dart';
import 'package:silversole/shared/models/mobility_card.dart';
import 'package:silversole/shared/providers/last_foot_check_provider.dart';
import 'package:silversole/shared/providers/fitness_providers.dart';
import 'package:silversole/shared/widgets/fitness/fitness_profile_editor.dart';
import 'package:silversole/shared/widgets/gait/gait_raw_record_button.dart';
import 'package:silversole/shared/widgets/pressure_demo_scope.dart';
import 'package:silversole/shared/widgets/pressure_readouts.dart';
import 'package:silversole/shared/widgets/pressure_share_bars.dart';
import 'package:silversole/shared/widgets/theme_two/mascot_card.dart';

/// Analytics, mascot theme: gait analysis over three time scales, the badge
/// wall, and the live pressure map under its own tab.
///
/// The pressure map is live BLE FSR data, with its load splits; the raw
/// readings and the sample menu are for developer mode only. The gait figures
/// come from [gaitViewSnapshotProvider]: the wearer's own walking once gait
/// tracking is on, the bundled sample until then. The gait layout lives in
/// [GaitAnalysisPanelT2], the same shape as the classic theme's version.
class AnalyticsPageT2 extends ConsumerStatefulWidget {
  const AnalyticsPageT2({super.key});

  @override
  ConsumerState<AnalyticsPageT2> createState() => _AnalyticsPageT2State();
}

class _AnalyticsPageT2State extends ConsumerState<AnalyticsPageT2> {
  /// 0 總覽、1 活力步態、2 足壓分佈（user 2026-12-03：分三個，總覽放 AI 白話）。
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

  /// 2026-12-03 user：同齡參考範圍一開始分析就要拿。報告頁第一次打開時，
  /// 出生年和性別都沒填就請填（性別可選「不想說」，選了就不再問）。
  Future<void> _askProfile() async {
    // Widget tests run with an empty profile; the prompt would cover every page.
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
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          // stretch, not start: cards whose content is narrower than the
          // screen (the "pending" card) would otherwise shrink-wrap and sit
          // half-width next to the full-width ones.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'analytics_title'.tr(),
                      style: context.textTheme.headlineLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.share2),
                    tooltip: 'report_share_tooltip'.tr(),
                    color: AppPaletteT2.ink,
                    style: IconButton.styleFrom(
                      backgroundColor: AppPaletteT2.card,
                      side: const BorderSide(color: AppPaletteT2.ink, width: 2),
                    ),
                    onPressed: () => context.push('/activity-report'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _Segmented(
                labels: [
                  'report_overview'.tr(),
                  'vitality_gait'.tr(),
                  'pressure_distribution'.tr(),
                ],
                selected: _tab,
                onSelected: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 10),
              if (_tab == 0) ...[
                _Overview(
                  range: _range,
                  onRange: (r) => setState(() => _range = r),
                ),
              ] else if (_tab == 2) ...[
                // 2026-12-03 user：足壓只要一雙腳，不分左腳／右腳／雙腳。
                const _PressurePanel(feet: FootView.both),
              ] else ...[
                _Segmented(
                  labels: [
                    for (final scale in GaitScale.values) scale.labelKey.tr(),
                  ],
                  selected: _scale.index,
                  onSelected: (i) =>
                      setState(() => _scale = GaitScale.values[i]),
                ),
                const SizedBox(height: 14),
                if (ref.watch(devToolsVisibleProvider)) ...[
                  const GaitRawRecordButton(),
                  const SizedBox(height: 14),
                ],
                // AI 白話與三個狀態搬到「總覽」，這裡只留細節。
                GaitAnalysisPanelT2(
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

// ── Overview ──────────────────────────────────────────────────────────────

/// 總覽：步態和足壓合起來看。AI 白話一句、走路量／步伐節奏／左右平衡、
/// 最近一次足壓健檢與開始健檢、晨操紀錄、AI 教練。數字細節在另外兩頁。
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (demo) const GaitDemoBannerT2(),
        // AI 白話一句＋問銀足的相關問題，同一張卡（user 12/3）。
        if (mobility case final MobilityGraded card)
          MascotCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AiWeeklyCardBody(mobility: card, mascot: true),
                const SizedBox(height: 12),
                Divider(color: context.mascot.inkFaint, height: 1),
                const SizedBox(height: 10),
                AskSuggestions(codes: _askCodes(week)),
              ],
            ),
          ),
        // user 12/3：週／月／90 天／年放總覽；字母分數和小曲線換成長條圖＋白話。
        _Segmented(
          labels: [for (final r in OverviewRange.values) r.labelKey.tr()],
          selected: range.index,
          onSelected: (i) => onRange(OverviewRange.values[i]),
        ),
        if (summary != null) ...[
          OverviewStepsCard(summary: summary),
          OverviewMetricsCard(summary: summary),
        ],
        // 首頁已經有健檢站大卡；總覽只放一行最近結果（user 12/3：總覽不要又一個健檢站）。
        const _FootCheckLine(),
        const ParkLogCard(),
        if (coach != null) CoachCardViewT2(data: coach),
        // 問銀足（固定題庫、不用 AI）：有 AI 卡時已經併在裡面，沒有才單獨放。
        if (mobility is! MobilityGraded) const AskEntryCard(),
      ],
    );
  }
}

/// Which 問銀足 questions fit this week: what the three figures mean (K9),
/// how the app tells a change (K8), and — walking more — how much is enough
/// (K1), otherwise how to get going (K4).
List<String> _askCodes(OverviewSummary? week) {
  final pct = week?.stepsChangePct;
  return ['K9', if (pct != null && pct >= 3) 'K1' else 'K4', 'K8'];
}

/// One line: the latest foot check and its band. Nothing before the first check
/// (the home page's check station is where it starts).
class _FootCheckLine extends ConsumerWidget {
  const _FootCheckLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastFootCheckProvider);
    if (last == null) return const SizedBox.shrink();
    final t = last.takenAt.toLocal();
    return MascotCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(LucideIcons.footprints, color: context.mascot.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'overview_foot_last'.tr(
                args: ['${t.month}/${t.day}', last.rating.labelKey.tr()],
              ),
              style: context.textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Segmented control ─────────────────────────────────────────────────────

/// Outlined stadium track with the active segment filled gold — this theme's
/// answer to SegmentedButton.
class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: context.mascot.card,
        borderRadius: AppRadius.pillR,
        border: Border.all(
          color: context.mascot.line,
          width: AppPaletteT2.outlineWidth,
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onSelected(i),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: i == selected
                      ? BoxDecoration(
                          color: context.mascot.gold,
                          borderRadius: AppRadius.pillR,
                          border: Border.all(
                            color: context.mascot.line,
                            width: 2,
                          ),
                        )
                      : null,
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textTheme.titleMedium?.copyWith(
                      color: i == selected
                          ? context.mascot.onGold
                          : context.mascot.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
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
      // 沒有鞋墊資料時自動播示範（user 12/3：沒資料放一個演示用的）。
      autoDemoWhenIdle: true,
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
        return MascotCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (reading.isSample) ...[
                Text(
                  'pressure_demo_note'.tr(),
                  textAlign: TextAlign.center,
                  style: context.textTheme.labelLarge?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Center(
                child: FootPressureHeatmap(
                  pressure: rightHeat,
                  leftPressure: leftHeat,
                  feet: feet,
                ),
              ),
              const SizedBox(height: 14),
              PressureShareBars(
                feet: feet,
                right: _tracker.right.shares,
                left: _tracker.left.shares,
                rightConnected: reading.hasData,
                leftConnected: reading.left != null,
              ),
              if (devMode) ...[
                const SizedBox(height: 14),
                Text(
                  'pressure_raw_title'.tr(),
                  style: context.textTheme.labelMedium?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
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
