import 'package:silversole/core/ml/conv_net.dart';
import 'package:silversole/core/personal/online_quantile_norm.dart';
import 'package:silversole/core/personal/personal_head.dart';

/// One analysed 2 s window.
class PersonalWindow {
  PersonalWindow(this.embedding, this.baseLogits, this.logits);

  /// CNN embedding (48 numbers); what [PersonalActivity.teach] stores.
  final List<double> embedding;

  /// The shipped model's logits for the window.
  final List<double> baseLogits;

  /// After personalisation (equal to [baseLogits] while nothing is learned).
  final List<double> logits;

  List<double> get probabilities => PersonalHead.softmax(logits);
}

/// Glue for the personalised activity pipeline: raw sole frames in, window
/// results out. **Not connected to any screen or BLE stream yet**; this is the
/// whole API the later wiring needs.
///
/// Feeding it:
/// - Call [pushFrame] with every raw frame at 50 Hz, `left` and `right` each
///   `[ch0 medial forefoot, ch1 lateral forefoot, ch2 heel]` in raw sensor
///   units (not 0-1). The BLE stream is `SoleSampleBus` in
///   `lib/core/ble/sole_sample_bus.dart`; its `pressure` list is already
///   reordered by `fixPressureChannels`, and this class expects the same order
///   the activity CNN was trained on. Both feet must arrive as a pair.
/// - It returns true every [step] frames once a full window is held; then call
///   [analyze]. The window is scaled with the estimator's bounds at that
///   moment (the experiments in silversole-ml do the same).
/// - Start a separate stretch of data (a quiz segment) with [startSegment] so
///   windows never straddle two segments.
/// - [teach] adds the analysed window as a known action; [observeSelf] offers
///   it for self-labelling. Persist with `PersonalStore` after teaching.
class PersonalActivity {
  PersonalActivity({
    required this.net,
    required this.head,
    required this.norm,
    this.window = 100,
    this.step = 50,
  });

  final ConvNet net;
  final PersonalHead head;
  final OnlineQuantileNorm norm;
  final int window;
  final int step;

  final List<List<double>> _raw = [];
  int _sinceStart = 0;

  /// 校正中 while the percentile estimate is still warming up.
  bool get calibrating => norm.calibrating;

  void startSegment() {
    _raw.clear();
    _sinceStart = 0;
  }

  /// Adds one frame (left and right, 3 raw values each). True when a window
  /// is due.
  bool pushFrame(List<double> left, List<double> right) {
    norm.update(left, right);
    _raw.add([...left, ...right]);
    _sinceStart++;
    if (_raw.length > window) _raw.removeAt(0);
    return _raw.length == window && (_sinceStart - window) % step == 0;
  }

  /// Analyses the latest window (call right after [pushFrame] returned true).
  PersonalWindow analyze() {
    if (_raw.length < window) {
      throw StateError('no full window yet');
    }
    final b = norm.bounds();
    final x = <List<double>>[
      for (var c = 0; c < 6; c++)
        [
          for (final f in _raw)
            ((f[c] - b.lo[c % 3]) / b.span[c % 3]).clamp(0.0, 1.0).toDouble(),
        ],
    ];
    final z = net.embed(x);
    final h = net.head;
    final base = <double>[];
    for (var o = 0; o < h.outCh; o++) {
      var s = h.b[o];
      for (var i = 0; i < h.inCh; i++) {
        s += h.w[o * h.inCh + i] * z[i];
      }
      base.add(s);
    }
    return PersonalWindow(z, base, head.adjust(z, base));
  }

  /// The window is a known action (0 sit, 1 stand, 2 walk...).
  void teach(PersonalWindow w, int classIndex) =>
      head.addKnown(w.embedding, classIndex);

  /// Offers the window for self-labelling; true if it was used.
  bool observeSelf(PersonalWindow w) => head.observe(w.embedding, w.baseLogits);
}
