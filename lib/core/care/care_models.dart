import 'package:silversole/core/gait/weekly_summary.dart';

/// The three status words as the server stores them (`SummaryState.wire`).
SummaryState careStateOf(Object? raw) => switch (raw) {
  'better' => SummaryState.better,
  'same' => SummaryState.same,
  'worse' => SummaryState.worse,
  'one_foot' => SummaryState.oneFoot,
  _ => SummaryState.pending,
};

/// A drop in the daily average of steps or walking minutes against last week
/// of at least this share counts as "worse".
const kCareWorseShare = 0.2;

/// The week-to-week tag on a hand-over card.
enum CareTag {
  /// Two or more things are worse than last week.
  manyWorse,

  /// One thing is worse.
  someChange,

  /// Nothing is worse.
  steady,
}

/// One thing that got worse against last week.
enum CareItem {
  /// Steps per day (a percentage).
  steps,

  /// Walking minutes per day (a percentage).
  minutes,

  /// Rhythm of the steps (the app's status word, no number).
  rhythm,

  /// Left-right balance (the app's status word, no number).
  balance,
}

/// A walker counts as "walking now" when the walking minutes last grew within
/// this long (the phone sends a total about every 15 minutes).
const kCareWalkingWindow = Duration(minutes: 20);

/// One row of the overview as `care_org_overview` returns it.
class CareMemberRow {
  const CareMemberRow({
    required this.userId,
    required this.nickname,
    this.todaySteps,
    this.todayActiveMinutes,
    this.lastSyncAt,
    this.fallPending = false,
    this.lastFallAt,
    this.activeIncreasedAt,
    this.rhythm = SummaryState.pending,
    this.balance = SummaryState.pending,
    this.stepsState = SummaryState.pending,
    this.thisDays = 0,
    this.lastDays = 0,
    this.thisAvgMinutes,
    this.lastAvgMinutes,
    this.thisAvgSteps,
    this.lastAvgSteps,
    this.worseWeeks = 0,
  });

  final String userId;
  final String nickname;
  final int? todaySteps;
  final int? todayActiveMinutes;
  final DateTime? lastSyncAt;

  /// A possible fall nobody has marked as handled yet.
  final bool fallPending;
  final DateTime? lastFallAt;

  /// When today's walking minutes last grew.
  final DateTime? activeIncreasedAt;
  final SummaryState rhythm;
  final SummaryState balance;
  final SummaryState stepsState;

  /// Days with a record this week / last week.
  final int thisDays;
  final int lastDays;

  /// Daily averages over those days.
  final double? thisAvgMinutes;
  final double? lastAvgMinutes;
  final double? thisAvgSteps;
  final double? lastAvgSteps;

  /// How many weeks in a row (this one included) most days had a "worse" word.
  final int worseWeeks;

  CareMemberRow copyWith({bool? fallPending}) => CareMemberRow(
    userId: userId,
    nickname: nickname,
    todaySteps: todaySteps,
    todayActiveMinutes: todayActiveMinutes,
    lastSyncAt: lastSyncAt,
    fallPending: fallPending ?? this.fallPending,
    lastFallAt: lastFallAt,
    activeIncreasedAt: activeIncreasedAt,
    rhythm: rhythm,
    balance: balance,
    stepsState: stepsState,
    thisDays: thisDays,
    lastDays: lastDays,
    thisAvgMinutes: thisAvgMinutes,
    lastAvgMinutes: lastAvgMinutes,
    thisAvgSteps: thisAvgSteps,
    lastAvgSteps: lastAvgSteps,
    worseWeeks: worseWeeks,
  );

  bool walkingNow(DateTime now) {
    final at = activeIncreasedAt;
    final sync = lastSyncAt;
    if (at == null || sync == null) return false;
    return now.difference(at) <= kCareWalkingWindow &&
        now.difference(sync) <= kCareWalkingWindow;
  }

  /// Share lost against last week (`0.3` = 30% less); null when there is
  /// nothing to compare or it did not drop.
  static double? _drop(double? now, double? before, int a, int b) {
    if (a == 0 || b == 0 || now == null || before == null || before <= 0) {
      return null;
    }
    final d = (before - now) / before;
    return d > 0 ? d : null;
  }

  double? get stepsDrop =>
      _drop(thisAvgSteps, lastAvgSteps, thisDays, lastDays);
  double? get minutesDrop =>
      _drop(thisAvgMinutes, lastAvgMinutes, thisDays, lastDays);

  /// What got worse, in the order the card shows it. Steps and minutes need a
  /// drop of [kCareWorseShare]; the other two follow the app's status word.
  List<CareItem> get worseItems => [
    if ((minutesDrop ?? 0) >= kCareWorseShare) CareItem.minutes,
    if ((stepsDrop ?? 0) >= kCareWorseShare) CareItem.steps,
    if (rhythm == SummaryState.worse) CareItem.rhythm,
    if (balance == SummaryState.worse) CareItem.balance,
  ];

  CareTag get tag => switch (worseItems.length) {
    0 => CareTag.steady,
    1 => CareTag.someChange,
    _ => CareTag.manyWorse,
  };

  /// Whole percent for [item] (steps, minutes) or null (status words).
  int? percentOf(CareItem item) {
    final d = switch (item) {
      CareItem.steps => stepsDrop,
      CareItem.minutes => minutesDrop,
      _ => null,
    };
    return d == null ? null : (d * 100).round();
  }

  /// How big the change is, for sorting: more worse items first, then more
  /// weeks in a row, then the bigger drop.
  double get changeScore =>
      worseItems.length * 1000 +
      worseWeeks * 10 +
      ((minutesDrop ?? 0) > (stepsDrop ?? 0)
          ? (minutesDrop ?? 0)
          : (stepsDrop ?? 0));

  static CareMemberRow fromJson(Map<String, dynamic> j) => CareMemberRow(
    userId: j['user_id'] as String,
    nickname: j['nickname'] as String? ?? '',
    todaySteps: (j['today_steps'] as num?)?.toInt(),
    todayActiveMinutes: (j['today_active_minutes'] as num?)?.toInt(),
    lastSyncAt: _time(j['last_sync_at']),
    fallPending: j['fall_pending'] == true,
    lastFallAt: _time(j['last_fall_at']),
    activeIncreasedAt: _time(j['active_increased_at']),
    rhythm: careStateOf(j['rhythm']),
    balance: careStateOf(j['balance']),
    stepsState: careStateOf(j['steps_state']),
    thisDays: (j['this_days'] as num?)?.toInt() ?? 0,
    lastDays: (j['last_days'] as num?)?.toInt() ?? 0,
    thisAvgMinutes: (j['this_avg_active_minutes'] as num?)?.toDouble(),
    lastAvgMinutes: (j['last_avg_active_minutes'] as num?)?.toDouble(),
    thisAvgSteps: (j['this_avg_steps'] as num?)?.toDouble(),
    lastAvgSteps: (j['last_avg_steps'] as num?)?.toDouble(),
    worseWeeks: (j['worse_weeks'] as num?)?.toInt() ?? 0,
  );
}

/// The overview page's data.
class CareOverview {
  const CareOverview({required this.orgName, required this.members});

  final String orgName;
  final List<CareMemberRow> members;

  /// Possible falls waiting to be checked, most recent first.
  List<CareMemberRow> get fallen =>
      sortFallen([for (final m in members) if (m.fallPending) m]);

  /// Everybody, the biggest change first.
  List<CareMemberRow> get byChange => sortByChange(members);

  int walkingCount(DateTime now) =>
      members.where((m) => m.walkingNow(now)).length;
}

/// Biggest change first (see [CareMemberRow.changeScore]); same score by name,
/// so the order is stable.
List<CareMemberRow> sortByChange(Iterable<CareMemberRow> rows) {
  final list = rows.toList();
  list.sort((a, b) {
    final c = b.changeScore.compareTo(a.changeScore);
    return c != 0 ? c : a.nickname.compareTo(b.nickname);
  });
  return list;
}

/// Most recent possible fall first.
List<CareMemberRow> sortFallen(Iterable<CareMemberRow> rows) {
  final list = rows.toList();
  list.sort((a, b) {
    final ta = a.lastFallAt;
    final tb = b.lastFallAt;
    if (ta == null && tb == null) return a.nickname.compareTo(b.nickname);
    if (ta == null) return 1;
    if (tb == null) return -1;
    return tb.compareTo(ta);
  });
  return list;
}

/// One day of one resident.
class CareDay {
  const CareDay({
    required this.day,
    required this.steps,
    required this.activeMinutes,
    required this.falls,
  });

  /// `yyyy-MM-dd`, Taiwan date.
  final String day;
  final int steps;
  final int activeMinutes;
  final int falls;
}

/// One resident's last 14 days.
class CareMemberWeek {
  const CareMemberWeek({
    required this.nickname,
    required this.days,
    required this.rhythm,
    required this.balance,
    required this.stepsState,
    this.lastSyncAt,
    this.aiLine,
    this.today,
  });

  final String nickname;

  /// Days that have a record, oldest first.
  final List<CareDay> days;
  final SummaryState rhythm;
  final SummaryState balance;
  final SummaryState stepsState;
  final DateTime? lastSyncAt;

  /// The latest AI weekly sentence; null when there is none.
  final String? aiLine;

  /// `yyyy-MM-dd`, the server's "today" (Taiwan).
  final String? today;

  /// The 14 calendar days ending today, a day without a record as null.
  List<CareDay?> get fourteen {
    final end = today == null ? null : DateTime.tryParse(today!);
    if (end == null) return [for (final d in days) d];
    final byDay = {for (final d in days) d.day: d};
    return [
      for (var i = 13; i >= 0; i--)
        byDay[_key(DateTime(end.year, end.month, end.day - i))],
    ];
  }

  static String _key(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  static CareMemberWeek fromJson(Map<String, dynamic> j) {
    final days = [
      for (final d in (j['days'] as List? ?? const []))
        CareDay(
          day: (d as Map)['day'] as String,
          steps: (d['steps'] as num).toInt(),
          activeMinutes: (d['active_minutes'] as num).toInt(),
          falls: (d['falls'] as num?)?.toInt() ?? 0,
        ),
    ];
    // The three words are the latest day's.
    final latest = (j['days'] as List? ?? const []).isEmpty
        ? null
        : (j['days'] as List).last as Map;
    return CareMemberWeek(
      nickname: j['nickname'] as String? ?? '',
      days: days,
      rhythm: careStateOf(latest?['rhythm']),
      balance: careStateOf(latest?['balance']),
      stepsState: careStateOf(latest?['steps_state']),
      lastSyncAt: _time(j['last_sync_at']),
      aiLine: (j['ai_line'] as String?)?.trim().isEmpty ?? true
          ? null
          : (j['ai_line'] as String).trim(),
      today: j['today'] as String?,
    );
  }
}

/// The organisations the signed-in account looks after (`am_i_staff`).
class CareStaffInfo {
  const CareStaffInfo({required this.orgs});

  static const none = CareStaffInfo(orgs: []);

  final List<({String id, String name})> orgs;

  bool get isStaff => orgs.isNotEmpty;
}

/// Why a care call failed.
enum CareError { offline, forbidden, notFound, rateLimited, noConsent, unknown }

class CareException implements Exception {
  const CareException(this.error);

  final CareError error;

  @override
  String toString() => 'CareException(${error.name})';
}

DateTime? _time(Object? raw) =>
    raw is String ? DateTime.tryParse(raw)?.toLocal() : null;

/// How long ago [then] was, in whole units for the row ("12 分鐘前"): the key
/// and its number, so the page can word it.
({String key, int n}) careAgo(DateTime? then, DateTime now) {
  if (then == null) return (key: 'care_ago_never', n: 0);
  final d = now.difference(then);
  if (d.inMinutes < 1) return (key: 'care_ago_now', n: 0);
  if (d.inMinutes < 60) return (key: 'care_ago_min', n: d.inMinutes);
  if (d.inHours < 24) return (key: 'care_ago_hour', n: d.inHours);
  return (key: 'care_ago_day', n: d.inDays);
}

