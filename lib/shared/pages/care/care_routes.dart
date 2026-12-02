import 'package:go_router/go_router.dart';
import 'package:silversole/shared/pages/care/care_member_page.dart';
import 'package:silversole/shared/pages/care/care_station_page.dart';

/// `/care` (銀足照護站) and `/care/member`, registered by the app router.
/// The page itself shows nothing for an account that is not a caregiver
/// (the server answers `forbidden`); the entry on 「我的」 is what hides it.
GoRoute careRoute() => GoRoute(
  path: '/care',
  builder: (_, _) => const CareStationPage(),
  routes: [
    GoRoute(
      path: 'member',
      builder: (_, state) {
        final (orgId, userId) = state.extra! as (String, String);
        return CareMemberPage(orgId: orgId, userId: userId);
      },
    ),
  ],
);
