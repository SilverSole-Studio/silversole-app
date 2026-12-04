import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:silversole/core/coach/finding_explanation.dart';
import 'package:silversole/core/coach/focus_area.dart';
import 'package:silversole/core/missions/mission_catalog.dart';

/// Where a day's plan came from. Only the rules (the AI coach in
/// `rule_planner.dart`) make plans; a plan saved by an older build with any
/// other source is not read back and is made again.
enum MissionPlanSource { rule }

/// One mission of the day.
///
/// [focus] and [why] are set when the AI coach picked this game for a weak
/// spot: [focus] is the practice theme, [why] the fixed "main basis" sentence
/// (the wearer's own numbers) kept as a translation key plus arguments so it
/// follows the language the app is in. Missions picked for any other reason
/// have neither.
class MissionPlanItem {
  const MissionPlanItem(
    this.id, {
    this.reason,
    this.focus,
    this.why,
    this.proven = false,
  });

  final String id;

  /// A ready-made line, from plans saved before the coach gave [why]; the
  /// coach itself does not write one.
  final String? reason;
  final FocusArea? focus;
  final FindingExplanation? why;

  /// The game worked for this wearer's [focus] before (see `game_effect.dart`):
  /// the card adds a fixed line saying so.
  final bool proven;

  Map<String, Object?> toJson() => {
    'id': id,
    if (reason != null) 'reason': reason,
    if (focus != null) 'focus': focus!.name,
    if (proven) 'proven': true,
    if (why != null)
      'why': {
        'key': why!.translationKey,
        'args': why!.args,
        if (why!.weeksKey != null) 'weeks_key': why!.weeksKey,
      },
  };

  static FindingExplanation? _decodeWhy(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key'], args = raw['args'], weeksKey = raw['weeks_key'];
    if (key is! String || args is! Map) return null;
    if (weeksKey != null && weeksKey is! String) return null;
    final named = <String, String>{};
    for (final e in args.entries) {
      if (e.key is! String || e.value is! String) return null;
      named[e.key as String] = e.value as String;
    }
    return FindingExplanation(
      translationKey: key,
      args: named,
      weeksKey: weeksKey as String?,
    );
  }

  /// [focus] and [why] that cannot be read are left out: the mission is
  /// still listed, just without its basis.
  static MissionPlanItem? tryFromJson(Object? item) {
    if (item is! Map) return null;
    final id = item['id'], reason = item['reason'];
    if (id is! String || (reason != null && reason is! String)) return null;
    final focus = FocusArea.values.asNameMap()[item['focus']];
    return MissionPlanItem(
      id,
      reason: reason as String?,
      focus: focus,
      why: focus == null ? null : _decodeWhy(item['why']),
      proven: focus != null && item['proven'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MissionPlanItem &&
      other.id == id &&
      other.reason == reason &&
      other.focus == focus &&
      other.proven == proven &&
      other.why?.translationKey == why?.translationKey &&
      other.why?.weeksKey == why?.weeksKey &&
      const MapEquality<String, String>().equals(other.why?.args, why?.args);

  @override
  int get hashCode => Object.hash(
    id,
    reason,
    focus,
    proven,
    why?.translationKey,
    why?.weeksKey,
  );
}

/// The missions picked for one day. Made once, the first time the sheet opens
/// that day, and kept so playing a game never swaps the list under the wearer.
class MissionPlan {
  const MissionPlan({
    required this.day,
    required this.source,
    this.greeting,
    required this.items,
  });

  /// The local date as `yyyy-MM-dd` (a `gaitDateKey`).
  final String day;
  final MissionPlanSource source;
  final String? greeting;
  final List<MissionPlanItem> items;

  String encode() => jsonEncode({
    'day': day,
    'source': source.name,
    if (greeting != null) 'greeting': greeting,
    'items': [for (final i in items) i.toJson()],
  });

  /// Null for anything this app did not write. Ids the catalog does not know
  /// are dropped, so a mission taken out of the app cannot break the sheet;
  /// a plan left with nothing is null.
  static MissionPlan? tryDecode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final day = json['day'];
      final source = MissionPlanSource.values.asNameMap()[json['source']];
      final greeting = json['greeting'];
      final items = json['items'];
      if (day is! String || source == null || items is! List) return null;
      if (greeting != null && greeting is! String) return null;
      final kept = <MissionPlanItem>[];
      for (final item in items) {
        final parsed = MissionPlanItem.tryFromJson(item);
        if (parsed == null) return null;
        if (MissionCatalog.isKnown(parsed.id) &&
            !kept.any((k) => k.id == parsed.id)) {
          kept.add(parsed);
        }
      }
      if (kept.isEmpty) return null;
      return MissionPlan(
        day: day,
        source: source,
        greeting: greeting as String?,
        items: kept,
      );
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MissionPlan &&
      other.day == day &&
      other.source == source &&
      other.greeting == greeting &&
      const ListEquality<MissionPlanItem>().equals(other.items, items);

  @override
  int get hashCode => Object.hash(day, source, greeting, Object.hashAll(items));
}
