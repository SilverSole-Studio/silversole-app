import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:silversole/shared/dialogs/basic_dialog.dart';

/// The small gold 「搶先體驗」 pill that sits to the right of a new feature's
/// title. One widget for every look, so the AI weekly line, 問銀足, today's
/// missions and the gait analysis all say it the same way.
///
/// Plain text on a gold pill: no icon, no drawing. Tapping it opens a short
/// note that the feature is new and free while it is in early access. The
/// colours are fixed (not from the theme) so the tag reads the same on the
/// light, dark, paper and town looks.
class EarlyAccessTag extends StatelessWidget {
  const EarlyAccessTag({super.key});

  static const tagKey = Key('early-access-tag');

  static const _gold = Color(0xFFF6C343);
  static const _ink = Color(0xFF3F2C00);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'early_access_tag'.tr(),
    excludeSemantics: true,
    child: GestureDetector(
      key: tagKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => showBasicDialog(
        context,
        title: 'early_access_tag'.tr(),
        text: 'early_access_note'.tr(),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: _gold,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          'early_access_tag'.tr(),
          maxLines: 1,
          style: const TextStyle(
            fontSize: 14,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
      ),
    ),
  );
}

/// 「AI 智慧教練」 pill on today's missions (user 2026-12-03), the same shape
/// as [EarlyAccessTag] in green. Tapping it says plainly how the missions are
/// picked: from the wearer's own record on this phone, by the app's rules —
/// no language model is asked.
class AiCoachTag extends StatelessWidget {
  const AiCoachTag({super.key});

  static const tagKey = Key('ai-coach-tag');

  static const _fill = Color(0xFFCDE8B5);
  static const _ink = Color(0xFF1F3A12);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'ai_coach_tag'.tr(),
    excludeSemantics: true,
    child: GestureDetector(
      key: tagKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => showBasicDialog(
        context,
        title: 'ai_coach_tag'.tr(),
        text: 'ai_coach_note'.tr(),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: _fill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _ink, width: 1.5),
        ),
        child: Text(
          'ai_coach_tag'.tr(),
          maxLines: 1,
          style: const TextStyle(
            fontSize: 14,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
      ),
    ),
  );
}
