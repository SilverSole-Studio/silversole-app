import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:silversole/core/theme/theme.dart';
import 'package:silversole/core/utils/useful_extension.dart';
import 'package:silversole/shared/providers/ai_missions_provider.dart';
import 'package:silversole/shared/providers/data_improve_consent_provider.dart';

/// Shows the AI consent page full screen. True for 同意, false for 不同意,
/// null when it is closed some other way (the close button, the back key):
/// that is no answer, so the caller asks again next time.
Future<bool?> showAiConsentPage(BuildContext context) {
  // The root navigator can sit above the caller's ProviderScope; hand the
  // page the caller's container so its optional tick can read and save.
  final container = ProviderScope.containerOf(context, listen: false);
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => UncontrolledProviderScope(
        container: container,
        child: const AiConsentPage(),
      ),
    ),
  );
}

/// Asks, and saves what the wearer answered. Returns the saved answer, or
/// null when they closed the page without answering.
Future<AiMissionsConsent?> askAiConsent(
  BuildContext context,
  WidgetRef ref,
) async {
  final agreed = await showAiConsentPage(context);
  if (agreed == null) return null;
  final answer = agreed ? AiMissionsConsent.yes : AiMissionsConsent.no;
  await ref.read(aiMissionsConsentProvider.notifier).set(answer);
  // "Disagree" takes the data-improvement tick with it (user 12/3：按不同意
  // 就一起取消); it can still be turned on alone in Settings.
  if (!agreed) await ref.read(dataImproveConsentProvider.notifier).set(false);
  return answer;
}

/// The one electronic consent for the app's AI features: what is sent, where
/// it goes, what it is for, that the rest of the app works without it, and
/// that it can be turned off in Settings. It covers the weekly gait sentence
/// only: the daily missions are picked on the phone and send nothing.
///
/// Laid out the way health wearables ask for it (Apple Health, Garmin, Fitbit):
/// one page of plain sections, then two equal buttons — agreeing is never the
/// only way out.
class AiConsentPage extends StatelessWidget {
  const AiConsentPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text('ai_consent_page_title'.tr()),
        actions: [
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.base,
                  children: [
                    Row(
                      spacing: AppSpacing.md,
                      children: [
                        Icon(
                          LucideIcons.sparkles,
                          size: 32,
                          color: context.accent,
                        ),
                        Expanded(
                          child: Text(
                            'ai_consent_heading'.tr(),
                            style: context.textTheme.headlineSmall,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'ai_consent_lead'.tr(),
                      style: context.textTheme.bodyLarge,
                    ),
                    _Section(
                      title: 'ai_consent_sec_what'.tr(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpacing.md,
                        children: [
                          _Item(
                            key: const Key('ai_consent_item_weekly'),
                            text: 'ai_consent_item_weekly'.tr(),
                            tag: 'ai_consent_tag_weekly'.tr(),
                          ),
                        ],
                      ),
                    ),
                    _Section(
                      title: 'ai_consent_sec_where'.tr(),
                      child: Text(
                        'ai_consent_where'.tr(),
                        style: context.textTheme.bodyLarge,
                      ),
                    ),
                    _Section(
                      title: 'ai_consent_sec_why'.tr(),
                      child: Text(
                        'ai_consent_why'.tr(),
                        style: context.textTheme.bodyLarge,
                      ),
                    ),
                    _Section(
                      title: 'ai_consent_sec_free'.tr(),
                      child: Text(
                        'ai_consent_free'.tr(),
                        style: context.textTheme.bodyLarge,
                      ),
                    ),
                    _Section(
                      title: 'ai_consent_sec_change'.tr(),
                      child: Text(
                        'ai_consent_change'.tr(),
                        style: context.textTheme.bodyLarge,
                      ),
                    ),
                    // 2026-12-03 user：資料改進另外勾，預設不勾，不影響上面的同意。
                    _Section(
                      title: 'ai_consent_sec_improve'.tr(),
                      child: const _ImproveCheck(),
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
                    onPressed: () => Navigator.of(context).pop(true),
                    child: Text('ai_consent_yes'.tr()),
                  ),
                  OutlinedButton(
                    key: const Key('ai_consent_no'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                    ),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text('ai_consent_no'.tr()),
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

/// The separate, optional tick for using de-identified figures to improve the
/// analysis. Saved as soon as it changes, whichever button is pressed after.
class _ImproveCheck extends ConsumerWidget {
  const _ImproveCheck();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(dataImproveConsentProvider).value ?? false;
    return CheckboxListTile(
      key: const Key('ai_consent_improve'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: on,
      onChanged: (v) =>
          ref.read(dataImproveConsentProvider.notifier).set(v ?? false),
      title: Text(
        'ai_consent_improve'.tr(),
        style: context.textTheme.bodyLarge,
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        Text(title, style: context.textTheme.titleMedium),
        child,
      ],
    );
  }
}

/// One thing that is sent, and which feature it is for.
class _Item extends StatelessWidget {
  const _Item({super.key, required this.text, required this.tag});

  final String text;
  final String tag;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.md,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: context.colorScheme.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [
              Text(text, style: context.textTheme.bodyLarge),
              Text(
                tag,
                style: context.textTheme.labelMedium?.copyWith(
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
