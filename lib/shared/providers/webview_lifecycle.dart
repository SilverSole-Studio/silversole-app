import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether a web view should be paused: the app is not in the foreground
/// (paused, inactive, hidden), or another page has been pushed over this one.
bool webViewShouldSuspend({
  required AppLifecycleState app,
  required bool covered,
}) => app != AppLifecycleState.resumed || covered;

/// Pauses a page's web view while nobody can see it, resumes it on return.
///
/// A game page runs its render loop, timers and audio whether or not it is on
/// screen; on a phone that is a hot, draining background load. Android:
/// `WebView.onPause` plus `pauseTimers` stops layout, JS timers and
/// `requestAnimationFrame`. iOS suspends a web view of a backgrounded app on
/// its own, and the web-side `pauseTimers` there is a JS shim that is not worth
/// the risk, so nothing is added on iOS.
///
/// The web games already stop their own loops on `visibilitychange` (see
/// `engine.js`); this is the platform-level half of the same thing.
///
/// "Covered" = a page pushed on top of this one (its route's
/// `secondaryAnimation` runs). A dialog or bottom sheet does not count: the
/// game stays visible behind it.
mixin WebViewLifecyclePause<W extends ConsumerStatefulWidget>
    on ConsumerState<W> {
  /// The web view to pause; null until it has been created.
  InAppWebViewController? get lifecycleWebView;

  AppLifecycleListener? _appLifecycle;
  AppLifecycleState _appState = AppLifecycleState.resumed;
  Animation<double>? _coverAnimation;
  bool _covered = false;
  bool _webViewPaused = false;

  /// True while the web view is (being) paused. Callers use it to stop feeding
  /// it data nobody will see.
  bool get webViewSuspended =>
      webViewShouldSuspend(app: _appState, covered: _covered);

  @override
  void initState() {
    super.initState();
    _appState =
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    _appLifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _appState = state;
        syncWebViewLifecycle();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(animation, _coverAnimation)) {
      _coverAnimation?.removeStatusListener(_onCoverStatus);
      _coverAnimation = animation?..addStatusListener(_onCoverStatus);
      _onCoverStatus(animation?.status ?? AnimationStatus.dismissed);
    }
  }

  void _onCoverStatus(AnimationStatus status) {
    _covered = status != AnimationStatus.dismissed;
    syncWebViewLifecycle();
  }

  /// Applies the current state to the web view; safe to call any time (also
  /// right after the web view is created).
  void syncWebViewLifecycle() {
    final suspend = webViewSuspended;
    if (suspend == _webViewPaused) return;
    final c = lifecycleWebView;
    if (c == null) return;
    _webViewPaused = suspend;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    unawaited(_apply(c, suspend));
  }

  Future<void> _apply(InAppWebViewController c, bool suspend) async {
    try {
      if (suspend) {
        await c.pause();
        await c.pauseTimers();
      } else {
        await c.resume();
        await c.resumeTimers();
      }
    } catch (e) {
      debugPrint('web view ${suspend ? 'pause' : 'resume'} failed: $e');
    }
  }

  @override
  void dispose() {
    _coverAnimation?.removeStatusListener(_onCoverStatus);
    _appLifecycle?.dispose();
    // Timers are global on Android: never leave them stopped behind us.
    final c = lifecycleWebView;
    if (_webViewPaused &&
        c != null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_apply(c, false));
    }
    super.dispose();
  }
}
