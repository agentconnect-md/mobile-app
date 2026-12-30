import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/artifacts/load_retry.dart';
import 'package:agentconnect/core/artifacts/web_host.dart';
import 'package:agentconnect/core/artifacts/web_host_native.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/artifacts/artifact_web_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'artifact_fakes.dart';
import 'artifact_web_fakes.dart';
import 'artifacts_test.dart' show id;

const _base = 'https://example.test/v1';
const _console = 'https://console.example.test';
const _v1 = ArtifactMobileHost(path: '/artifact-host', version: 1);

void main() {
  late FakeWebViewPlatform platform;
  late FakeHostDriver driver;
  final realDriver = ArtifactHostDriver.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    HostPaths.clear();
    ArtifactsAvailability.debugSet(_base, true, mobileHost: _v1);
    platform = FakeWebViewPlatform();
    WebViewPlatform.instance = platform;
    driver = FakeHostDriver();
    ArtifactHostDriver.instance = driver;
  });

  tearDown(() => ArtifactHostDriver.instance = realDriver);

  FakeArtifactApi api({String entry = 'index.html', String type = 'text/html'}) => FakeArtifactApi()
    ..entry = entry
    ..entryType = type
    ..entryInSummary = true;

  Future<void> viewer(WidgetTester tester, FakeArtifactApi api, {String? console = _console, bool landscape = false}) async {
    // The Mac's narrowest window is 760 pt wide.
    tester.view.physicalSize = defaultTargetPlatform == TargetPlatform.macOS
        ? const Size(1000, 760)
        : landscape
        ? const Size(844, 390)
        : const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        wrapArtifactApp(FakeArtifactApp(api, consoleOrigin: console), const ArtifactViewer(artifactId: id, sessionId: 's-1')));
    await tester.pumpAndSettle();
  }

  Future<Map<String, Object?>?> page(Map<String, Object?> m) async {
    final r = await driver.handler!.message(jsonEncode(m));
    return r == null ? null : jsonDecode(r) as Map<String, Object?>;
  }

  testWidgets('a page opens in the host page on the console, with the bridge set up before it loads', (tester) async {
    await viewer(tester, api());
    expect(find.byType(ArtifactWebHost), findsOneWidget);
    expect(find.text('Opens in the browser for now'), findsNothing);
    expect(driver.attached.single, (origin: _console, hostPath: '/artifact-host'));
    final c = platform.controllers.single;
    expect(c.loaded.single.toString(), '$_console/artifact-host');
    expect(c.mode, JavaScriptMode.unrestricted);

    final open = await page({'v': 1, 'id': 'h1', 't': 'hello'});
    expect(open!['t'], 'open');
    expect(open['artifactId'], id);
    expect(open['formFactor'], 'phone');
    expect(open['theme'], 'light');
    expect(open['lang'], 'en');
    expect((open['revision'] as Map)['number'], 3);
    expect(await page({'v': 1, 'id': 's1', 't': 'sign', 'path': 'elsewhere.html'}),
        {'v': 1, 'id': 's1', 't': 'error', 'code': 'not-in-revision'});
  });

  testWidgets('the top level stays on the host page; frames inside it navigate', (tester) async {
    await viewer(tester, api());
    final nav = platform.delegates.single.onNavigationRequest!;
    Future<NavigationDecision> go(String url, {bool main = true}) async =>
        await nav(NavigationRequest(url: url, isMainFrame: main));
    expect(await go('$_console/artifact-host'), NavigationDecision.navigate);
    expect(await go('$_console/org/sessions/1'), NavigationDecision.prevent);
    expect(await go('https://evil.example.test/'), NavigationDecision.prevent);
    // An app-bound content domain never takes the top level.
    expect(await go('https://a1r3.content.example.test/'), NavigationDecision.prevent);
    expect(await go('https://a1r3.content.example.test/__ac/shim', main: false), NavigationDecision.navigate);
  });

  testWidgets('permission requests are denied', (tester) async {
    await viewer(tester, api());
    final request = _Permission();
    platform.controllers.single.onPermission!(request);
    expect(request.denied, isTrue);
  });

  testWidgets('a fallback the page reports is explained with Open in browser and Download', (tester) async {
    await viewer(tester, api()..extraFiles = const ['about.html', 'logo.png']);
    await page({'v': 1, 't': 'fallback', 'reason': 'no-service-worker'});
    await tester.pump();
    expect(find.textContaining('Only the first page of this site shows here'), findsOneWidget);
    expect(find.descendant(of: find.byType(HostNoticeBar), matching: find.text('Open in browser')), findsOneWidget);
    expect(find.descendant(of: find.byType(HostNoticeBar), matching: find.text('Download')), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.byType(HostNoticeBar), findsNothing);
  });

  testWidgets('a single-file page shows no "first page only" notice: nothing else could fail to load',
      (tester) async {
    await viewer(tester, api()..extraFiles = const []);
    for (final reason in ['no-service-worker', 'registration-failed', 'timeout', 'no-content-domain']) {
      await page({'v': 1, 't': 'fallback', 'reason': reason});
      await tester.pump();
      expect(find.byType(HostNoticeBar), findsNothing, reason: reason);
    }
    // A page that cannot be shown at all still says so.
    await page({'v': 1, 't': 'fallback', 'reason': 'too-large'});
    await tester.pump();
    expect(find.byType(HostNoticeBar), findsOneWidget);
  });

  testWidgets('a site page the page reports is passed back when the revision opens again', (tester) async {
    await viewer(tester, api());
    await page({'v': 1, 't': 'path', 'path': '/pricing.html'});
    expect(HostPaths.of(id, 3), '/pricing.html');
    expect((await page({'v': 1, 'id': 'h2', 't': 'hello'}))!['path'], '/pricing.html');
  });

  testWidgets('a renderer that dies shows a reload, which starts a new web view', (tester) async {
    await viewer(tester, api());
    driver.handler!.gone();
    await tester.pump();
    expect(find.text('This page stopped working'), findsOneWidget);
    expect(find.byType(WebViewWidget), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(driver.detached, 1);
    expect(platform.controllers, hasLength(2));
    expect(find.byType(WebViewWidget), findsOneWidget);
  });

  testWidgets('a page that never asks for its revision times out', (tester) async {
    await viewer(tester, api());
    await tester.pump(hostHelloTimeout + const Duration(seconds: 1));
    expect(find.text('This artifact couldn\'t be loaded. Try again later.'), findsOneWidget);
  });

  WebResourceError lost() => const _Lost();

  testWidgets('a page the connection lost loads again by itself, then names the connection', (tester) async {
    LoadRetry.networkReturns = () => const Stream.empty();
    LoadRetry.spread = () => 1;
    addTearDown(LoadRetry.debugReset);
    await viewer(tester, api());
    platform.delegates.last.onWebResourceError!(lost());
    await tester.pump();
    expect(find.text('Try again'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(platform.controllers, hasLength(2));
    for (final s in [2, 4, 8, 15, 30, 30]) {
      platform.delegates.last.onWebResourceError!(lost());
      await tester.pump();
      await tester.pump(Duration(seconds: s));
      await tester.pump();
    }
    expect(platform.controllers, hasLength(8));
    platform.delegates.last.onWebResourceError!(lost());
    await tester.pump();
    expect(find.text('The connection failed'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(platform.controllers, hasLength(9));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a page whose files the server would not sign loads again by itself', (tester) async {
    LoadRetry.networkReturns = () => const Stream.empty();
    LoadRetry.spread = () => 1;
    addTearDown(LoadRetry.debugReset);
    RevisionSigner.debugReset();
    final a = _SignFails()
      ..entry = 'index.html'
      ..entryType = 'text/html'
      ..entryInSummary = true;
    await viewer(tester, a);
    await page({'v': 1, 'id': 'h1', 't': 'hello'});
    expect((await page({'v': 1, 'id': 's1', 't': 'sign', 'path': 'index.html'}))!['t'], 'error');
    await page({'v': 1, 't': 'failed', 'message': 'the entry could not be loaded'});
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(platform.controllers, hasLength(2));
    await page({'v': 1, 'id': 'h1', 't': 'hello'});
    await page({'v': 1, 't': 'rendered'});
    await tester.pump(const Duration(minutes: 3));
    expect(platform.controllers, hasLength(2));
  });

  testWidgets('an outdated system web view falls back to the browser', (tester) async {
    driver.failure = HostAttachFailure.outdatedWebView;
    await viewer(tester, api());
    expect(find.text('Update Android System WebView'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);
    expect(platform.controllers.single.loaded, isEmpty);
  });

  testWidgets('a console without a host page this app speaks loads nothing', (tester) async {
    for (final host in [null, const ArtifactMobileHost(path: '/artifact-host', version: 2)]) {
      ArtifactCache.debugReset();
      ArtifactsAvailability.debugSet(_base, true, mobileHost: host);
      await viewer(tester, api());
      expect(find.text('Opens in the browser'), findsOneWidget);
      expect(find.textContaining("console can't show pages"), findsOneWidget);
      expect(platform.controllers, isEmpty);
      expect(driver.attached, isEmpty);
    }
  });

  testWidgets('a build without the web view opens pages in the browser', (tester) async {
    driver.isSupported = false;
    await viewer(tester, api());
    expect(find.text('Opens outside the app'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);
    expect(find.text('Open in system preview'), findsNothing);
    expect(platform.controllers, isEmpty);
  });

  testWidgets('an iOS build without the web view shows Office files in the system preview first', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    driver.isSupported = false;
    await viewer(tester, api(entry: 'deck.pptx', type: 'application/vnd.openxmlformats-officedocument.presentationml.presentation'));
    final preview = find.widgetWithText(FilledButton, 'Open in system preview');
    expect(preview, findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Open in browser'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on iOS a server among the App-Bound Domains uses the host page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    ArtifactsAvailability.debugSet(_base, true, mobileHost: _v1, contentDomain: 'content.example.test');
    driver.appBound = ['console.example.test', 'content.example.test'];
    await viewer(tester, api());
    expect(find.byType(ArtifactWebHost), findsOneWidget);
    expect(platform.controllers.single.loaded.single.toString(), '$_console/artifact-host');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets("on iOS the bridge takes the open account's console origin, not every app-bound console", (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    ArtifactsAvailability.debugSet(_base, true, mobileHost: _v1, contentDomain: 'content.example.test');
    driver.appBound = ['other-console.example.test', 'console.example.test', 'content.example.test'];
    await viewer(tester, api());
    expect(driver.attached.single.origin, _console);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on iOS another server opens pages in the browser', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    ArtifactsAvailability.debugSet(_base, true, mobileHost: _v1, contentDomain: 'content.self-hosted.example.org');
    driver.appBound = ['console.example.test', 'content.example.test'];
    await viewer(tester, api());
    expect(find.text('Opens outside the app'), findsOneWidget);
    expect(find.textContaining('only from the servers it was built for'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Open in browser'), findsOneWidget);
    expect(platform.controllers, isEmpty);
    expect(driver.attached, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on iOS another server shows Office files in the system preview first', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    ArtifactsAvailability.debugSet(_base, true, mobileHost: _v1, contentDomain: 'content.example.test');
    driver.appBound = ['app.example.test', 'content.example.test'];
    await viewer(tester, api(entry: 'deck.pptx', type: 'application/vnd.openxmlformats-officedocument.presentationml.presentation'));
    expect(find.widgetWithText(FilledButton, 'Open in system preview'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Open in browser'), findsOneWidget);
    expect(platform.controllers, isEmpty);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final p in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    test('WebKit plays media inline; only iOS limits the web view to the App-Bound Domains (${p.name})', () async {
      // The WebKit configuration is a native object: record the calls made to set it up.
      final calls = <String>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.allMessagesHandler = (channel, handler, message) async {
        calls.add(channel.split('.').last);
        return const StandardMessageCodec().encodeMessage(<Object?>[null]);
      };
      addTearDown(() => messenger.allMessagesHandler = null);
      WebViewPlatform.instance = WebKitWebViewPlatform();
      debugDefaultTargetPlatformOverride = p;
      final params = artifactWebViewParams() as WebKitWebViewControllerCreationParams;
      debugDefaultTargetPlatformOverride = null;
      await Future<void>.delayed(Duration.zero);
      final ios = p == TargetPlatform.iOS;
      expect(params.limitsNavigationsToAppBoundDomains, ios);
      expect(params.allowsInlineMediaPlayback, isTrue);
      expect(calls.contains('setLimitsNavigationsToAppBoundDomains'), ios);
      expect(calls, contains('setAllowsInlineMediaPlayback'));
    });
  }

  test('other platforms get no WebKit settings', () {
    expect(artifactWebViewParams(), isNot(isA<WebKitWebViewControllerCreationParams>()));
  });

  for (final p in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets('the host page gets the form factor of the device (${p.name})', (tester) async {
      debugDefaultTargetPlatformOverride = p;
      await viewer(tester, api());
      expect(find.byType(ArtifactWebHost), findsOneWidget);
      expect((await page({'v': 1, 'id': 'h1', 't': 'hello'}))!['formFactor'], p == TargetPlatform.macOS ? 'desktop' : 'phone');
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('on Apple platforms a fallback for an Office file offers the system preview', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await viewer(tester, api(entry: 'deck.pptx', type: 'application/vnd.openxmlformats-officedocument.presentationml.presentation'));
    await page({'v': 1, 't': 'fallback', 'reason': 'registration-failed'});
    await tester.pump();
    expect(find.descendant(of: find.byType(HostNoticeBar), matching: find.text('Open in system preview')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Mac DOCX still uses the host page; Markdown stays native', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await viewer(tester, api(entry: 'report.docx', type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'));
    expect(find.byType(ArtifactWebHost), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    ArtifactCache.debugReset();
    await viewer(tester, api(entry: 'notes.md', type: 'text/markdown'));
    expect(find.byType(ArtifactWebHost), findsNothing);
    expect(platform.controllers, hasLength(1));
    debugDefaultTargetPlatformOverride = null;
  });

  for (final p in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('${p.name} DOCX never offers another preview, even when too large', (tester) async {
      debugDefaultTargetPlatformOverride = p;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await viewer(tester, api(entry: 'report.DOCX', type: 'application/octet-stream')..bytes = 24 * 1024 * 1024);
      expect(find.text('This file is too large to preview here.'), findsOneWidget);
      expect(platform.controllers, isEmpty);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Open in browser'), findsNothing);
      expect(find.text('Open in system preview'), findsNothing);
      expect(find.text('Open with another app'), findsNothing);
      expect(find.text('Copy link'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  // The Mac shares the Apple branch; its menu's labels overflow only in the test font.
  for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('More offers another app on Android and the system preview on Apple, for Office files (${p.name})',
        (tester) async {
      debugDefaultTargetPlatformOverride = p;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      driver.isSupported = false;
      await viewer(tester, api(entry: 'sheet.xlsx', type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'));
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      final android = p == TargetPlatform.android;
      expect(find.text('Open with another app'), android ? findsOneWidget : findsNothing);
      // On Apple platforms the body offers it too, where this build has no web view.
      expect(find.text('Open in system preview'), android ? findsNothing : findsNWidgets(2));
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('More has no Open with another app for a page', (tester) async {
    await viewer(tester, api());
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Open with another app'), findsNothing);
    expect(find.text('Open in system preview'), findsNothing);
  });

  testWidgets('a page in landscape gets the screen, with Close and More beside it', (tester) async {
    await viewer(tester, api(), landscape: true);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);
    expect(find.byType(ArtifactWebHost), findsOneWidget);
  });

  testWidgets('Markdown in landscape keeps its bar', (tester) async {
    await viewer(tester, api(entry: 'notes.md', type: 'text/markdown'), landscape: true);
    expect(find.byType(AppBar), findsOneWidget);
  });
}

class _Permission extends PlatformWebViewPermissionRequest {
  _Permission() : super(types: const {WebViewPermissionResourceType.camera});
  final _answers = <bool>[];
  bool get denied => _answers.lastOrNull == false;
  @override
  Future<void> grant() async => _answers.add(true);
  @override
  Future<void> deny() async => _answers.add(false);
}

class _Lost extends WebResourceError {
  const _Lost() : super(errorCode: -1005, description: 'lost', isForMainFrame: true);
}

class _SignFails extends FakeArtifactApi {
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path.contains('/files')) throw ApiException(503);
    return super.request(method, path, query: query, body: body);
  }
}
