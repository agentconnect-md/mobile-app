import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An entry file this large asks before it loads on a cellular network (mobile-artifacts.md Q9).
const largeArtifactBytes = 20 * 1024 * 1024;

/// Whether to ask before loading large artifact files on cellular, a Settings switch (on by default).
class CellularAsk {
  CellularAsk._();
  static const _key = 'artifacts.askOnCellular';

  /// The setting, for the Settings switch; read on first use.
  static final ValueNotifier<bool> enabled = ValueNotifier(true);
  static bool _read = false;

  static Future<bool> load() async {
    if (_read) return enabled.value;
    try {
      enabled.value = (await SharedPreferences.getInstance()).getBool(_key) ?? true;
      _read = true;
    } catch (_) {}
    return enabled.value;
  }

  static Future<void> set(bool on) async {
    enabled.value = on;
    _read = true;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, on);
    } catch (_) {}
  }

  /// Whether the device's traffic goes over a cellular network now (and not Wi-Fi or Ethernet).
  static Future<bool> Function() onCellular = _onCellular;

  static Future<bool> _onCellular() async {
    try {
      final r = await Connectivity().checkConnectivity();
      return r.contains(ConnectivityResult.mobile) &&
          !r.contains(ConnectivityResult.wifi) &&
          !r.contains(ConnectivityResult.ethernet);
    } catch (_) {
      return false;
    }
  }

  /// A file of [bytes] should ask first: large, the setting on, and on cellular.
  static Future<bool> shouldAsk(int bytes) async =>
      bytes >= largeArtifactBytes && await load() && await onCellular();

  @visibleForTesting
  static void debugReset() {
    _read = false;
    enabled.value = true;
    onCellular = _onCellular;
  }
}
