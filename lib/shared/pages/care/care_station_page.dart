import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/error/result.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/care_providers.dart';
import 'package:silversole/shared/widgets/app_card.dart';

/// How often the page asks the server again while it is open.
const careRefreshEvery = Duration(minutes: 1);

/// `/care` — 銀足照護站 for the caregivers of a care organisation: right now
/// (possible falls first, who is walking) and this week's hand-over (who
/// changed most against last week). Only residents who agreed to share show.
class CareStationPage extends ConsumerStatefulWidget {
  const CareStationPage({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<CareStationPage> createState() => _CareStationPageState();
}

class _CareStationPageState extends ConsumerState<CareStationPage> {
  late int _tab = widget.initialTab;
  int _orgIndex = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(careRefreshEvery, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String? get _orgId {
    final orgs = ref.read(careStaffProvider).value?.orgs ?? const [];
    if (orgs.isEmpty) return null;
    return orgs[_orgIndex.clamp(0, orgs.length - 1)].id;
  }

  void _refresh() {
    final id = _orgId;
    if (id != null && mounted) ref.invalidate(careOverviewProvider(id));
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(careStaffProvider);
    final orgs = staff.value?.orgs ?? const [];
    final orgId = orgs.isEmpty
        ? null
        : orgs[_orgIndex.clamp(0, orgs.length - 1)].id;

    return Scaffold(
      backgroundColor: context.careBackground,
      appBar: AppBar(
        backgroundColor: context.careBackground,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(LucideIcons.arrowLeft),
        ),
        title: Text('care_title'.tr(), style: context.textTheme.headlineSmall),
      ),
      body: SafeArea(
        child: orgId == null
            ? _Message(staff.isLoading ? null : 'care_error'.tr())
            : _Body(
                orgId: orgId,
                orgs: orgs,
                orgIndex: _orgIndex,
                onOrg: (i) => setState(() => _orgIndex = i),
                tab: _tab,
                onTab: (t) => setState(() => _tab = t),
                onRefresh: () async {
                  ref.invalidate(careOverviewProvider(orgId));
                  await ref.read(careOverviewProvider(orgId).future);
                },
              ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String? text;

  @override
  Widget build(BuildContext context) => Center(
    child: text == null
        ? const CircularProgressIndicator()
        : Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Text(
              text!,
              style: context.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
          ),
  );
}

class _Body extends ConsumerWidget {
  const _Body({
    required this.orgId,
    required this.orgs,
    required this.orgIndex,
    required this.onOrg,
    required this.tab,
    required this.onTab,
    required this.onRefresh,
  });

  final String orgId;
  final List<({String id, String name})> orgs;
  final int orgIndex;
  final ValueChanged<int> onOrg;
  final int tab;
  final ValueChanged<int> onTab;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(careOverviewProvider(orgId));
    final data = overview.value;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.base,
          AppSpacing.sm,
          AppSpacing.base,
          AppSpacing.xxl,
        ),
        children: [
          _OrgLine(
            text: 'care_org_line'.tr(
              args: [
                data?.orgName ?? orgs[orgIndex].name,
                '${data?.members.length ?? 0}',
              ],
            ),
            orgs: orgs,
            onOrg: onOrg,
          ),
          const SizedBox(height: AppSpacing.md),
          _Tabs(tab: tab, onTab: onTab),
          const SizedBox(height: AppSpacing.base),
          if (data == null && overview.hasError)
            _Message('care_error'.tr())
          else if (data == null)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (data.members.isEmpty)
            AppCard(
              child: Text(
                '${'care_empty'.tr()}\n${'care_empty_hint'.tr()}',
                style: context.textTheme.titleLarge,
              ),
            )
          else if (tab == 0)
            ..._live(context, ref, data)
          else
            ..._week(context, data),
        ],
      ),
    );
  }

  List<Widget> _live(BuildContext context, WidgetRef ref, CareOverview data) {
    final now = clock.now();
    final walking = data.walkingCount(now);
    // Falls first, then walking ones, then the rest, each by name.
    final rows = [...data.members]
      ..sort((a, b) {
        int rank(CareMemberRow m) =>
            m.fallPending ? 0 : (m.walkingNow(now) ? 1 : 2);
        final c = rank(a).compareTo(rank(b));
        return c != 0 ? c : a.nickname.compareTo(b.nickname);
      });
    return [
      for (final m in data.fallen)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: _FallCard(orgId: orgId, member: m),
        ),
      Row(
        children: [
          _Pill(
            text: 'care_walking_now'.tr(args: ['$walking']),
            color: AppPalette.success,
          ),
          const Spacer(),
          Text(
            'care_refresh_every'.tr(),
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      for (final m in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: _LiveRow(orgId: orgId, member: m, now: now),
        ),
    ];
  }

  List<Widget> _week(BuildContext context, CareOverview data) => [
    Row(
      children: [
        Flexible(
          child: Text(
            'care_week_hint'.tr(),
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: AppSpacing.md),
    for (final m in data.byChange)
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: _WeekCard(orgId: orgId, member: m),
      ),
  ];
}

class _OrgLine extends StatelessWidget {
  const _OrgLine({required this.text, required this.orgs, required this.onOrg});

  final String text;
  final List<({String id, String name})> orgs;
  final ValueChanged<int> onOrg;

  @override
  Widget build(BuildContext context) {
    final line = AppCard(
      weight: CardWeight.quiet,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.base,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(child: Text(text, style: context.textTheme.titleMedium)),
          if (orgs.length > 1) const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
    if (orgs.length < 2) return line;
    return PopupMenuButton<int>(
      onSelected: onOrg,
      itemBuilder: (_) => [
        for (var i = 0; i < orgs.length; i++)
          PopupMenuItem(value: i, child: Text(orgs[i].name)),
      ],
      child: line,
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.tab, required this.onTab});

  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    Widget item(int i, String label) {
      final on = tab == i;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTab(i),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? scheme.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(AppPaletteT2.cardRadius),
                border: on
                    ? Border.all(color: scheme.outline, width: 2.5)
                    : null,
              ),
              child: Text(
                label,
                style: context.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: on ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppPaletteT2.cardRadius + 4),
        border: Border.all(color: scheme.outline, width: 3),
        color: scheme.surface,
      ),
      child: Row(
        children: [
          item(0, 'care_tab_live'.tr()),
          item(1, 'care_tab_week'.tr()),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    decoration: BoxDecoration(
      color: color,
      borderRadius: AppRadius.pillR,
      border: Border.all(color: context.colorScheme.outline, width: 2),
    ),
    child: Text(
      text,
      style: context.textTheme.titleMedium?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

String _ago(DateTime? at) {
  final a = careAgo(at, clock.now());
  return a.n == 0 ? a.key.tr() : a.key.tr(args: ['${a.n}']);
}

class _FallCard extends ConsumerStatefulWidget {
  const _FallCard({required this.orgId, required this.member});

  final String orgId;
  final CareMemberRow member;

  @override
  ConsumerState<_FallCard> createState() => _FallCardState();
}

class _FallCardState extends ConsumerState<_FallCard> {
  bool _busy = false;

  Future<void> _done() async {
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final res = await container
        .read(careRepositoryProvider)
        .handleFall(widget.orgId, widget.member.userId);
    container.invalidate(careOverviewProvider(widget.orgId));
    if (!mounted) return;
    setState(() => _busy = false);
    if (res is Error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('care_error'.tr())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    return AppCard(
      color: const Color(0xFFFFE3DA),
      weight: CardWeight.hero,
      padding: const EdgeInsets.all(AppSpacing.base),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'care_fall_title'.tr(),
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(_ago(m.lastFallAt), style: context.textTheme.bodyMedium),
            ],
          ),
          Text(
            'care_fall_body'.tr(args: [m.nickname]),
            style: context.textTheme.titleMedium,
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: _busy ? null : _done,
            child: Text(
              'care_fall_done'.tr(),
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.colorScheme.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveRow extends StatelessWidget {
  const _LiveRow({
    required this.orgId,
    required this.member,
    required this.now,
  });

  final String orgId;
  final CareMemberRow member;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final scheme = context.colorScheme;
    final (dot, status) = m.fallPending
        ? (AppPalette.alert, 'care_status_fall'.tr())
        : m.walkingNow(now)
        ? (AppPalette.success, 'care_status_walking'.tr())
        : (scheme.outlineVariant, 'care_status_idle'.tr());
    return AppCard(
      onTap: () => context.push('/care/member', extra: (orgId, m.userId)),
      padding: const EdgeInsets.all(AppSpacing.base),
      child: Row(
        spacing: AppSpacing.md,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: dot,
              shape: BoxShape.circle,
              border: Border.all(color: scheme.outline, width: 2),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.nickname,
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$status・${'care_last_sync'.tr(args: [_ago(m.lastSyncAt)])}',
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${m.todayActiveMinutes ?? 0}',
                style: context.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                'care_today_minutes'.tr(),
                style: context.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.orgId, required this.member});

  final String orgId;
  final CareMemberRow member;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final scheme = context.colorScheme;
    final (tagText, tagColor) = switch (m.tag) {
      CareTag.manyWorse => ('care_tag_many'.tr(), AppPalette.alert),
      CareTag.someChange => ('care_tag_some'.tr(), AppPalette.dataOrange),
      CareTag.steady => ('care_tag_steady'.tr(), AppPalette.success),
    };
    String chip(CareItem item) {
      final label = switch (item) {
        CareItem.steps => 'care_item_steps'.tr(),
        CareItem.minutes => 'care_item_minutes'.tr(),
        CareItem.rhythm => 'care_item_rhythm'.tr(),
        CareItem.balance => 'care_item_balance'.tr(),
      };
      final pct = m.percentOf(item);
      return pct == null
          ? 'care_chip_worse'.tr(args: [label])
          : 'care_chip_percent'.tr(args: [label, '$pct']);
    }

    Widget chipBox(String text, {required Color fill}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: AppRadius.pillR,
        border: Border.all(color: scheme.outline, width: 2),
      ),
      child: Text(
        text,
        style: context.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    return AppCard(
      onTap: () => context.push('/care/member', extra: (orgId, m.userId)),
      padding: const EdgeInsets.all(AppSpacing.base),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.md,
        children: [
          Row(
            spacing: AppSpacing.md,
            children: [
              CareAvatar(name: m.nickname),
              Expanded(
                child: Text(
                  m.nickname,
                  style: context.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _Pill(text: tagText, color: tagColor),
            ],
          ),
          if (m.worseItems.isNotEmpty || m.worseWeeks > 0)
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final item in m.worseItems)
                  chipBox(chip(item), fill: const Color(0xFFFFE3DA)),
                if (m.worseWeeks > 0)
                  chipBox(
                    'care_weeks'.tr(args: ['${m.worseWeeks}']),
                    fill: scheme.surfaceContainerHighest,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The first character of the name on a disc.
class CareAvatar extends StatelessWidget {
  const CareAvatar({super.key, required this.name, this.size = 54});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final first = name.trim().isEmpty
        ? '?'
        : String.fromCharCode(name.trim().runes.first);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.colorScheme.primaryContainer,
        border: Border.all(color: context.colorScheme.outline, width: 2.5),
      ),
      child: Text(
        first,
        style: context.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
