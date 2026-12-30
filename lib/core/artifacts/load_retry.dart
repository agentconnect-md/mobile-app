import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../api/api_client.dart';
import '../api/artifact_shares.dart' show artifactShareRevisionChanged;
import 'files.dart';

/// Why opening an artifact failed (artifacts.md §11.8; the console's `lib/load-failure.ts`).
enum LoadFailure {
  /// No answer at all.
  unreachable,

  /// The server or the store answered with something that passes: 408, 425, 429, 5xx, a refused signature.
  server,
  gone,
  denied,
  refused,

  /// Not a read that failed, but what was read: a file that can't be parsed, saved or drawn.
  unknown;

  /// Whether waiting can help.
  bool get passes => this == unreachable || this == server;
}

LoadFailure loadFailureOf(Object error) {
  switch (error) {
    // The store also refuses an expired signature, which the next read signs again.
    case SignedFetchException(:final status):
      return status == 404 || status == 410 ? LoadFailure.gone : LoadFailure.server;
    // The share viewer is already reading the newer revision.
    case ApiException(code: artifactShareRevisionChanged):
      return LoadFailure.server;
    case ApiException(:final status):
      if (status == 404 || status == 410) return LoadFailure.gone;
      if (status == 401 || status == 403) return LoadFailure.denied;
      if (status == 0 || status == 408 || status == 425 || status == 429 || status >= 500) return LoadFailure.server;
      return LoadFailure.refused;
    case BadResponseException():
      return LoadFailure.server;
    case NetworkException() || SocketException() || HttpException() || TlsException() || TimeoutException():
      return LoadFailure.unreachable;
  }
  return LoadFailure.unknown;
}

/// Tries a read again by itself while waiting can help, as the console's `useLoadRetry` does: seven pauses, about a
/// minute and a half in all, and never past two minutes. Nothing is asked while the app is in the background. Coming
/// back to it, or the network returning, starts over, also after trying has stopped.
class LoadRetry extends ChangeNotifier with WidgetsBindingObserver {
  LoadRetry(this._load) {
    WidgetsBinding.instance.addObserver(this);
    _visible = _shows(WidgetsBinding.instance.lifecycleState);
  }

  /// Reads again; it ends in [failed] or [succeeded].
  final void Function() _load;

  static const pauses = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 30),
  ];
  static const limit = Duration(seconds: 120);

  /// The least time between a failure and the try that the network or the app returning brings.
  static const _wakeGap = Duration(seconds: 2);
  static const _wake = Duration(milliseconds: 300);

  /// Failures in a row before the wait is explained rather than just shown as loading.
  static const _explainAfter = 3;

  LoadFailure? _failure;
  Timer? _timer;
  StreamSubscription<void>? _network;
  bool _stopped = false;
  bool _loading = true;
  bool _woken = false;
  bool _visible = true;
  bool _disposed = false;
  int _failures = 0;
  DateTime? _since;
  DateTime? _last;

  /// What to say once trying has stopped, or at once where waiting can't help; null while it still may succeed.
  LoadFailure? get problem => _stopped ? _failure : null;

  /// Why it is taking long, while it is still being tried; null for the first few tries.
  LoadFailure? get waitingOn => !_stopped && _failures >= _explainAfter ? _failure : null;

  /// A new read, begun by the caller.
  void start() {
    _reset();
    _loading = true;
  }

  /// The person asks for another try.
  void retry() {
    start();
    _load();
    if (!_disposed) notifyListeners();
  }

  void succeeded() {
    if (_disposed) return;
    final said = _stopped || waitingOn != null;
    _reset();
    _loading = false;
    if (said) notifyListeners();
  }

  /// The read failed with [error]; it is tried again where that can help, unless [automatic] says otherwise.
  void failed(Object error, {bool? automatic}) {
    if (_disposed) return;
    final failure = _failure = loadFailureOf(error);
    _loading = false;
    _timer?.cancel();
    if (!(automatic ?? failure.passes)) {
      _stopped = true;
      _listen(false);
      notifyListeners();
      return;
    }
    final now = clock();
    if (_failures == 0) _since = now;
    _failures++;
    _last = now;
    _woken = false;
    _stopped = false;
    _listen(true);
    _schedule();
    notifyListeners();
  }

  void _reset() {
    _timer?.cancel();
    _listen(false);
    _failure = null;
    _stopped = false;
    _woken = false;
    _failures = 0;
  }

  bool get _late => clock().difference(_since!) >= limit;

  void _schedule() {
    final pause = _failures == 0 || _failures > pauses.length ? null : pauses[_failures - 1];
    if (!_woken && (pause == null || _late)) {
      _stopped = true;
      return;
    }
    // In the background nothing is asked; coming back wakes the read.
    if (!_visible) return;
    var wait = _woken ? _last!.add(_wakeGap).difference(clock()) : pause! * spread();
    if (wait < _wake) wait = _wake;
    _timer = Timer(wait, () {
      if (!_visible) return;
      if (!_woken && _late) {
        _stopped = true;
        notifyListeners();
        return;
      }
      _loading = true;
      _load();
    });
  }

  void _wakeUp() {
    if (_disposed || !_visible || _network == null) return;
    _failures = 0;
    _stopped = false;
    if (_loading) return;
    _woken = true;
    _timer?.cancel();
    _schedule();
    notifyListeners();
  }

  void _listen(bool on) {
    if (on) {
      _network ??= networkReturns().listen((_) => _wakeUp());
    } else {
      _network?.cancel();
      _network = null;
    }
  }

  static bool _shows(AppLifecycleState? s) =>
      s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final was = _visible;
    _visible = _shows(state);
    if (_visible && !was) _wakeUp();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _listen(false);
    super.dispose();
  }

  /// Fires when the device gets a network, or another one.
  static Stream<void> Function() networkReturns = _networkReturns;

  static Stream<void> _networkReturns() async* {
    try {
      final connectivity = Connectivity();
      // The first event may only repeat the state now, which is no return.
      var known = (await connectivity.checkConnectivity()).toSet();
      await for (final now in connectivity.onConnectivityChanged) {
        final next = now.toSet();
        final changed = !setEquals(known, next);
        known = next;
        if (changed && !next.contains(ConnectivityResult.none)) yield null;
      }
    } catch (_) {
      // Without the plugin the pauses still run.
    }
  }

  static DateTime Function() clock = DateTime.now;

  /// ±20%, so apps that failed together do not return together.
  static double Function() spread = _spread;
  static double _spread() => 0.8 + math.Random().nextDouble() * 0.4;

  @visibleForTesting
  static void debugReset() {
    networkReturns = _networkReturns;
    clock = DateTime.now;
    spread = _spread;
  }
}
