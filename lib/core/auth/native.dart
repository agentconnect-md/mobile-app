import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../push/push.dart' show PushDevice;

/// A server the app signs in to: the package's own (injected by the xcconfig
/// through Info.plist) or one chosen in the developer menu.
class AppEnv {
  const AppEnv({
    required this.name,
    required this.apiBase,
    required this.callbackHost,
    required this.callbackPath,
    required this.urlScheme,
  });
  final String name;

  /// Default API base of this package (ends in `/v1`).
  final String apiBase;
  final String callbackHost;
  final String callbackPath;

  /// Fallback scheme (`agentconnect-test` / `agentconnect`).
  final String urlScheme;

  /// The one redirect URI the app registers (https; custom schemes are not
  /// registerable on the server).
  String get redirectUri => 'https://$callbackHost$callbackPath';

  static const placeholder = AppEnv(
    name: 'Test',
    apiBase: 'https://api.example.test/v1',
    callbackHost: 'console.example.test',
    callbackPath: '/mobile/oauth/callback',
    urlScheme: 'agentconnect-test',
  );

  /// The API host, for showing which server this is.
  String get apiHost => Uri.tryParse(apiBase)?.host ?? apiBase;

  bool sameAs(AppEnv o) =>
      name == o.name &&
      apiBase == o.apiBase &&
      callbackHost == o.callbackHost &&
      callbackPath == o.callbackPath &&
      urlScheme == o.urlScheme;

  Map<String, String> toJson() => {
    'name': name,
    'apiBase': apiBase,
    'callbackHost': callbackHost,
    'callbackPath': callbackPath,
    'urlScheme': urlScheme,
  };

  /// Null unless every field is a non-empty string.
  static AppEnv? fromJson(Object? j) {
    if (j is! Map) return null;
    String? v(String k) {
      final s = j[k];
      return s is String && s.trim().isNotEmpty ? s.trim() : null;
    }

    final name = v('name'), apiBase = v('apiBase'), host = v('callbackHost');
    final path = v('callbackPath'), scheme = v('urlScheme');
    if (name == null || apiBase == null || host == null || path == null || scheme == null) return null;
    return AppEnv(name: name, apiBase: apiBase, callbackHost: host, callbackPath: path, urlScheme: scheme);
  }
}

/// What the package was built with: its own server, a second server it
/// offers at sign-in (when the xcconfig names one), and, in packages for
/// testers (xcconfig `AC_DEBUG_MENU`), the developer menu.
class BuildConfig {
  const BuildConfig({required this.env, this.debugMenu = false, this.alt});
  final AppEnv env;

  /// The package has the developer menu (shake, Settings > Developer). The
  /// server of the next sign-in can be chosen in every package.
  final bool debugMenu;

  /// The second server offered at sign-in, when the package names one.
  final AppEnv? alt;
}

class SignInCancelled implements Exception {}

/// The system sign-in sheet could not be shown or failed.
class SignInSheetFailed implements Exception {}

/// Opens the sign-in sheet; returns the callback URL (https, or the custom-scheme
/// fallback). Throws [SignInCancelled] / [SignInSheetFailed].
typedef Authenticator = Future<String> Function(Uri url, AppEnv env);

/// Something chosen outside the app's screens: a notification (every
/// platform) or a row of the Mac's menu bar item's menu. [kind] is `conversation` (id: a session
/// id), `agent` (id: an agent id), `capabilityRequest` (id: a request id), `agents` or `home`.
class OpenTarget {
  const OpenTarget(this.kind, this.id, {this.orgId});
  final String kind;
  final String id;

  /// The organization it belongs to, when it came from a server push (which
  /// can be about any signed-in account); null for the open organization.
  final String? orgId;

  static OpenTarget? from(Object? j) {
    if (j is! Map) return null;
    final push = j['push'];
    if (push is Map) return fromPush(push);
    final kind = j['kind'], id = j['id'], org = j['orgId'];
    return kind is String && id is String
        ? OpenTarget(kind, id, orgId: org is String && org.isNotEmpty ? org : null)
        : null;
  }

  /// A tapped push: its data fields (all strings on Android). The design's
  /// `ac` object arrives flattened: `orgId`, and `target` as JSON
  /// (`{"kind":"conversation","id":"<sessionId>"}`) or as `targetKind` /
  /// `targetId`; `sessionId` alone is read as a conversation.
  static OpenTarget? fromPush(Map<Object?, Object?> data) {
    String? v(Object? s) => s is String && s.trim().isNotEmpty ? s.trim() : null;
    final orgId = v(data['orgId']);
    String? kind, id;
    var target = data['target'];
    if (target is String && target.trim().startsWith('{')) {
      try {
        target = jsonDecode(target);
      } catch (_) {}
    }
    if (target is Map) {
      kind = v(target['kind']);
      id = v(target['id']);
    }
    kind ??= v(data['targetKind']);
    id ??= v(data['targetId']);
    if (kind == null && id == null) {
      id = v(data['sessionId']);
      if (id != null) kind = 'conversation';
    }
    if (kind == null || id == null) return orgId == null ? null : OpenTarget('home', '', orgId: orgId);
    return OpenTarget(kind, id, orgId: orgId);
  }
}

/// Bridge to `NativeBridge` (ios/Runner/AppDelegate.swift, macos/Runner/NativeBridge.swift).
class Native {
  Native._();
  static const _ch = MethodChannel('agentconnect/native');
  static final _links = StreamController<String>.broadcast();
  static final _shakes = StreamController<void>.broadcast();
  static final _opens = StreamController<OpenTarget>.broadcast();
  static final _pushTokens = StreamController<void>.broadcast();
  static final _pushes = StreamController<void>.broadcast();

  /// macOS: the app's window is the key window (in front, taking input).
  /// Other platforms never change it.
  static final windowFront = ValueNotifier<bool>(true);
  static bool _wired = false;

  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'link' && call.arguments is String) {
        _links.add(call.arguments as String);
      }
      if (call.method == 'shake') _shakes.add(null);
      if (call.method == 'open') {
        final t = OpenTarget.from(call.arguments);
        if (t != null) _opens.add(t);
      }
      if (call.method == 'pushToken') _pushTokens.add(null);
      if (call.method == 'pushReceived') _pushes.add(null);
      if (call.method == 'windowFront' && call.arguments is bool) {
        windowFront.value = call.arguments as bool;
      }
      // Android, in a headless check: the app wants to start; stop soon.
      if (call.method == 'pollStop') backgroundPollStopped = true;
      // Android: a background check is due while the app's engine runs.
      if (call.method == 'backgroundPoll') {
        try {
          await onBackgroundPoll?.call();
        } catch (_) {}
        return true;
      }
      // 'staleCallback': a fallback callback with no sign-in waiting; ignored.
      return null;
    });
  }

  /// Other app links (not sign-in callbacks), for deep links.
  static Stream<String> get links {
    _wire();
    return _links.stream;
  }

  /// The phone was shaken, in a package with the developer menu.
  static Stream<void> get shakes {
    _wire();
    return _shakes.stream;
  }

  static Future<BuildConfig> build() async {
    _wire();
    try {
      return buildConfigFrom(await _ch.invokeMapMethod<String, String>('env'));
    } on MissingPluginException {
      return const BuildConfig(env: AppEnv.placeholder);
    }
  }

  /// Reads the native `env` answer. An unset xcconfig variable arrives empty
  /// or as its own `$(NAME)`.
  static BuildConfig buildConfigFrom(Map<String, String>? m) {
    String v(String k, String d) {
      final s = m?[k]?.trim() ?? '';
      return s.isEmpty || s.contains(r'$(') ? d : s;
    }

    const p = AppEnv.placeholder;
    final env = AppEnv(
      name: v('name', p.name),
      apiBase: v('apiBase', p.apiBase),
      callbackHost: v('callbackHost', p.callbackHost),
      callbackPath: v('callbackPath', p.callbackPath),
      urlScheme: v('urlScheme', p.urlScheme),
    );
    final debugMenu = v('debugMenu', 'NO').toUpperCase() == 'YES';
    AppEnv? alt;
    final altApi = v('altApiHost', ''), altHost = v('altCallbackHost', '');
    // Offered at sign-in in every package (one app serves Test and
    // Production); the developer menu only adds the shake and Settings entry.
    if (altApi.isNotEmpty && altHost.isNotEmpty) {
      alt = AppEnv(
        name: v('altName', altApi),
        apiBase: 'https://$altApi${v('altApiPath', '/v1')}',
        callbackHost: altHost,
        callbackPath: env.callbackPath,
        urlScheme: v('altUrlScheme', env.urlScheme),
      );
    }
    return BuildConfig(env: env, debugMenu: debugMenu, alt: alt);
  }

  static Future<String?>? _initialLink;
  static bool _initialTaken = false;

  /// The link the app was launched with, once, to the first caller whose
  /// [where] accepts it (QR sign-in links and console links have different
  /// listeners); else null.
  static Future<String?> initialLink({bool Function(String link)? where}) async {
    _wire();
    final link = await (_initialLink ??= () async {
      try {
        return await _ch.invokeMethod<String>('initialLink');
      } catch (_) {
        return null;
      }
    }());
    if (link == null || _initialTaken || !(where?.call(link) ?? true)) return null;
    _initialTaken = true;
    return link;
  }

  /// Debug builds: the tab to start on (launch argument), else null.
  static Future<int?> debugTab() async {
    try {
      return int.tryParse(await _ch.invokeMethod<String>('debugTab') ?? '');
    } catch (_) {
      return null;
    }
  }

  /// Debug builds: open the Nth recent conversation on start (launch argument).
  static Future<int?> debugOpen() async {
    try {
      return int.tryParse(await _ch.invokeMethod<String>('debugOpen') ?? '');
    } catch (_) {
      return null;
    }
  }

  /// ASWebAuthenticationSession with `.https(host:path:)`; not ephemeral.
  static Future<String> authenticate(Uri url, AppEnv env) async {
    _wire();
    try {
      final r = await _ch.invokeMethod<String>('authenticate', {
        'url': url.toString(),
        'host': env.callbackHost,
        'path': env.callbackPath,
        'scheme': env.urlScheme,
      });
      if (r == null) throw SignInSheetFailed();
      return r;
    } on PlatformException catch (e) {
      if (e.code == 'CANCELED') throw SignInCancelled();
      throw SignInSheetFailed();
    } on MissingPluginException {
      throw SignInSheetFailed();
    }
  }

  // --- Notifications (every platform) and the macOS desktop: menu bar item,
  // window. Each call is a no-op where the native side doesn't have it.

  /// Rows chosen in the menu bar item's menu and clicked notifications.
  static Stream<OpenTarget> get opens {
    _wire();
    return _opens.stream;
  }

  /// What was chosen before Dart was listening (a notification that launched
  /// the app), once. Also tells the native side to deliver later ones live.
  static Future<OpenTarget?> initialOpen() async {
    _wire();
    try {
      return OpenTarget.from(await _ch.invokeMethod<Object?>('initialOpen'));
    } catch (_) {
      return null;
    }
  }

  static Future<T?> _try<T>(String method, [Object? arguments]) async {
    _wire();
    try {
      return await _ch.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// The device's time zone as an IANA name (`Europe/Berlin`); null where it can't be told.
  static Future<String?> timeZone() => _try<String>('timeZone');

  /// Android: sends a web URL to a browser so the console's App Links cannot recapture it.
  static Future<void> openInBrowser(Uri uri) => _try<void>('openInBrowser', uri.toString());

  /// Draws the menu bar item from [snapshot] (see `menuBarSnapshot`).
  static Future<void> setStatusItem(Map<String, Object?> snapshot) => _try<void>('statusItem', snapshot);

  /// Brings the window forward, reopening it when it was closed.
  static Future<void> showWindow() => _try<void>('showWindow');

  /// The window's title bar (drawn by the system): light or dark, and its color.
  static Future<void> setWindowStyle({required bool dark, required int color}) =>
      _try<void>('windowStyle', {'dark': dark, 'color': color});

  /// Closes the window; the app stays in the menu bar.
  static Future<void> closeWindow() => _try<void>('closeWindow');

  /// `granted`, `denied` or `undetermined` (never asked).
  static Future<String> notificationStatus() async => await _try<String>('notifyStatus') ?? 'denied';

  /// Shows the system's permission prompt if it was never answered; true when allowed.
  static Future<bool> requestNotifications() async => await _try<bool>('notifyRequest') ?? false;

  /// Posts a system notification. One with the same [id] replaces the earlier one.
  static Future<void> notify({
    required String id,
    required String title,
    required String body,
    required OpenTarget target,
    String? group,
    int badge = 0,
  }) =>
      _try<void>('notify', {
        'id': id,
        'title': title,
        'body': body,
        'kind': target.kind,
        'target': target.id,
        // Android: the organization to switch to when it is tapped.
        'org': ?target.orgId,
        'group': group,
        // Android: the count a launcher that shows one puts on the icon.
        'badge': badge,
      });

  // --- Background checks (Android, where server push can't be used; see
  // `lib/core/push/fallback.dart`). Elsewhere these do nothing.

  /// In a headless check: the app asked to start, so the check ends after the
  /// account in hand (its engine is destroyed shortly after anyway).
  static bool backgroundPollStopped = false;

  /// Runs a background check in this isolate: set by the app while it runs.
  static Future<void> Function()? onBackgroundPoll;

  /// Schedules ([on]) or cancels the periodic background check.
  static Future<void> setBackgroundPoll(bool on) => _try<void>('pollSchedule', {'on': on});

  /// Completes once no background check runs beside the app (it may be
  /// refreshing tokens), so the app's own refresh never races it. A running
  /// one is stopped: the native side answers within about 20 s, once its
  /// engine (and every token it held) is gone.
  static Future<void> backgroundPollIdle() => _try<Object?>('pollIdle');

  /// The headless check is over: the native side ends its engine.
  static Future<void> backgroundPollDone() => _try<void>('pollDone');

  /// Removes delivered notifications by id.
  static Future<void> clearNotifications(List<String> ids) => _try<void>('notifyClear', ids);

  /// Removes the delivered server pushes of [orgId]: its sign-in ended
  /// (phones; the Mac gets no server push and does nothing).
  static Future<void> clearOrgNotifications(String orgId) => _try<void>('notifyClearOrg', orgId);

  /// The number on the app icon (0 removes it). iOS and the Mac set it at once;
  /// Android has no such call: the count rides on the next notification.
  static Future<void> setBadge(int count) => _try<void>('notifyBadge', count);

  /// Phones: opens this app's page in the system settings (camera access).
  static Future<void> openAppSettings() => _try<void>('appSettings');

  /// Phones: opens the system's notification settings for this app.
  static Future<void> openNotificationSettings() => _try<void>('notifySettings');

  // --- Server push (Android: Firebase Cloud Messaging; iOS: APNs). The Mac
  // answers nothing and does nothing.

  /// The build can receive server push (Android: Firebase set up from
  /// `google-services.json` and Google Play services present; iOS: always).
  /// Asks for no token.
  static Future<bool> pushSupported() async => await _try<bool>('pushSupported') ?? false;

  /// This install's push token and the app it belongs to; null when the
  /// platform has no push provider set up (the Mac, an Android build without
  /// `google-services.json`) or no token could be had (an iOS build without
  /// the push entitlement). On iOS this registers for remote notifications.
  static Future<PushDevice?> pushDevice() async => PushDevice.from(await _try<Object?>('pushToken'));

  /// The provider issued a new token: register again.
  static Stream<void> get pushTokenChanged {
    _wire();
    return _pushTokens.stream;
  }

  /// A push arrived while the app runs (shown, dropped or a clear).
  static Stream<void> get pushReceived {
    _wire();
    return _pushes.stream;
  }

  /// What the native side needs to judge a push on its own: whether
  /// the system allows notifications and which organizations registered. Kept across
  /// launches there (a push can arrive with no Dart running).
  static Future<void> setPushState({required bool enabled, required Set<String> orgIds}) =>
      _try<void>('pushState', {'enabled': enabled, 'orgs': orgIds.toList()});

  /// Each organization's count as its server gave it (`/me/attention`), so a
  /// background clear can set the badge to the sum (iOS; elsewhere nothing).
  static Future<void> setPushBadges(Map<String, int> byOrg) => _try<void>('pushBadges', byOrg);

  /// The conversation open in front ([tags] of [orgId]); a push about it is
  /// dropped. Empty when nothing is being read.
  static Future<void> setPushReading(String? orgId, Set<String> tags) =>
      _try<void>('pushReading', {'org': orgId, 'tags': tags.toList()});

  /// Debug builds: resizes the window, or opens the menu bar item's menu
  /// for a few seconds, for screenshots.
  static Future<void> debugWindow(double width, double height) =>
      _try<void>('debugWindow', {'width': width, 'height': height});
  static Future<void> debugStatusMenu() => _try<void>('debugStatusMenu');
  static Future<void> debugNotifications() => _try<void>('debugNotifications');
}
