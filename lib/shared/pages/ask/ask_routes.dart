import 'package:go_router/go_router.dart';
import 'package:silversole/shared/pages/ask/ask_page.dart';

/// `/ask` (問銀足), registered by the app router.
GoRoute askRoute() => GoRoute(
  path: '/ask',
  builder: (_, state) => AskPage(initialCode: state.uri.queryParameters['q']),
);
