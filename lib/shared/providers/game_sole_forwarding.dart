import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/ble/sole_sample_bus.dart';
import 'package:silversole/constants.dart';
import 'package:silversole/core/ble/sole_sample_script.dart';
import 'package:silversole/shared/providers/foot_telemetry_provider.dart';
import 'package:silversole/shared/providers/plaza_bridge.dart';
import 'package:silversole/shared/providers/settings_provider.dart';
import 'package:silversole/shared/providers/webview_lifecycle.dart';

/// Every raw sample from every sole, as the script a game page runs —
/// guarded so it only runs on the games' own site ([gameOriginGuard]).
///
/// The foot side and the primary flag are read per sample rather than watched:
/// watching would rebuild this provider — and hand subscribers a new stream —
/// whenever the pairings change, while a lookup in a list of two is free.
final gameSoleScriptsProvider = Provider<Stream<String>>((ref) {
  final origin = PlazaBridge.originOf(Constants.gameUrl);
  return ref.watch(soleSampleBusProvider).stream.map((sample) {
    final key = sample.identityKey;
    final foot = ref
        .read(settingsProvider)
        .pairedDevicesList
        .firstWhereOrNull((d) => d.identityKey == key)
        ?.footSide;
    final primary = ref.read(primarySoleKeyProvider) == key;
    return gameOriginGuard(
      soleSampleScript(sample.data, foot: foot, primary: primary),
      origin,
    );
  });
});

/// Streams the soles to the game in a web view — shared by every page that
/// hosts the H5 games.
///
/// Flutter → JS: each raw sample of each sole goes to `window.onSoleSample`,
/// or — on a page from before two feet — the primary sole's to
/// `window.onImuData` (see [soleSampleScript]). Each script only runs on the
/// games' own origin ([gameOriginGuard]), so a page the web view navigated to
/// elsewhere gets nothing. Nothing is sent until the
/// page has loaded ([soleForwardReady]), and nothing here calls setState:
/// samples arrive at 50 Hz per sole and must never rebuild the page.
mixin GameSoleForwarding<W extends ConsumerStatefulWidget>
    on ConsumerState<W>, WebViewLifecyclePause<W> {
  StreamSubscription<String>? _soleScripts;

  /// Set once the page has loaded and has had a chance to install its
  /// handlers; until then samples are dropped.
  bool soleForwardReady = false;

  /// The web view the samples go to; null until it has been created.
  InAppWebViewController? get soleForwardTarget => lifecycleWebView;

  @override
  void initState() {
    super.initState();
    _soleScripts = ref.read(gameSoleScriptsProvider).listen((script) {
      // Not while the app is in the background or the page is covered: a
      // paused web view would only queue 100 scripts a second for nobody.
      if (!soleForwardReady || webViewSuspended) return;
      soleForwardTarget?.evaluateJavascript(source: script);
    });
  }

  @override
  void dispose() {
    _soleScripts?.cancel();
    super.dispose();
  }
}
