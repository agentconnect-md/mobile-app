import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../api/api_client.dart';
import '../push/push.dart' show newInstallationId;
import 'account.dart';
import 'oauth_session.dart';
import 'token_store.dart';

/// This install as a device of each server it signs in to (agentconnect design
/// `docs/designs/mobile-devices-qr-login.md` §5): a per-server installation id
/// sent with the browser sign-in, a check-in at start, and the device's own
/// sign-out when the last organization on a server signs out.

/// [s] trimmed and cut to [max] UTF-16 units (the server counts them so),
/// never through a surrogate pair. Null when empty.
String? capField(String? s, int max) {
  final t = s?.trim() ?? '';
  if (t.isEmpty) return null;
  if (t.length <= max) return t;
  var end = max;
  final unit = t.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return t.substring(0, end).trimRight();
}

/// What the app tells a server about the phone (or Mac) it runs on. Read
/// once per launch; holds nothing secret.
@immutable
class DeviceInfo {
  DeviceInfo({
    required String name,
    required this.platform,
    String? model,
    String? osVersion,
    String? appId,
    String? appVersion,
  }) : name = capField(name, 64) ?? platform,
       model = capField(model, 64),
       osVersion = capField(osVersion, 32),
       appId = capField(appId, 255),
       appVersion = capField(appVersion, 32);

  /// The default device name on the console ("Pixel 8"); renameable there.
  final String name;

  /// `ios`, `android` or `macos`.
  final String platform;
  final String? model;
  final String? osVersion;

  /// Bundle id / package name.
  final String? appId;
  final String? appVersion;

  /// The device fields of an `authorization_code` token request (§5.3). A
  /// server that predates them ignores them.
  Map<String, String> tokenParams(String installationId) => {
    'installation_id': installationId,
    'device_name': name,
    'device_platform': platform,
    'device_model': ?model,
    'os_version': ?osVersion,
    'app_id': ?appId,
    'app_version': ?appVersion,
  };

  /// The body of `PUT /me/devices/current` at start (§5.4).
  Map<String, Object?> checkInBody() => {
    'appVersion': ?appVersion,
    'osVersion': ?osVersion,
  };
}

/// Hardware the plugin's model table (device_info_plus 12.4) does not know
/// yet; newer releases of the plugin need majors of our other plugins.
const _lateModels = {
  'iPhone19,2': 'iPhone 18 Pro',
  'iPhone19,3': 'iPhone 18 Pro Max',
  'iPhone19,7': 'iPhone 18 Pro Max',
};

/// What the plugin answers for hardware newer than its table.
const _unknownModels = {'unknown device', 'unknown model', 'unknown'};

/// The name of an Apple device for the console: the plugin's [modelName]
/// ("iPhone 17 Pro"), else ours for its [identifier] (`utsname.machine`,
/// "iPhone19,2"; on a simulator the simulated model's), else the [family]
/// with the identifier, "iPhone (iPhone20,1)", so two new phones still read
/// apart instead of both being "Unknown device".
@visibleForTesting
String appleModelName({String? modelName, String? identifier, String? family}) {
  final name = modelName?.trim() ?? '';
  if (name.isNotEmpty && !_unknownModels.contains(name.toLowerCase())) return name;
  final id = identifier?.trim() ?? '';
  final known = _lateModels[id];
  if (known != null) return known;
  final kind = family?.trim() ?? '';
  final base = kind.isEmpty ? 'Apple device' : kind;
  // A family alone ("iPhone") when the identifier says nothing more.
  if (id.isEmpty || id == kind || id == 'arm64' || id == 'x86_64') return base;
  return '$base ($id)';
}

/// Reads [DeviceInfo] from the platform. Null on a platform that is not a
/// device kind of the server (tests, Linux) or when nothing can be read.
Future<DeviceInfo?> readDeviceInfo() async {
  String? appId, appVersion;
  try {
    final p = await PackageInfo.fromPlatform();
    appId = p.packageName;
    appVersion = p.version;
  } catch (_) {}
  final plugin = DeviceInfoPlugin();
  try {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final a = await plugin.androidInfo;
        // The phone's own name (Settings > About), "Galaxy S23" where the model is "SM-S911B".
        return DeviceInfo(
          name: a.name.trim().isNotEmpty ? a.name : a.model,
          platform: 'android',
          model: a.model,
          osVersion: a.version.release,
          appId: appId,
          appVersion: appVersion,
        );
      case TargetPlatform.iOS:
        final i = await plugin.iosInfo;
        // `UIDevice.name` is just "iPhone" since iOS 16; the model name says more.
        final model = appleModelName(modelName: i.modelName, identifier: i.utsname.machine, family: i.model);
        return DeviceInfo(
          name: model,
          platform: 'ios',
          model: model,
          osVersion: i.systemVersion,
          appId: appId,
          appVersion: appVersion,
        );
      case TargetPlatform.macOS:
        final m = await plugin.macOsInfo;
        // The computer name often carries the owner's name; the model does not.
        final model = appleModelName(modelName: m.modelName, identifier: m.model, family: 'Mac');
        return DeviceInfo(
          name: model,
          platform: 'macos',
          model: model,
          osVersion: '${m.majorVersion}.${m.minorVersion}.${m.patchVersion}',
          appId: appId,
          appVersion: appVersion,
        );
      default:
        return null;
    }
  } catch (_) {
    return null;
  }
}

/// The `installationId` of this install on each server (§5.1), in the
/// Keychain / Keystore beside the tokens. A server is an account's API base.
/// Separate from push's per-account installation ids.
class InstallationIds {
  InstallationIds(this._s);
  final SecretStore _s;

  static String _key(String server) =>
      'device.installation.v1.${base64Url.encode(utf8.encode(server))}';

  Future<String?> read(String server) => _s.read(_key(server));

  /// The server's id, made at the first sign-in to it.
  Future<String> ensure(String server) async =>
      await read(server) ?? await renew(server);

  /// A new id: the app registered a new OAuth client, so it is a new device.
  Future<String> renew(String server) async {
    final id = newInstallationId();
    await _s.write(_key(server), id);
    return id;
  }

  /// The last organization on [server] signed out: the next sign-in is a new device.
  Future<void> delete(String server) => _s.delete(_key(server));
}

/// Device check-in and the device's sign-out, one per app.
class Devices {
  Devices({
    required SecretStore secrets,
    Future<DeviceInfo?> Function()? describe,
    DateTime Function()? now,
  }) : ids = InstallationIds(secrets),
       _describe = describe ?? readDeviceInfo,
       _now = now ?? DateTime.now;

  final InstallationIds ids;
  final Future<DeviceInfo?> Function() _describe;
  final DateTime Function() _now;
  Future<DeviceInfo?>? _info;
  DateTime? _checkedIn;

  /// Check-ins on resume are this far apart at least.
  static const checkInEvery = Duration(hours: 4);

  /// Remote calls give up after this; sign-out goes on without them.
  static const remoteTimeout = Duration(seconds: 5);

  /// This device, read once.
  Future<DeviceInfo?> info() => _info ??= _describe().catchError((Object _) => null);

  /// `PUT /me/devices/current {appVersion, osVersion}` for each of [accounts]
  /// with a live session, at most once per [checkInEvery] unless [force]. Any
  /// error (an old server's 404, a grant that is not a device's) is ignored.
  Future<void> checkIn(
    Iterable<Account> accounts,
    OAuthSession? Function(String accountId) sessionOf, {
    bool force = false,
  }) async {
    final now = _now();
    final last = _checkedIn;
    if (!force && last != null && now.difference(last) < checkInEvery) return;
    _checkedIn = now;
    final body = (await info())?.checkInBody() ?? const {};
    if (body.isEmpty) return;
    for (final a in accounts.toList()) {
      final s = sessionOf(a.id);
      if (s == null || s.ended) continue;
      await _quietly(a, s, (c) => c.updateCurrentDevice(body));
    }
  }

  /// The same PUT for one new account (an organization switched into), outside the spacing.
  Future<void> checkInOne(Account a, OAuthSession s) async {
    final body = (await info())?.checkInBody() ?? const {};
    if (body.isNotEmpty) await _quietly(a, s, (c) => c.updateCurrentDevice(body));
  }

  /// The remote half of signing out of [a]. On the [last] organization of
  /// its server: `DELETE /me/devices/current` first, which revokes every
  /// grant of the device; otherwise (or when that fails) the session revokes
  /// its own grant. Then the local tokens go, and on [last] the server's
  /// installation id. Nothing remote can stop the local sign-out.
  Future<void> signOut(Account a, OAuthSession? session, {required bool last}) async {
    var deviceGone = false;
    if (last && session != null && !session.ended) {
      deviceGone = await _quietly(a, session, (c) => c.signOutCurrentDevice());
    }
    if (session != null) {
      await session.signOut(revokeGrant: !deviceGone);
    }
    if (last) await ids.delete(a.apiBase);
  }

  /// Runs [call] with a client of its own: a 401 here does not show "You were
  /// signed out" (a refresh that fails does, through the session). True on 2xx.
  Future<bool> _quietly(Account a, OAuthSession s, Future<void> Function(ApiClient c) call) async {
    final c = ApiClient(a.apiBase, s);
    try {
      await call(c).timeout(remoteTimeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      c.close();
    }
  }
}
