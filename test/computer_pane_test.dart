import 'dart:convert';
import 'dart:typed_data';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cellular.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/computer/viewer_session.dart';
import 'package:agentconnect/features/computer/computer_pane.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/files/workspace_files.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'computer_fakes.dart';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => false;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// The Computer routes from memory.
class _Api extends ApiClient {
  _Api() : super('https://example.test/v1', _Tokens());
  Map<String, dynamic> row = {
    'id': 'c1',
    'name': 'ubuntu-desk',
    'status': 'busy',
    'kind': 'self_hosted',
    'lease': {'sessionId': 's1', 'agentId': 'a1', 'agentName': 'Builder', 'acquiredAt': '2026-12-07T00:00:00Z'},
    'desktops': null,
    'stoppedAt': null,
  };
  int viewerStatus = 200;

  /// What `GET /runtime-config` says about video.
  bool appVideo = false;
  final viewerQueries = <Map<String, String?>?>[];

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    if (path == '/orgs/org/computers/c1' && method == 'GET') return row;
    if (path == '/runtime-config') {
      return {
        'computerViewer': {'appVideo': appVideo}
      };
    }
    if (path == '/orgs/org/members') {
      return [
        {'userId': 'u2', 'name': 'Dana', 'email': null}
      ];
    }
    if (path == '/orgs/org/computers/c1/viewer' && method == 'POST') {
      viewerQueries.add(query);
      if (viewerStatus != 200) throw ApiException(viewerStatus);
      return {
        'token': 'view-token',
        'expiresAt': '2026-12-07T00:02:00Z',
        'expiresInMs': 120000,
        'mode': 'view',
        'relays': ['https://relay.example.test'],
        'iceServers': [],
        'stunUrls': [],
        'directMedia': true
      };
    }
    return null;
  }
}

class _App extends AppState {
  _App(this.client) {
    current = Account(
      id: 'account',
      apiBase: 'https://example.test/v1',
      orgId: 'org',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: const AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
  }
  @override
  final _Api client;
}

ViewerResponse _json(Object body, [int status = 200]) =>
    ViewerResponse(status, Uint8List.fromList(utf8.encode(jsonEncode(body))));

/// A desktop's viewer API: an agent holds the lease until [paused] says a member took over.
class _Desktop {
  final urls = <Uri>[];
  Map<String, dynamic>? paused;

  /// The desktop offers WebRTC (direct only) in its status.
  bool webrtc = false;

  /// The desktop's screenshot; bytes that never decode unless a test sets a real PNG.
  Uint8List frame = Uint8List.fromList(List.filled(2048, 1));

  /// The desktop's Chrome; null for a desktop that predates the Browser view.
  Map<String, dynamic>? browser;
  Future<ViewerResponse> call(Uri url, String token) async {
    urls.add(url);
    if (url.path.endsWith('/status')) {
      return _json({
        'mode': 'view',
        'inControl': false,
        'status': 'busy',
        'paused': paused,
        'lease': paused == null ? {'holder': 'a1/s1'} : null,
        if (webrtc) 'webrtc': {'unavailable': null, 'stun': false, 'turn': false},
      });
    }
    if (url.path.endsWith('/browser/frame')) return ViewerResponse(200, Uint8List.fromList(List.filled(1024, 2)));
    if (url.path.endsWith('/browser')) return browser == null ? _json({'error': 'not found'}, 404) : _json(browser!);
    if (url.path.endsWith('/frame')) return ViewerResponse(200, frame);
    return _json({'error': 'not found'}, 404);
  }
}

const _agent = Agent(id: 'a1', name: 'builder', displayName: 'Builder');

WorkspaceRef _ws() => WorkspaceRef(
      agentId: 'a1',
      agentName: 'Builder',
      sessionId: 's1',
      agent: Agent.fromJson({
        'id': 'a1',
        'name': 'builder',
        'displayName': 'Builder',
        'computerUse': {
          'enabled': true,
          'computers': ['c1']
        }
      }),
    );

Future<void> _pump(WidgetTester tester, _App app, _Desktop desk) async {
  // A phone-sized window, so the controls under the picture are on screen.
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    state: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: ComputerPane(ws: _ws(), transport: desk.call, openFullScreen: (_, _, _, _) {})),
    ),
  ));
  await tester.pump();
  await tester.pump();
}

/// Lets the grant, the first status and the first frame land.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

/// Removes the pane, which stops its timers.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  tearDown(() {
    CellularAsk.debugReset();
    debugResetComputerVideoConsent();
  });

  test('the tab is offered only for an agent with Computers', () {
    expect(ComputerPane.offered(_ws()), isTrue);
    expect(ComputerPane.offered(const WorkspaceRef(agentId: 'a1', agentName: 'Builder', agent: _agent)), isFalse);
  });

  test('the Mac panel shows a Computer tab for an agent with Computers', () {
    final panel = SessionPanel();
    panel.publish(PanelWorkspace(ref: _ws(), tasks: const []));
    expect(panel.tabs, contains(PanelTab.computer));
    panel.publish(PanelWorkspace(ref: const WorkspaceRef(agentId: 'a1', agentName: 'Builder', agent: _agent), tasks: const []));
    expect(panel.tabs, isNot(contains(PanelTab.computer)));
    panel.dispose();
  });

  testWidgets('names the computer and who uses it, then watches it as view only on Wi-Fi', (tester) async {
    CellularAsk.onCellular = () async => false;
    final api = _Api();
    final desk = _Desktop();
    await _pump(tester, _App(api), desk);
    expect(find.text('ubuntu-desk'), findsOneWidget);
    expect(find.text('Busy'), findsOneWidget);
    expect(find.text('Builder is using it'), findsOneWidget);
    expect(find.text('You can watch but not take over.'), findsOneWidget);

    await tester.tap(find.text('Watch'));
    await _settle(tester);
    expect(api.viewerQueries.single, {'mode': 'view', 'desktop': null});
    expect(desk.urls.first.toString(), 'https://relay.example.test/cr/computers/c1/view/api/status');
    expect(find.textContaining('Screenshots · every 2 s · 2 KB per frame'), findsOneWidget);
    expect(find.text('Data saver'), findsNothing);

    // A member takes over: the live status names them.
    desk.paused = {'reason': 'remote takeover by console:u2', 'by': 'console:u2'};
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Dana has taken over'), findsOneWidget);

    await tester.tap(find.text('Stop watching'));
    await tester.pump();
    expect(find.text('Watch'), findsOneWidget);
    final n = desk.urls.length;
    await tester.pump(const Duration(seconds: 10));
    expect(desk.urls.length, n);
    await _close(tester);
  });

  testWidgets('on a mobile network it saves data, and asks before going faster', (tester) async {
    CellularAsk.onCellular = () async => true;
    await _pump(tester, _App(_Api()), _Desktop());
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    expect(find.textContaining('every 5 s'), findsOneWidget);
    expect(find.text('Data saver'), findsOneWidget);
    await tester.tap(find.text('Faster'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Use more mobile data?'), findsOneWidget);
    await tester.tap(find.text('Watch faster'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.textContaining('every 1 s'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('says why it cannot watch: offline, or not an allowed member', (tester) async {
    CellularAsk.onCellular = () async => false;
    final api = _Api()..row = {..._Api().row, 'status': 'offline', 'lease': null};
    await _pump(tester, _App(api), _Desktop());
    expect(find.text('There is nothing to watch while it is offline.'), findsOneWidget);
    expect(find.text('Watch'), findsNothing);
    await _close(tester);

    final refused = _Api()..viewerStatus = 403;
    await _pump(tester, _App(refused), _Desktop());
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    expect(find.text('You don’t have permission to watch this computer.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('going to the background stops watching; coming back offers to resume', (tester) async {
    CellularAsk.onCellular = () async => false;
    final desk = _Desktop();
    await _pump(tester, _App(_Api()), desk);
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    final n = desk.urls.length;
    await tester.pump(const Duration(seconds: 10));
    expect(desk.urls.length, n);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Paused · Tap to resume'), findsOneWidget);
    expect(find.text('Watch'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('pauses after ten minutes without a touch', (tester) async {
    CellularAsk.onCellular = () async => false;
    final desk = _Desktop();
    await _pump(tester, _App(_Api()), desk);
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    await tester.pump(watchIdleLimit);
    await tester.pump();
    expect(find.text('Paused · Tap to resume'), findsOneWidget);
    final n = desk.urls.length;
    await tester.pump(const Duration(seconds: 10));
    expect(desk.urls.length, n);
    await _close(tester);
  });

  testWidgets('full screen hides the picture when the app leaves the front, and its touches keep watching going',
      (tester) async {
    CellularAsk.onCellular = () async => false;
    // A real 1×1 PNG, so the full-screen frame decodes.
    final desk = _Desktop()
      ..frame = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    final app = _App(_Api());
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ComputerPane(ws: _ws(), transport: desk.call)),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    await tester.tap(find.text('Full screen'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
    expect(find.byType(ComputerFullScreen), findsOneWidget);
    // The picture gets the whole screen (fitted and centred inside it), not the bar's strip or its own pixel size.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    final image = find.descendant(of: find.byType(ComputerFullScreen), matching: find.byType(RawImage));
    expect(image, findsOneWidget);
    expect(tester.getSize(image), const Size(390, 844));
    expect(tester.getSize(find.byType(InteractiveViewer)), const Size(390, 844));
    expect(find.descendant(of: find.byType(ComputerFullScreen), matching: find.byType(FrameImage)), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.descendant(of: find.byType(ComputerFullScreen), matching: find.byType(FrameImage)), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(find.descendant(of: find.byType(ComputerFullScreen), matching: find.byType(FrameImage)), findsOneWidget);

    // Nine minutes, a touch in full screen, nine more: still watching.
    await tester.pump(const Duration(minutes: 9));
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(minutes: 9));
    expect(find.byType(ComputerFullScreen), findsOneWidget);
    final n = desk.urls.length;
    await tester.pump(const Duration(seconds: 4));
    expect(desk.urls.length, greaterThan(n));
    await _close(tester);
  });

  testWidgets('follows the browser while it runs, read only: tabs, address and a page dialog', (tester) async {
    CellularAsk.onCellular = () async => false;
    final desk = _Desktop()
      ..browser = {
        'available': true,
        'running': true,
        'pages': [
          {'id': 'p1', 'title': 'Pricing', 'url': 'https://shop.example.test/pricing'},
          {'id': 'p2', 'title': 'Mail', 'url': 'https://mail.example.test/'},
        ],
        'frontPageId': 'p1',
        'dialog': {'type': 'confirm', 'message': 'Leave this page?', 'defaultPrompt': ''},
      };
    await _pump(tester, _App(_Api()), desk);
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(find.text('Browser'), findsOneWidget);
    expect(find.text('Pricing'), findsOneWidget);
    expect(find.text('Mail'), findsOneWidget);
    expect(find.text('shop.example.test/pricing'), findsOneWidget);
    expect(find.text('The page opened a dialog: Leave this page?'), findsOneWidget);
    expect(desk.urls.where((u) => u.path.endsWith('/browser/frame')), isNotEmpty);
    expect(find.textContaining('Browser · every 1 s'), findsOneWidget);

    // A tab is a 44 pt target, and can't be switched from here.
    final tab = find.ancestor(of: find.text('Mail'), matching: find.byType(GestureDetector)).first;
    expect(tester.getSize(tab).height, greaterThanOrEqualTo(44));
    await tester.tap(find.text('Mail'));
    await tester.pump();
    expect(find.text('View only: tabs can’t be switched from here.'), findsOneWidget);

    // The member picks the desktop: it stays there.
    await tester.tap(find.text('Desktop'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(find.text('shop.example.test/pricing'), findsNothing);
    expect(find.textContaining('Screenshots · every 2 s'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('a browser that is not running keeps the desktop and says so; no tab shows a note', (tester) async {
    CellularAsk.onCellular = () async => false;
    final desk = _Desktop()
      ..browser = {'available': true, 'running': false, 'pages': [], 'frontPageId': null, 'dialog': null};
    await _pump(tester, _App(_Api()), desk);
    await tester.tap(find.text('Watch'));
    await _settle(tester);
    expect(find.text('The browser is not running.'), findsOneWidget);
    expect(desk.urls.where((u) => u.path.endsWith('/browser/frame')), isEmpty);
    desk.browser = {'available': true, 'running': true, 'pages': [], 'frontPageId': null, 'dialog': null};
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(find.text('No open tabs'), findsOneWidget);
    expect(desk.urls.where((u) => u.path.endsWith('/browser/frame')), isEmpty);
    await _close(tester);
  });

  group('video', () {
    /// A desktop that offers WebRTC and a peer that connects as soon as it is answered.
    Future<(List<FakePeer>, _Desktop)> pumpVideo(WidgetTester tester, {required bool appVideo}) async {
      final api = _Api()..appVideo = appVideo;
      final desk = _Desktop();
      final peers = <FakePeer>[];
      Future<ViewerResponse> post(Uri url, String token, Map<String, dynamic> body) async {
        if (url.path.endsWith('rtc/offer')) return _json({'id': 'rtc-1', 'sdp': 'offer', 'candidates': 0});
        if (url.path.endsWith('rtc/answer')) {
          final peer = peers.last;
          Future<void>.delayed(Duration.zero, () => peer.states.add('connected'));
        }
        return _json({'ok': true});
      }

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(AppScope(
        state: _App(api),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ComputerPane(
              ws: _ws(),
              transport: desk.call,
              post: post,
              peers: (config) async {
                final p = FakePeer(config);
                peers.add(p);
                return p;
              },
              videoView: (_) => const Text('VIDEO'),
              openFullScreen: (_, _, _, _) {},
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
      return (peers, desk);
    }

    testWidgets('on Wi-Fi it plays video when the deployment allows it, and switches back to screenshots', (tester) async {
      CellularAsk.onCellular = () async => false;
      final (peers, desk) = await pumpVideo(tester, appVideo: true);
      desk.webrtc = true;
      await tester.tap(find.text('Watch'));
      await _settle(tester);
      peers.single.videos.add('stream');
      await tester.pump(const Duration(seconds: 1));
      await _settle(tester);
      expect(find.text('VIDEO'), findsOneWidget);
      expect(find.text('Video · Direct · 30 fps · 2.4 Mbps · 45 ms'), findsOneWidget);
      expect(find.text('Faster'), findsNothing);

      await tester.tap(find.text('Screenshots'));
      await _settle(tester);
      expect(peers.single.closed, isTrue);
      expect(find.text('VIDEO'), findsNothing);
      expect(find.textContaining('Screenshots · every 2 s'), findsOneWidget);
      expect(find.text('Video'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('on a mobile network it starts on screenshots and asks once before playing video', (tester) async {
      CellularAsk.onCellular = () async => true;
      final (peers, desk) = await pumpVideo(tester, appVideo: true);
      desk.webrtc = true;
      await tester.tap(find.text('Watch'));
      await _settle(tester);
      expect(peers, isEmpty);
      expect(find.textContaining('every 5 s'), findsOneWidget);

      await tester.tap(find.text('Video'));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(find.text('Play video over mobile data?'), findsOneWidget);
      await tester.tap(find.text('Play video'));
      // The dialog's exit animation.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(peers, hasLength(1));
      expect(find.textContaining('Video · Direct'), findsOneWidget);

      // Remembered for this run of the app: watching again plays video without asking.
      await tester.tap(find.text('Stop watching'));
      await _settle(tester);
      await tester.tap(find.text('Watch'));
      await _settle(tester);
      expect(peers, hasLength(2));
      expect(find.text('Play video over mobile data?'), findsNothing);
      await _close(tester);
    });

    testWidgets('without the deployment’s switch there is no video at all', (tester) async {
      CellularAsk.onCellular = () async => false;
      final (peers, desk) = await pumpVideo(tester, appVideo: false);
      desk.webrtc = true;
      await tester.tap(find.text('Watch'));
      await _settle(tester);
      await tester.pump(const Duration(seconds: 3));
      expect(peers, isEmpty);
      expect(find.text('Video'), findsNothing);
      await _close(tester);
    });
  });
}
