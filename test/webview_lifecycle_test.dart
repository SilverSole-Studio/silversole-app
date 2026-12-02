import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silversole/shared/providers/webview_lifecycle.dart';

class _Probe extends ConsumerStatefulWidget {
  const _Probe();
  @override
  ConsumerState<_Probe> createState() => _ProbeState();
}

class _ProbeState extends ConsumerState<_Probe> with WebViewLifecyclePause {
  @override
  InAppWebViewController? get lifecycleWebView => null;

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  test('suspends unless resumed and uncovered', () {
    bool s(AppLifecycleState a, bool c) =>
        webViewShouldSuspend(app: a, covered: c);
    expect(s(AppLifecycleState.resumed, false), isFalse);
    expect(s(AppLifecycleState.resumed, true), isTrue);
    expect(s(AppLifecycleState.paused, false), isTrue);
    expect(s(AppLifecycleState.inactive, false), isTrue);
    expect(s(AppLifecycleState.hidden, false), isTrue);
  });

  testWidgets('suspended in the background and while another page covers it', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: key,
          home: const _Probe(),
        ),
      ),
    );
    bool suspended() => (tester.state(find.byType(_Probe)) as _ProbeState)
        .webViewSuspended;
    expect(suspended(), isFalse);

    // Another page pushed on top: covered; back: shown again.
    key.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(suspended(), isTrue);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(suspended(), isFalse);

    // A dialog does not cover it: the game stays visible behind.
    showDialog<void>(
      context: key.currentContext!,
      builder: (_) => const AlertDialog(),
    );
    await tester.pumpAndSettle();
    expect(suspended(), isFalse);
    key.currentState!.pop();
    await tester.pumpAndSettle();

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(suspended(), isTrue);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(suspended(), isFalse);
  });
}
