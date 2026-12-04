import 'dart:io';

import 'package:agentconnect/core/artifacts/web_host_native.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

// A web view platform and artifact host driver in memory: what the artifact web view loads and asks natively, and
// a way to speak as the host page.

class FakeWebViewPlatform extends WebViewPlatform {
  final controllers = <FakeWebViewController>[];
  final delegates = <FakeNavigationDelegate>[];

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) {
    final c = FakeWebViewController(params);
    controllers.add(c);
    return c;
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) {
    final d = FakeNavigationDelegate(params);
    delegates.add(d);
    return d;
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) =>
      FakeWebViewWidget(params);
}

class FakeWebViewController extends PlatformWebViewController {
  FakeWebViewController(super.params) : super.implementation();
  final loaded = <Uri>[];
  JavaScriptMode? mode;
  void Function(PlatformWebViewPermissionRequest)? onPermission;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async => mode = javaScriptMode;
  @override
  Future<void> setBackgroundColor(Color color) async {}
  FakeNavigationDelegate? delegate;
  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) async =>
      delegate = handler as FakeNavigationDelegate;
  @override
  Future<void> setOnPlatformPermissionRequest(void Function(PlatformWebViewPermissionRequest) onPermissionRequest) async =>
      onPermission = onPermissionRequest;
  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loaded.add(params.uri);
    delegate?.onPageFinished?.call(params.uri.toString());
  }
}

class FakeNavigationDelegate extends PlatformNavigationDelegate {
  FakeNavigationDelegate(super.params) : super.implementation();
  NavigationRequestCallback? onNavigationRequest;
  PageEventCallback? onPageFinished;
  WebResourceErrorCallback? onWebResourceError;

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async =>
      this.onNavigationRequest = onNavigationRequest;
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async => this.onPageFinished = onPageFinished;
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async =>
      this.onWebResourceError = onWebResourceError;
  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}
  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {}
}

class FakeWebViewWidget extends PlatformWebViewWidget {
  FakeWebViewWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox.expand(key: ValueKey('fake-web-view'));
}

class FakeHostDriver extends ArtifactHostDriver {
  bool isSupported = true;
  final previewed = <String>[];
  HostAttachFailure? failure;
  final attached = <({String origin, String hostPath})>[];
  int detached = 0;
  int cleared = 0;
  ArtifactHostHandler? handler;

  /// iOS's App-Bound Domains; null: no limit.
  List<String>? appBound;

  @override
  Future<bool> supported() async => isSupported;

  @override
  Future<List<String>?> appBoundDomains() async => appBound;

  @override
  Future<HostAttachFailure?> attach(
    WebViewController controller, {
    required String origin,
    required String hostPath,
    required ArtifactHostHandler handler,
  }) async {
    attached.add((origin: origin, hostPath: hostPath));
    if (failure != null) return failure;
    this.handler = handler;
    return null;
  }

  @override
  Future<void> detach(WebViewController controller) async => detached++;
  @override
  Future<void> clearData() async => cleared++;
  @override
  Future<Directory?> handOffDir() async => null;
  @override
  Future<bool> openWith(File file, String mediaType) async => false;
  @override
  Future<bool> quickLook(File file, {String? title}) async {
    previewed.add(file.path);
    return true;
  }
}
