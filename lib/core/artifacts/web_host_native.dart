import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../ui/platform.dart';

// The native half of the artifact web view (agentconnect `mobile-artifacts.md` §4.3), channel
// `agentconnect/artifact-host`: Android `ArtifactHost.kt`, iOS and macOS `ArtifactHost.swift`. Native injects the
// bridge (never `addJavascriptInterface` or webview_flutter's JavaScript channels, which reach every frame), checks
// each message's frame and origin, and hands it to Dart; Dart's answer goes back as the reply.

/// How one attached web view's messages reach Dart.
abstract class ArtifactHostHandler {
  /// A page message (a JSON string); the result is the reply, or null for none.
  Future<String?> message(String data);

  /// The web view's renderer died; the view is unusable from here on.
  void gone();
}

/// Why the bridge could not be set up, which the viewer turns into a fallback.
enum HostAttachFailure {
  /// This platform (or this build) has no artifact web view.
  unsupported,

  /// The system WebView is too old for a main-frame-only bridge (Android `WEB_MESSAGE_LISTENER`).
  outdatedWebView,

  /// The web view or the native side went away.
  failed,
}

/// The native side of the artifact web view; replaced in tests.
abstract class ArtifactHostDriver {
  static ArtifactHostDriver instance = MethodChannelArtifactHost();

  /// Whether this platform (and, on iOS, this build: `AC_ARTIFACT_WEB_HOST`) shows artifacts in the web view.
  Future<bool> supported();

  /// iOS: the domains the web view is limited to (Info.plist `WKAppBoundDomains`); null where there is no such
  /// limit (Android, the Mac).
  Future<List<String>?> appBoundDomains();

  /// Injects the bridge for [origin] into [controller]'s web view and applies the §4.3 settings natively; null on
  /// success. Must run before the host page loads.
  Future<HostAttachFailure?> attach(
    WebViewController controller, {
    required String origin,
    required String hostPath,
    required ArtifactHostHandler handler,
  });

  /// Removes the bridge; a web view whose renderer died is destroyed.
  Future<void> detach(WebViewController controller);

  /// Deletes everything artifact pages stored (storage, service workers, cookies, cache): the last account signed out.
  Future<void> clearData();

  /// The folder files handed to another app are written to; null where there is none.
  Future<Directory?> handOffDir();

  /// Android: opens [file] (inside [handOffDir]) with an app the person picks; false when it could not.
  Future<bool> openWith(File file, String mediaType);

  /// iOS and the Mac: shows [file] in QuickLook, completing when the preview closes; false when it could not.
  Future<bool> quickLook(File file, {String? title});
}

class MethodChannelArtifactHost extends ArtifactHostDriver {
  static const _ch = MethodChannel('agentconnect/artifact-host');
  final Map<int, ArtifactHostHandler> _handlers = {};
  bool _wired = false;

  bool? _supported;

  @override
  Future<bool> supported() async {
    final known = _supported;
    if (known != null) return known;
    if (isAndroid || isMacOS) return true;
    if (!isIOS) return false;
    // The iOS path is one build decision (Info.plist `ACArtifactWebHost`).
    try {
      return _supported = await _ch.invokeMethod<String>('mode') != 'browser';
    } catch (_) {
      return false;
    }
  }

  List<String>? _appBound;

  @override
  Future<List<String>?> appBoundDomains() async {
    if (!isIOS) return null;
    final known = _appBound;
    if (known != null) return known;
    // A build that can't say lists nothing: its artifacts open in the browser.
    try {
      final r = await _ch.invokeMethod<List<Object?>>('appBoundDomains');
      return _appBound = [...?r?.whereType<String>()];
    } catch (_) {
      return const [];
    }
  }

  static int? _id(WebViewController c) {
    final p = c.platform;
    if (p is AndroidWebViewController) return p.webViewIdentifier;
    if (p is WebKitWebViewController) return p.webViewIdentifier;
    return null;
  }

  Future<Object?> _call(MethodCall call) async {
    final args = call.arguments;
    if (args is! Map) return null;
    final id = args['id'];
    final h = id is int ? _handlers[id] : null;
    if (h == null) return null;
    switch (call.method) {
      case 'message':
        final data = args['data'];
        return data is String ? h.message(data) : null;
      case 'gone':
        h.gone();
    }
    return null;
  }

  @override
  Future<HostAttachFailure?> attach(
    WebViewController controller, {
    required String origin,
    required String hostPath,
    required ArtifactHostHandler handler,
  }) async {
    if (!await supported()) return HostAttachFailure.unsupported;
    final id = _id(controller);
    if (id == null) return HostAttachFailure.unsupported;
    if (!_wired) {
      _wired = true;
      _ch.setMethodCallHandler(_call);
    }
    _handlers[id] = handler;
    try {
      final r = await _ch.invokeMethod<String>('attach', {
        'id': id,
        'origin': origin,
        'path': hostPath,
        'debug': kDebugMode,
      });
      if (r == 'ok') return null;
      _handlers.remove(id);
      return r == 'outdated' ? HostAttachFailure.outdatedWebView : HostAttachFailure.failed;
    } on MissingPluginException {
      _handlers.remove(id);
      return HostAttachFailure.unsupported;
    } on PlatformException {
      _handlers.remove(id);
      return HostAttachFailure.failed;
    }
  }

  @override
  Future<void> detach(WebViewController controller) async {
    final id = _id(controller);
    if (id == null) return;
    _handlers.remove(id);
    try {
      await _ch.invokeMethod<void>('detach', {'id': id});
    } catch (_) {}
  }

  @override
  Future<void> clearData() async {
    if (!isAndroid && !isApple) return;
    try {
      await _ch.invokeMethod<void>('clearData');
    } catch (_) {}
  }

  @override
  Future<Directory?> handOffDir() async {
    if (!isAndroid) return null;
    try {
      final p = await _ch.invokeMethod<String>('handOffDir');
      return p == null ? null : Directory(p);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> openWith(File file, String mediaType) async {
    if (!isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('openWith', {'path': file.path, 'mediaType': mediaType}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> quickLook(File file, {String? title}) async {
    if (!isApple) return false;
    try {
      return await _ch.invokeMethod<bool>('quickLook', {'path': file.path, 'title': ?title}) ?? false;
    } catch (_) {
      return false;
    }
  }
}
