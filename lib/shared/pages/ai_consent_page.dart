import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/data_improve_consent_provider.dart';
import 'package:silversole/shared/widgets/privacy_policy_link.dart';

/// What the wearer chose. [improve] is null when it was not asked (the page
/// opened from the AI card or the AI row only asks about AI).
typedef PrivacyChoice = ({bool ai, bool? improve});

/// 隱私與資料 (user 2026-12-04：同意書不直覺，照業界一頁一問): one question a
/// page, a picture, one line, and two equal buttons 「好」／「先不要」, the
/// way Apple asks about analytics and Garmin about data on first open. The
/// fine print sits behind 「了解更多」. On first open both questions are asked
/// in turn; from the AI card or 設定 only the AI one.
///
/// Null when it was closed without an answer (only when [firstRun] is false).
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

/// Asks, and saves the answers. Returns the AI answer, or null when the page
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
  if (choice.improve case final improve?) {
    await ref.read(dataImproveConsentProvider.notifier).set(improve);
  }
  return answer;
}

/// On first open: the privacy questions, once, when the AI question was never
/// answered. Before the reminder question, after any update prompt.
Future<void> askPrivacyFirstTime(BuildContext context, WidgetRef ref) async {
  if (!ref.read(aiMissionsEnabledProvider)) return;
  final consent = await ref.read(aiMissionsConsentProvider.future);
  if (consent != AiMissionsConsent.unset || !context.mounted) return;
  await askAiConsent(context, ref, firstRun: true);
}

class AiConsentPage extends StatefulWidget {
  const AiConsentPage({super.key, this.firstRun = false});

  /// Both questions, no close button and no back: the first open needs an
  /// answer. Otherwise only the AI question, with a close button.
  final bool firstRun;

  @override
  State<AiConsentPage> createState() => _AiConsentPageState();
}

class _AiConsentPageState extends State<AiConsentPage> {
  /// The AI answer once given; then the page moves to the second question.
  bool? _ai;

  void _answer(bool yes) {
    if (widget.firstRun && _ai == null) {
      setState(() => _ai = yes);
      return;
    }
    Navigator.of(context).pop<PrivacyChoice>(
      widget.firstRun ? (ai: _ai!, improve: yes) : (ai: yes, improve: null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onImprove = widget.firstRun && _ai != null;
    return PopScope(
      canPop: !widget.firstRun,
      // On the second question, back (the arrow or the phone's own) returns
      // to the first; the first open still needs an answer to leave.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && onImprove) setState(() => _ai = null);
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: onImprove
              ? IconButton(
                  key: const Key('privacy_back'),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: const Icon(LucideIcons.arrowLeft),
                  onPressed: () => setState(() => _ai = null),
                )
              : null,
          title: widget.firstRun
              ? Text(
                  'privacy_step'.tr(args: [onImprove ? '2' : '1', '2']),
                  style: context.textTheme.titleSmall?.copyWith(
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                )
              : null,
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
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: onImprove
                ? _Question(
                    key: const Key('ai_consent_improve'),
                    icon: LucideIcons.chartLine,
                    title: 'privacy_improve_ask'.tr(),
                    body: 'privacy_improve_short'.tr(),
                    detail: [
                      'privacy_improve_body'.tr(),
                      'privacy_improve_free'.tr(),
                    ],
                    yesKey: const Key('improve_consent_yes'),
                    noKey: const Key('improve_consent_no'),
                    onAnswer: _answer,
                  )
                : _Question(
                    key: const Key('ai_consent_ai'),
                    icon: LucideIcons.sparkles,
                    title: 'ai_consent_heading'.tr(),
                    body: 'privacy_ai_short'.tr(),
                    detail: [
                      'ai_consent_where'.tr(),
                      'ai_consent_why'.tr(),
                      'ai_consent_free'.tr(),
                    ],
                    yesKey: const Key('ai_consent_yes'),
                    noKey: const Key('ai_consent_no'),
                    onAnswer: _answer,
                  ),
          ),
        ),
      ),
    );
  }
}

/// One question: a picture, the question, one line, 「了解更多」, and two
/// equal buttons.
class _Question extends StatelessWidget {
  const _Question({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.detail,
    required this.yesKey,
    required this.noKey,
    required this.onAnswer,
  });

  final IconData icon;
  final String title;
  final String body;
  final List<String> detail;
  final Key yesKey;
  final Key noKey;
  final ValueChanged<bool> onAnswer;

  void _more(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              Text(title, style: sheetContext.textTheme.titleMedium),
              for (final d in detail)
                Text(d, style: sheetContext.textTheme.bodyLarge),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => openPrivacyPolicy(sheetContext),
                  child: Text('privacy_policy'.tr()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.base,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.base,
                children: [
                  const SizedBox(height: AppSpacing.xl),
                  Center(
                    child: Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        color: context.accent.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 56, color: context.accent),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: context.textTheme.headlineSmall,
                  ),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: context.textTheme.bodyLarge,
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () => _more(context),
                      child: Text('privacy_learn_more'.tr()),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.md,
            children: [
              FilledButton(
                key: yesKey,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: () => onAnswer(true),
                child: Text('privacy_yes'.tr()),
              ),
              OutlinedButton(
                key: noKey,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: () => onAnswer(false),
                child: Text('privacy_not_now'.tr()),
              ),
              Text(
                'privacy_change_later'.tr(),
                textAlign: TextAlign.center,
                style: context.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
