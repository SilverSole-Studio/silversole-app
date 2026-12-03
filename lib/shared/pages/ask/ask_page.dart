import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/ask/qa_bank.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/ask_provider.dart';
import 'package:silversole/shared/widgets/app_card.dart';
import 'package:url_launcher/url_launcher.dart';

/// `/ask` — 問銀足 for a family member: a search box, topic tags and a list of
/// fixed questions with written answers and their sources. Offline, and no AI:
/// every answer is text in `assets/ask/qa_bank.json`. A search that touches a
/// medical word always shows the same hand-over card (see a professional, the
/// 1966 line, 119 for an emergency).
class AskPage extends ConsumerStatefulWidget {
  const AskPage({super.key, this.initialCode});

  /// A question to open on arrival, shown first (from the report's AI card).
  final String? initialCode;

  @override
  ConsumerState<AskPage> createState() => _AskPageState();
}

class _AskPageState extends ConsumerState<AskPage> {
  final _controller = TextEditingController();
  String _query = '';
  String? _category;
  String? _open;

  @override
  void initState() {
    super.initState();
    _open = widget.initialCode;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setQuery(String v) => setState(() {
    _query = v;
    _open = null;
  });

  void _setCategory(String? c) => setState(() {
    _category = c;
    _open = null;
  });

  @override
  Widget build(BuildContext context) {
    final bank = ref.watch(qaBankProvider);
    return Scaffold(
      backgroundColor: context.careBackground,
      appBar: AppBar(
        backgroundColor: context.careBackground,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(LucideIcons.arrowLeft),
        ),
        title: Text('ask_title'.tr(), style: context.textTheme.headlineSmall),
      ),
      body: SafeArea(
        child: bank.when(
          data: _content,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: Text(
              'ask_not_found'.tr(),
              style: context.textTheme.titleLarge,
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(QaBank bank) {
    final result = bank.search(_query, category: _category);
    // Arrived with a question: it comes first, already open.
    final pinned = widget.initialCode;
    final items = [
      ...result.items.where((i) => i.code == pinned),
      ...result.items.where((i) => i.code != pinned),
    ];
    final searching = _query.trim().isNotEmpty;
    final notFound = searching && result.items.isEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.base,
            AppSpacing.sm,
            AppSpacing.base,
            AppSpacing.sm,
          ),
          child: _SearchBox(
            controller: _controller,
            onChanged: _setQuery,
            onClear: () {
              _controller.clear();
              _setQuery('');
            },
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.base,
              AppSpacing.xs,
              AppSpacing.base,
              AppSpacing.xl,
            ),
            children: [
              _Tags(
                categories: bank.categories,
                selected: _category,
                onSelected: _setCategory,
              ),
              const SizedBox(height: AppSpacing.md),
              if (result.medical) ...[
                _MedicalCard(reply: bank.medicalReply),
                const SizedBox(height: AppSpacing.lg),
              ],
              if (notFound) ...[
                Text('ask_not_found'.tr(), style: context.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'ask_not_found_sub'.tr(),
                  style: context.textTheme.bodyLarge?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                for (final c in bank.categories) ...[
                  _TopicRow(
                    name: c.name,
                    onTap: () {
                      _controller.clear();
                      setState(() {
                        _query = '';
                        _category = c.id;
                        _open = null;
                      });
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ] else
                for (final item in items) ...[
                  _QaTile(
                    item: item,
                    open: _open == item.code,
                    onTap: () => setState(
                      () => _open = _open == item.code ? null : item.code,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              const SizedBox(height: AppSpacing.sm),
              Text(
                'ask_footer'.tr(),
                textAlign: TextAlign.center,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final line = context.isMascot
        ? context.mascot.line
        : context.colorScheme.outline;
    final shape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: line, width: context.isMascot ? 2 : 1),
    );
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: context.textTheme.titleMedium,
        decoration: InputDecoration(
          hintText: 'ask_search_hint'.tr(),
          hintStyle: context.textTheme.titleMedium?.copyWith(
            color: context.colorScheme.onSurfaceVariant,
          ),
          filled: true,
          fillColor: context.isMascot
              ? context.mascot.card
              : context.colorScheme.surface,
          prefixIcon: const Icon(LucideIcons.search),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'ask_clear'.tr(),
                  icon: const Icon(LucideIcons.x),
                  onPressed: onClear,
                ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.base,
            vertical: 14,
          ),
          border: shape,
          enabledBorder: shape,
          focusedBorder: shape,
        ),
      ),
    );
  }
}

class _Tags extends StatelessWidget {
  const _Tags({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<QaCategory> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      _Pill(
        label: 'ask_all'.tr(),
        on: selected == null,
        onTap: () => onSelected(null),
      ),
      for (final c in categories)
        _Pill(
          label: c.name,
          on: selected == c.id,
          onTap: () => onSelected(selected == c.id ? null : c.id),
        ),
    ],
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.on, required this.onTap});

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mascot = context.isMascot;
    final scheme = context.colorScheme;
    final fill = on
        ? (mascot ? context.mascot.gold : scheme.primary)
        : (mascot ? context.mascot.card : scheme.surface);
    final fg = on
        ? (mascot ? context.mascot.onGold : scheme.onPrimary)
        : (mascot ? context.mascot.ink : scheme.onSurface);
    final line = mascot ? context.mascot.line : scheme.outlineVariant;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: AppRadius.pillR,
            border: Border.all(color: line, width: mascot ? 2 : 1),
          ),
          child: Text(
            label,
            style: context.textTheme.titleMedium?.copyWith(color: fg),
          ),
        ),
      ),
    );
  }
}

class _QaTile extends StatelessWidget {
  const _QaTile({required this.item, required this.open, required this.onTap});

  final QaItem item;
  final bool open;
  final VoidCallback onTap;

  Future<void> _openUrl() async {
    final uri = Uri.tryParse(item.url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // No browser to open it in; the source line is still on screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: AppSpacing.sm,
            children: [
              Expanded(
                child: Text(
                  item.question,
                  style: context.textTheme.titleMedium,
                ),
              ),
              Icon(open ? LucideIcons.chevronUp : LucideIcons.chevronDown),
            ],
          ),
          if (open) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              item.answer,
              style: context.textTheme.bodyLarge?.copyWith(height: 1.55),
            ),
            if (item.source.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                '${'ask_source'.tr()}：${item.source}',
                style: context.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (item.url.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _openUrl,
                  icon: const Icon(LucideIcons.externalLink, size: 16),
                  label: Text(
                    'ask_open_link'.tr(),
                    style: context.textTheme.titleSmall,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  const _TopicRow({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
    weight: CardWeight.quiet,
    onTap: onTap,
    child: Row(
      children: [
        Expanded(child: Text(name, style: context.textTheme.titleMedium)),
        const Icon(LucideIcons.chevronRight),
      ],
    ),
  );
}

/// The one fixed hand-over for medical wording: the reply from the bank, then
/// the two numbers. Never generated.
class _MedicalCard extends StatelessWidget {
  const _MedicalCard({required this.reply});

  final String reply;

  Future<void> _dial(String number) async {
    try {
      await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {
      // Not a phone; the number is on screen.
    }
  }

  @override
  Widget build(BuildContext context) {
    final mascot = context.isMascot;
    return AppCard(
      weight: CardWeight.hero,
      color: mascot ? context.mascot.cardWarm : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xs,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              Icon(LucideIcons.stethoscope, color: context.accent),
              Expanded(
                child: Text(reply, style: context.textTheme.titleMedium),
              ),
            ],
          ),
          _CallRow(
            icon: LucideIcons.phone,
            label: 'ask_call_1966'.tr(),
            onTap: () => _dial('1966'),
          ),
          _CallRow(
            icon: LucideIcons.siren,
            label: 'ask_call_119'.tr(),
            onTap: () => _dial('119'),
          ),
        ],
      ),
    );
  }
}

class _CallRow extends StatelessWidget {
  const _CallRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        spacing: AppSpacing.sm,
        children: [
          Icon(icon, size: 22, color: context.accent),
          Expanded(child: Text(label, style: context.textTheme.titleMedium)),
        ],
      ),
    ),
  );
}
