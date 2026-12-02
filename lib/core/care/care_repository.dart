import 'package:flutter/foundation.dart';
import 'package:silversole/core/care/care_models.dart';
import 'package:silversole/core/error/result.dart';
import 'package:silversole/core/gait/weekly_summary.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the app uploads for one day: only these fields, nothing raw.
class CareDailyUpload {
  const CareDailyUpload({
    required this.day,
    required this.steps,
    required this.activeMinutes,
    required this.rhythm,
    required this.balance,
    required this.stepsState,
    this.falls = const [],
  });

  /// `yyyy-MM-dd`, the phone's local date.
  final String day;
  final int steps;
  final int activeMinutes;
  final SummaryState rhythm;
  final SummaryState balance;
  final SummaryState stepsState;

  /// Times of possible falls today (at most 10 are sent).
  final List<DateTime> falls;

  Map<String, Object?> toParams() => {
    'p_day': day,
    'p_steps': steps.clamp(0, 100000),
    'p_active_minutes': activeMinutes.clamp(0, 1440),
    'p_rhythm': rhythm.wire,
    'p_balance': balance.wire,
    'p_steps_state': stepsState.wire,
    'p_fall_times': [
      for (final t in falls.reversed.take(10).toList().reversed)
        t.toUtc().toIso8601String(),
    ],
  };
}

/// The care station's server calls (`supabase/migrations/20261202150000_care_station.sql`).
/// A failure is always a [CareException].
abstract interface class CareRepository {
  /// Whether this account looks after any org (`am_i_staff`).
  Future<Result<CareStaffInfo>> amIStaff();

  Future<Result<CareOverview>> overview(String orgId);

  Future<Result<CareMemberWeek>> memberWeek(String orgId, String userId);

  /// Org id → whether I share my walking record with that org's caregivers.
  Future<Result<Map<String, bool>>> myShares();

  Future<Result<void>> setShare(String orgId, bool share);

  /// 「已前往處理」: marks this resident's waiting possible falls as handled
  /// (who and when are kept on the server).
  Future<Result<void>> handleFall(String orgId, String userId);

  /// Uploads today's totals. Fails with [CareError.noConsent] when no org
  /// has the sharing switched on (the server stores nothing then).
  Future<Result<void>> uploadDaily(CareDailyUpload upload);
}

/// Calls a Supabase RPC; injected so tests need no client.
typedef CareRpc = Future<dynamic> Function(String fn, Map<String, dynamic> p);

class SupabaseCareRepository implements CareRepository {
  SupabaseCareRepository(this._rpc);

  SupabaseCareRepository.client(SupabaseClient client)
    : this((fn, p) => client.rpc(fn, params: p));

  final CareRpc _rpc;

  @override
  Future<Result<CareStaffInfo>> amIStaff() => _guard(() async {
    final r = _map(await _rpc('am_i_staff', {}));
    return CareStaffInfo(
      orgs: [
        for (final o in (r['orgs'] as List? ?? const []))
          (id: (o as Map)['id'] as String, name: o['name'] as String),
      ],
    );
  });

  @override
  Future<Result<CareOverview>> overview(String orgId) => _guard(() async {
    final r = _map(await _rpc('care_org_overview', {'p_org_id': orgId}));
    return CareOverview(
      orgName: (r['org'] as Map?)?['name'] as String? ?? '',
      members: [
        for (final m in (r['members'] as List? ?? const []))
          CareMemberRow.fromJson(Map<String, dynamic>.from(m as Map)),
      ],
    );
  });

  @override
  Future<Result<CareMemberWeek>> memberWeek(String orgId, String userId) =>
      _guard(
        () async => CareMemberWeek.fromJson(
          _map(
            await _rpc('care_member_week', {
              'p_org_id': orgId,
              'p_user_id': userId,
            }),
          ),
        ),
      );

  @override
  Future<Result<Map<String, bool>>> myShares() => _guard(() async {
    final list = await _rpc('care_my_shares', {}) as List? ?? const [];
    return {
      for (final e in list) (e as Map)['org_id'] as String: e['share'] == true,
    };
  });

  @override
  Future<Result<void>> setShare(String orgId, bool share) => _guard(() async {
    final r = _map(
      await _rpc('care_set_share', {'p_org_id': orgId, 'p_share': share}),
    );
    if (r['ok'] != true) throw CareException(_reason(r['reason']));
  });

  @override
  Future<Result<void>> handleFall(String orgId, String userId) => _guard(
    () async => _rpc('care_fall_handle', {
      'p_org_id': orgId,
      'p_user_id': userId,
    }),
  );

  @override
  Future<Result<void>> uploadDaily(CareDailyUpload upload) => _guard(() async {
    final r = _map(await _rpc('care_upload_daily', upload.toParams()));
    if (r['ok'] != true) throw CareException(_reason(r['reason']));
  });

  static CareError _reason(Object? reason) => switch (reason) {
    'no_consent' => CareError.noConsent,
    'not_member' => CareError.notFound,
    _ => CareError.unknown,
  };

  static Map<String, dynamic> _map(dynamic data) =>
      Map<String, dynamic>.from(data as Map);

  Future<Result<T>> _guard<T>(Future<T> Function() body) async {
    try {
      return Result.ok(await body());
    } on CareException catch (e) {
      return Result.error(e);
    } on PostgrestException catch (e) {
      debugPrint('[care] ${e.code}: ${e.message}');
      return Result.error(
        CareException(switch (e.message) {
          'forbidden' => CareError.forbidden,
          'not_found' => CareError.notFound,
          'rate_limited' => CareError.rateLimited,
          _ => CareError.unknown,
        }),
      );
    } catch (e) {
      debugPrint('[care] $e');
      return const Result.error(CareException(CareError.offline));
    }
  }
}

/// In-memory stand-in for debug builds, tests and screenshots.
class FakeCareRepository implements CareRepository {
  FakeCareRepository({
    this.staff = CareStaffInfo.none,
    this.overviews = const {},
    this.weeks = const {},
    Map<String, bool>? shares,
  }) : shares = {...?shares};

  CareStaffInfo staff;

  /// Org id → overview.
  Map<String, CareOverview> overviews;

  /// `orgId/userId` → week.
  Map<String, CareMemberWeek> weeks;
  final Map<String, bool> shares;
  final List<CareDailyUpload> uploads = [];
  int uploadCalls = 0;

  /// Makes the next calls fail, for offline cases.
  bool offline = false;

  Result<T> _fail<T>() => const Result.error(CareException(CareError.offline));

  @override
  Future<Result<CareStaffInfo>> amIStaff() async =>
      offline ? _fail() : Result.ok(staff);

  @override
  Future<Result<CareOverview>> overview(String orgId) async {
    if (offline) return _fail();
    final o = overviews[orgId];
    return o == null
        ? const Result.error(CareException(CareError.forbidden))
        : Result.ok(o);
  }

  @override
  Future<Result<CareMemberWeek>> memberWeek(String orgId, String userId) async {
    if (offline) return _fail();
    final w = weeks['$orgId/$userId'];
    return w == null
        ? const Result.error(CareException(CareError.notFound))
        : Result.ok(w);
  }

  @override
  Future<Result<Map<String, bool>>> myShares() async =>
      offline ? _fail() : Result.ok({...shares});

  @override
  Future<Result<void>> setShare(String orgId, bool share) async {
    if (offline) return _fail();
    shares[orgId] = share;
    return const Result.ok(null);
  }

  /// `orgId/userId` of every fall marked as handled.
  final List<String> handled = [];

  @override
  Future<Result<void>> handleFall(String orgId, String userId) async {
    if (offline) return _fail();
    handled.add('$orgId/$userId');
    final o = overviews[orgId];
    if (o != null) {
      overviews[orgId] = CareOverview(
        orgName: o.orgName,
        members: [
          for (final m in o.members)
            if (m.userId == userId) m.copyWith(fallPending: false) else m,
        ],
      );
    }
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> uploadDaily(CareDailyUpload upload) async {
    uploadCalls++;
    if (offline) return _fail();
    if (!shares.values.any((s) => s)) {
      return const Result.error(CareException(CareError.noConsent));
    }
    uploads.add(upload);
    return const Result.ok(null);
  }
}
