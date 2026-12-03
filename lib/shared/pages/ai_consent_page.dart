import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/data_improve_consent_provider.dart';
import 'package:silversole/shared/widgets/privacy_policy_link.dart';

/// What the wearer chose on the privacy page.
typedef PrivacyChoice = ({bool ai, bool improve});

/// 隱私與資料 (user 2026-12-04：要同意的太多，整併同一頁、照業界做法): the one
/// page for everything optional the app sends, shown once when the app first
/// opens. Each item is a switch, on to start with, that the wearer can turn
/// off before agreeing; 「同意並開始」 saves the switches, 「都不要」 turns both
/// off. Laid out the way Garmin, Huawei Health and Fitbit ask on first open;
/// both can be changed later in 設定 › 隱私與資料.
///
/// Null when it was not answered (only possible when [firstRun] is false).
Future<PrivacyChoice?> showAiConsentPage(
  BuildContext context, {
  bool firstRun = false,
}) {
  // The root navigator can sit above the caller's ProviderScope.
  final container = ProviderScope.containerOf(context, listen: false);
  return Navigator.of(context, rootNavigator: true).push<PrivacyChoice>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => UncontrolledProviderScope(
        container: container,
        child: AiConsentPage(firstRun: firstRun),
      ),
    ),
  );
}

/// Asks, and saves both answers. Returns the AI answer, or null when the page
/// was closed without one.
Future<AiMissionsConsent?> askAiConsent(
  BuildContext context,
  WidgetRef ref, {
  bool firstRun = false,
}) async {
  final choice = await showAiConsentPage(context, firstRun: firstRun);
  if (choice == null) return null;
  final answer = choice.ai ? AiMissionsConsent.yes : AiMissionsConsent.no;
  await ref.read(aiMissionsConsentProvider.notifier).set(answer);
  await ref.read(dataImproveConsentProvider.notifier).set(choice.improve);
  return answer;
}

/// On first open: the privacy page, once, when the AI question was never
/// answered. Before the reminder question, after any update prompt.
Future<void> askPrivacyFirstTime(BuildContext context, WidgetRef ref) async {
  if (!ref.read(aiMissionsEnabledProvider)) return;
  final consent = await ref.read(aiMissionsConsentProvider.future);
  if (consent != AiMissionsConsent.unset || !context.mounted) return;
  await askAiConsent(context, ref, firstRun: true);
}

class AiConsentPage extends StatefulWidget {
  const AiConsentPage({super.key, this.firstRun = false});

  /// No close button and no back: the first-open page needs an answer.
  final bool firstRun;

  @override
  State<AiConsentPage> createState() => _AiConsentPageState();
}

class _AiConsentPageState extends State<AiConsentPage> {
  bool _ai = true;
  bool _improve = true;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.firstRun,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text('privacy_data_title'.tr()),
          actions: [
            if (!widget.firstRun)
              IconButton(
                key: const Key('ai_consent_close'),
                tooltip: 'ai_consent_close'.tr(),
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.of(context).pop(),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.base,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.base,
                    children: [
                      Text(
                        'privacy_data_lead'.tr(),
                        style: context.textTheme.bodyLarge,
                      ),
                      _Choice(
                        key: const Key('ai_consent_ai'),
                        icon: LucideIcons.sparkles,
                        title: 'privacy_ai_title'.tr(),
                        body: 'privacy_ai_body'.tr(),
                        detail: 'ai_consent_where'.tr(),
                        value: _ai,
                        onChanged: (v) => setState(() => _ai = v),
                      ),
                      _Choice(
                        key: const Key('ai_consent_improve'),
                        icon: LucideIcons.chartLine,
                        title: 'data_improve_title'.tr(),
                        body: 'privacy_improve_body'.tr(),
                        value: _improve,
                        onChanged: (v) => setState(() => _improve = v),
                      ),
                      Text(
                        'privacy_data_change'.tr(),
                        style: context.textTheme.bodyMedium?.copyWith(
                          color: context.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => openPrivacyPolicy(context),
                          child: Text('privacy_policy'.tr()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.base,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.md,
                  children: [
                    FilledButton(
                      key: const Key('ai_consent_yes'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      onPressed: () => Navigator.of(
                        context,
                      ).pop<PrivacyChoice>((ai: _ai, improve: _improve)),
                      child: Text('privacy_agree_start'.tr()),
                    ),
                    OutlinedButton(
                      key: const Key('ai_consent_no'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                      ),
                      onPressed: () => Navigator.of(
                        context,
                      ).pop<PrivacyChoice>((ai: false, improve: false)),
                      child: Text('privacy_decline_all'.tr()),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One optional item: what it does in a line, the fine print folded under
/// it, and its switch.
class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.value,
    required this.onChanged,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.base),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            Row(
              spacing: AppSpacing.md,
              children: [
                Icon(icon, color: context.accent),
                Expanded(
                  child: Text(title, style: context.textTheme.titleMedium),
                ),
                Switch(value: value, onChanged: onChanged),
              ],
            ),
            Text(body, style: context.textTheme.bodyLarge),
            if (detail case final d?)
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title: Text(
                    'privacy_more'.tr(),
                    style: context.textTheme.labelLarge?.copyWith(color: muted),
                  ),
                  children: [
                    Text(
                      d,
                      style: context.textTheme.bodyMedium?.copyWith(
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
