import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/account_store.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/device.dart';
import 'package:agentconnect/core/auth/device_link.dart';
import 'package:agentconnect/core/auth/http_fetch.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/qr_link.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/console_links.dart';
import 'package:agentconnect/features/auth/qr_sign_in.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A 22-character base64url code; fake.
const _code = 'AbCdEfGhIjKlMnOpQrStUv';

String _qr({String host = 'console.example.test', String s = 'api.example.test%2Fv1', String v = '1', String c = _code}) =>
    'https://$host/mobile/link#v=$v&s=$s&c=$c';

final _phone = DeviceInfo(name: 'Pixel 8', platform: 'android', model: 'Pixel 8', osVersion: '15', appVersion: '1.2.3');

/// A Control Plane on loopback with QR sign-in: discovery at the origin, the
/// API under `/v1`. The device-link poll answers from [polls] in order. Tokens are fake.
class _Cp {
  late HttpServer server;
  final seen = <({String path, Map<String, String> form})>[];
  bool qr = true;
  bool revocation = true;

  /// False: no OAuth metadata anywhere, as at an address that isn't AgentConnect.
  bool discovery = true;

  /// The claim's answer: null = 200, else the OAuth error code.
  String? claimError;
  String? claimDescription;
  int claimStatus = 400;
  int? matchNumber;

  /// Clients the server knows; [register] adds to it.
  final clients = <String>{};
  int _seq = 0;
  String? consoleOrigin;
  final polls = <Object>[];
  String? challenge;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    consoleOrigin ??= 'https://console.example.test';
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final form = req.headers.contentType?.subType == 'x-www-form-urlencoded' ? Uri.splitQueryString(text) : <String, String>{};
      seen.add((path: req.uri.path, form: form));
      final res = req.response..headers.contentType = ContentType.json;
      void send(int status, Object body) {
        res.statusCode = status;
        res.write(jsonEncode(body));
      }

      final route = discovery || !req.uri.path.startsWith('/.well-known') ? '${req.method} ${req.uri.path}' : '';
      switch (route) {
        case 'GET /.well-known/oauth-protected-resource':
          send(200, {'resource': origin, 'authorization_servers': [origin]});
        case 'GET /.well-known/oauth-authorization-server':
          send(200, {
            'issuer': origin,
            'authorization_endpoint': '$origin/oauth/authorize',
            'token_endpoint': '$origin/oauth/token',
            'registration_endpoint': '$origin/oauth/register',
            if (revocation) 'revocation_endpoint': '$origin/oauth/revoke',
            if (qr) 'agentconnect_device_link_endpoint': '$origin/oauth/device-link',
            'code_challenge_methods_supported': ['S256'],
          });
        case 'POST /oauth/register':
          final id = 'client-${++_seq}';
          clients.add(id);
          send(201, {'client_id': id});
        case 'POST /oauth/device-link':
          if (!clients.contains(form['client_id'])) {
            send(401, {'error': 'invalid_client'});
          } else if (claimError != null) {
            send(claimStatus, {'error': claimError, 'error_description': ?claimDescription});
          } else {
            challenge = form['code_challenge'];
            send(200, {'interval': 2, 'expires_in': 60, 'console_origin': consoleOrigin, 'match_number': ?matchNumber});
          }
        case 'POST /oauth/token':
          final next = polls.isEmpty ? 'authorization_pending' : polls.removeAt(0);
          if (next is Map) {
            send(200, next);
          } else {
            final (code, description) = next is (String, String) ? next : (next as String, null);
            send(400, {'error': code, 'error_description': ?description});
          }
        case 'POST /oauth/revoke':
          send(200, {});
        case 'GET /v1/me':
          send(200, {'userId': 'u1', 'name': 'Pat Example'});
        default:
          send(404, {'message': 'no'});
      }
      await res.close();
    });
  }

  String get origin => 'http://${server.address.host}:${server.port}';
  String get base => '$origin/v1';

  List<Map<String, String>> to(String path) => [for (final r in seen) if (r.path == path) r.form];

  static Map<String, Object> tokens({String org = 'o1', String name = 'Acme', String scope = 'mcp:read mcp:write'}) => {
        'access_token': 'at-qr',
        'token_type': 'Bearer',
        'expires_in': 3600,
        'refresh_token': 'rt-qr',
        'scope': scope,
        'org_id': org,
        'org_name': name,
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('reading a code', () {
    test('an https code names the server, the code and its console', () {
      final p = parseQrLink(_qr());
      expect(p.problem, isNull);
      expect(p.link!.apiBase, 'https://api.example.test/v1');
      expect(p.link!.code, _code);
      expect(p.link!.consoleOrigin, 'https://console.example.test');
      expect(p.link!.apiHost, 'api.example.test');
      // The console may add a trailing slash; the host's case doesn't matter.
      expect(parseQrLink(_qr(host: 'Console.Example.test')).link!.consoleOrigin, 'https://console.example.test');
      expect(parseQrLink('https://console.example.test/mobile/link/#v=1&s=api.example.test&c=$_code').link!.apiBase,
          'https://api.example.test/v1');
    });

    test('the custom scheme form names no console', () {
      final p = parseQrLink('agentconnect://link#v=1&s=api.example.test%2Fv1&c=$_code');
      expect(p.link!.apiBase, 'https://api.example.test/v1');
      expect(p.link!.consoleOrigin, isNull);
      expect(isQrLink('agentconnect://link#v=1'), isTrue);
    });

    test('reads v1 and the number-matching v2; an unknown payload version asks for an update', () {
      expect(parseQrLink(_qr(v: '2')).link!.code, _code);
      expect(parseQrLink(_qr(v: '3')).problem, QrLinkProblem.updateApp);
      expect(parseQrLink('agentconnect://link#v=9').problem, QrLinkProblem.updateApp);
    });

    test('anything else is not a sign-in code', () {
      for (final raw in [
        'hello',
        'https://example.test/',
        'https://console.example.test/acme/sessions/s1',
        'http://console.example.test/mobile/link#v=1&s=api.example.test&c=$_code', // the code must be https
        'https://console.example.test/mobile/link#s=api.example.test&c=$_code', // no version
        _qr(s: 'http%3A%2F%2Fapi.example.test%2Fv1'), // the server must be https
        _qr(s: 'pat%40api.example.test%2Fv1'), // no user info
        _qr(s: 'api.example.test%2Fv1%3Fx%3D1'), // no query
        _qr(s: 'localhost%2Fv1'), // a host with a dot
        _qr(c: 'short'),
        _qr(c: '${_code}x'),
        _qr(c: 'AbCdEfGhIjKlMnOpQrSt+/'),
        'https://pat@console.example.test/mobile/link#v=1&s=api.example.test&c=$_code',
      ]) {
        expect(parseQrLink(raw).problem, QrLinkProblem.notACode, reason: raw);
      }
      expect(isQrLink('https://console.example.test/acme/sessions/s1'), isFalse);
      expect(isQrLink('agentconnect-test://oauth/callback?code=x'), isFalse);
    });

    test('origins compare scheme, host and port', () {
      expect(sameOrigin('https://console.example.test', 'https://CONSOLE.example.test/'), isTrue);
      expect(sameOrigin('https://console.example.test', 'https://console.example.test:443'), isTrue);
      expect(sameOrigin('https://console.example.test', 'https://other.example.test'), isFalse);
      expect(sameOrigin('https://console.example.test', 'http://console.example.test'), isFalse);
      expect(sameOrigin('https://console.example.test', 'https://console.example.test:8443'), isFalse);
    });
  });

  group('trusting the server', () {
    test('known: the build\'s servers and those accounts use; anything else is confirmed', () {
      const known = ['https://api.example.test/v1', 'https://api.other.example.test/v1'];
      expect(isKnownQrServer('https://api.example.test/v1', known), isTrue);
      expect(isKnownQrServer('https://API.example.test/v1/', known), isTrue);
      expect(isKnownQrServer('https://api.unknown.example.test/v1', known), isFalse);
    });

    test('AppState knows its own server, the second built-in one and its accounts\' servers', () async {
      SharedPreferences.setMockInitialValues({});
      final secrets = MemoryStore();
      const alt = AppEnv(
          name: 'Production',
          apiBase: 'https://api.prod.example.test/v1',
          callbackHost: 'console.prod.example.test',
          callbackPath: '/mobile/oauth/callback',
          urlScheme: 'agentconnect');
      await AccountStore(secrets).save([
        const Account(
            id: 'a',
            apiBase: 'https://api.self.example.test/v1',
            auth: AuthInfo(issuer: 'https://as.example.test', tokenEndpoint: 'https://as.example.test/oauth/token', clientId: 'c'),
            orgId: 'o1',
            orgName: 'Acme',
            userId: 'u1',
            userName: 'Pat'),
      ]);
      final app = AppState(secrets: secrets, build: const BuildConfig(env: AppEnv.placeholder, alt: alt));
      await app.init();
      expect(app.isKnownServer('https://api.example.test/v1'), isTrue);
      expect(app.isKnownServer('https://api.prod.example.test/v1'), isTrue);
      expect(app.isKnownServer('https://api.self.example.test/v1'), isTrue);
      expect(app.isKnownServer('https://api.unknown.example.test/v1'), isFalse);
      app.dispose();
    });
  });

  group('claim and polling', () {
    // The test binding answers every HttpClient request with 400; these talk to a real loopback server.
    HttpOverrides? overrides;
    setUpAll(() {
      overrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });
    tearDownAll(() => HttpOverrides.global = overrides);

    late _Cp cp;
    late List<Duration> sleeps;
    late InstallationIds ids;
    late ClientStore clients;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      cp = _Cp();
      await cp.start();
      sleeps = [];
      final secrets = MemoryStore();
      ids = InstallationIds(secrets);
      clients = ClientStore(secrets);
    });
    tearDown(() => cp.server.close(force: true));

    QrSignInFlow flow() => QrSignInFlow(
          clients: clients,
          redirectUri: 'https://console.example.test/mobile/oauth/callback',
          installations: ids,
          device: () async => _phone,
          sleep: (d) async => sleeps.add(d),
        );

    QrLink link({String? console = 'https://console.example.test'}) =>
        QrLink(apiBase: cp.base, code: _code, consoleOrigin: console);

    Future<QrSignInError> failure(Future<Object?> f) async {
      try {
        await f;
      } on QrSignInException catch (e) {
        return e.error;
      }
      fail('did not fail');
    }

    test('pending, slow_down, then the tokens of the approved organization', () async {
      cp.polls.addAll(['authorization_pending', 'slow_down', _Cp.tokens()]);
      var claimed = 0;
      final r = await flow().run(link(), onClaimed: (_) => claimed++);

      expect(r.grant.tokens.orgId, 'o1');
      expect(r.grant.tokens.orgName, 'Acme');
      expect(r.grant.tokens.canWrite, isTrue);
      expect(r.grant.server.deviceLinkEndpoint, '${cp.origin}/oauth/device-link');
      expect(r.consoleOrigin, 'https://console.example.test');
      expect(claimed, 1);
      // Every interval, and two seconds longer after slow_down.
      expect(sleeps, const [Duration(seconds: 2), Duration(seconds: 2), Duration(seconds: 4)]);

      final claim = cp.to('/oauth/device-link').single;
      expect(claim['code'], _code);
      expect(claim['client_id'], r.grant.clientId);
      expect(claim['code_challenge_method'], 'S256');
      expect(claim['installation_id'], await ids.read(cp.base));
      expect(claim['device_name'], 'Pixel 8');
      expect(claim['device_platform'], 'android');
      expect(claim['app_version'], '1.2.3');
      final polls = cp.to('/oauth/token');
      expect(polls, hasLength(3));
      for (final p in polls) {
        expect(p['grant_type'], deviceLinkGrantType);
        expect(p['code'], _code);
        expect(p['client_id'], r.grant.clientId);
        expect(pkceChallenge(p['code_verifier']!), cp.challenge);
      }
    });

    test('cancelled on the computer', () async {
      cp.polls.addAll(['authorization_pending', 'access_denied']);
      expect(await failure(flow().run(link())), QrSignInError.denied);
    });

    test('expired at the claim or while waiting', () async {
      cp.polls.add('expired_token');
      expect(await failure(flow().run(link())), QrSignInError.expired);
      cp.claimError = 'expired_token';
      expect(await failure(flow().run(link())), QrSignInError.expired);
    });

    test('already used; never issued; no longer a member', () async {
      // The server's words (oauthService.claimDeviceLink).
      cp.claimError = 'invalid_grant';
      cp.claimDescription = 'the code was already used';
      expect(await failure(flow().run(link())), QrSignInError.used);
      cp.claimDescription = 'unknown code';
      expect(await failure(flow().run(link())), QrSignInError.invalid);
      // No words to tell them apart: neutral.
      cp.claimDescription = null;
      expect(await failure(flow().run(link())), QrSignInError.invalid);
      cp.claimError = null;
      cp.polls.add(('invalid_grant', 'no longer a member of the organization'));
      expect(await failure(flow().run(link())), QrSignInError.notMember);
    });

    test('a console_origin other than the code\'s stops before polling', () async {
      cp.consoleOrigin = 'https://elsewhere.example.test';
      expect(await failure(flow().run(link())), QrSignInError.mismatch);
      expect(cp.to('/oauth/token'), isEmpty);
      // A scheme link names no console: the server's word is taken and kept.
      cp.polls.add(_Cp.tokens());
      expect((await flow().run(link(console: null))).consoleOrigin, 'https://elsewhere.example.test');
    });

    test('a server without QR sign-in is told apart before any claim', () async {
      cp.qr = false;
      expect(await failure(flow().run(link())), QrSignInError.unsupported);
      expect(cp.to('/oauth/device-link'), isEmpty);
      expect(cp.to('/oauth/register'), isEmpty);
    });

    test('an address without AgentConnect does not match its code; one that does not answer is unreachable', () async {
      cp.discovery = false;
      expect(await failure(flow().run(link())), QrSignInError.mismatch);
      expect(cp.to('/oauth/device-link'), isEmpty);
      final gone = link();
      await cp.server.close(force: true);
      expect(await failure(flow().run(gone)), QrSignInError.network);
    });

    test('an unknown client registers again once, as a new device', () async {
      await clients.write(cp.origin, 'https://console.example.test/mobile/oauth/callback',
          ClientRegistration('client-gone', DateTime.now()));
      final before = await ids.ensure(cp.base);
      cp.polls.add(_Cp.tokens());
      final r = await flow().run(link());
      expect(r.grant.clientId, 'client-1');
      expect(cp.to('/oauth/register'), hasLength(1));
      final claims = cp.to('/oauth/device-link');
      expect(claims.map((c) => c['client_id']), ['client-gone', 'client-1']);
      expect(claims.last['installation_id'], isNot(before));
      expect(await ids.read(cp.base), claims.last['installation_id']);
    });

    test('hands the claim\'s matching number to the screen, and none from an older server', () async {
      cp.polls.add(_Cp.tokens());
      cp.matchNumber = 47;
      int? shown;
      await flow().run(link(), onClaimed: (n) => shown = n);
      expect(shown, 47);

      cp.polls.add(_Cp.tokens());
      cp.matchNumber = null;
      shown = 0;
      await flow().run(link(), onClaimed: (n) => shown = n);
      expect(shown, isNull);
    });

    test('rate limited', () async {
      cp.claimError = 'slow_down';
      cp.claimStatus = 429;
      expect(await failure(flow().run(link())), QrSignInError.rateLimited);
    });

    test('stopped while waiting', () async {
      final cancel = QrCancel();
      final f = flow().run(link(), onClaimed: (_) => cancel.cancel(), cancel: cancel);
      expect(await failure(f), QrSignInError.cancelled);
      expect(cp.to('/oauth/token'), isEmpty);
    });

    group('the account', () {
      late AppState app;
      const native = MethodChannel('agentconnect/native');
      late List<String> nativeCalls;
      setUp(() async {
        // A system that was never asked about notifications.
        nativeCalls = [];
        var status = 'undetermined';
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(native, (c) async {
          nativeCalls.add(c.method);
          if (c.method == 'notifyStatus') return status;
          if (c.method == 'notifyRequest') status = 'granted';
          return null;
        });
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(native, null));
        app = AppState(
          secrets: MemoryStore(),
          build: const BuildConfig(env: AppEnv.placeholder),
          deviceInfo: () async => _phone,
          qrFlow: (redirect, clients, devices) => QrSignInFlow(
              clients: clients,
              redirectUri: redirect,
              installations: devices.ids,
              device: devices.info,
              sleep: (_) async {}),
        );
        await app.init();
      });
      tearDown(() => app.dispose());

      test('is shown before it opens, then stored like a browser sign-in with its console', () async {
        cp.polls.add(_Cp.tokens(scope: 'mcp:read'));
        final pending = await app.qrSignIn(link());
        expect(pending.org!.name, 'Acme');
        expect(pending.me!.name, 'Pat Example');
        expect(pending.canWrite, isFalse);
        expect(app.accounts, isEmpty);
        // Nobody signed in yet: no notification prompt.
        expect(nativeCalls, isNot(contains('notifyRequest')));

        await app.openQrAccount(pending);
        // Right after the first sign-in: the system's prompt, once.
        await pumpEventQueue();
        expect(nativeCalls.where((m) => m == 'notifyRequest'), hasLength(1));
        expect(app.notificationsAllowed, isTrue);
        final a = app.current!;
        expect(a.apiBase, cp.base);
        expect(a.orgId, 'o1');
        expect(a.consoleOrigin, 'https://console.example.test');
        expect(a.auth.clientId, 'client-1');
        expect(await TokenStore(app.secrets).read(a.id), isNotNull);
        final stored = await app.store.load();
        expect(stored.single.consoleOrigin, 'https://console.example.test');
        // The server is offered at sign-in from now on, and console links go to its console.
        expect(app.environments.map((e) => e.apiBase), contains(cp.base));
        expect((await app.store.qrServers()).single.callbackHost, 'console.example.test');
        expect(app.isKnownServer(cp.base), isTrue);
        expect(consoleUri(app, 'acme', 'sessions/s1').toString(), 'https://console.example.test/acme/sessions/s1');
      });

      test('the member cancels: the grant is revoked and nothing is kept', () async {
        cp.polls.add(_Cp.tokens());
        final pending = await app.qrSignIn(link());
        await app.discardQrAccount(pending);
        expect(cp.to('/oauth/revoke').single['token'], 'rt-qr');
        expect(app.accounts, isEmpty);
        expect(await app.devices.ids.read(cp.base), isNull);
        expect(app.qrEnvs, isEmpty);
      });
    });
  });

  group('screens', () {
    final l = lookupAppLocalizations(const Locale('en'));

    Widget host(AppState app, Widget child) => AppScope(
          state: app,
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (c) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(
                        builder: (_) => AppScope(state: app, child: child))),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );

    Future<AppState> state({Fetch? fetch}) async {
      SharedPreferences.setMockInitialValues({});
      final app = AppState(
        secrets: MemoryStore(),
        build: const BuildConfig(env: AppEnv.placeholder),
        deviceInfo: () async => _phone,
        qrFlow: (redirect, clients, devices) => QrSignInFlow(
            clients: clients,
            redirectUri: redirect,
            installations: devices.ids,
            device: devices.info,
            fetch: fetch),
      );
      await app.init();
      return app;
    }

    /// Lets the flow run until [text] shows: the poll's waits on fake time,
    /// and what the app read during `init` (outside fake time) on the real loop.
    Future<void> until(WidgetTester tester, String text) async {
      for (var i = 0; i < 30 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    test('every stop has its words', () {
      expect(qrSignInErrorText(l, QrSignInError.expired, 'h'), 'This code has expired. Show a new code on your computer');
      expect(qrSignInErrorText(l, QrSignInError.used, 'h'),
          'This code was already used. If that wasn\'t you, check Devices in your profile');
      expect(qrSignInErrorText(l, QrSignInError.invalid, 'h'), 'This code isn\'t valid. Show a new code on your computer');
      expect(qrSignInErrorText(l, QrSignInError.denied, 'h'), 'Sign-in was cancelled on your computer');
      expect(qrSignInErrorText(l, QrSignInError.mismatch, 'h'), 'This code does not match its server');
      expect(qrSignInErrorText(l, QrSignInError.unsupported, 'h'), 'This server does not support QR sign-in yet');
      expect(qrSignInErrorText(l, QrSignInError.network, 'api.example.test'), contains('api.example.test'));
      for (final e in QrSignInError.values) {
        expect(qrSignInErrorText(l, e, 'h'), isNotEmpty);
      }
    });

    testWidgets('not a sign-in code, and a newer one', (tester) async {
      final app = (await tester.runAsync(state))!;
      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink('hello'))));
      await open(tester);
      expect(find.text('This is not a sign-in code'), findsOneWidget);
      expect(find.text('Scan again'), findsOneWidget);
      expect(find.text('Close'), findsOneWidget);

      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink(_qr(v: '3')))));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await open(tester);
      expect(find.text('Update the app to use this code'), findsOneWidget);
      // Scanning again won't help: the app is what needs to change.
      expect(find.text('Scan again'), findsNothing);
      app.dispose();
    });

    testWidgets('an unknown server is confirmed first, by name, before any request', (tester) async {
      final calls = <Uri>[];
      final app = (await tester.runAsync(() => state(fetch: (url, {form, json}) async {
            calls.add(url);
            return const FetchResult(404, '{}');
          })))!;
      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink(_qr(s: 'api.unknown.example.test%2Fv1')))));
      await open(tester);
      expect(find.text('Sign in to the server at api.unknown.example.test?'), findsOneWidget);
      expect(find.text('Continue only if your organization runs AgentConnect there.'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(calls, isEmpty);
      app.dispose();
    });

    testWidgets('the build\'s own server goes straight on; a refusal on the computer is said so', (tester) async {
      final fake = _FakeCp();
      final app = (await tester.runAsync(() => state(fetch: fake.fetch)))!;
      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink(_qr()))));
      await tester.tap(find.text('open'));
      await until(tester, 'Sign-in was cancelled on your computer');
      expect(find.text('Sign-in was cancelled on your computer'), findsOneWidget);
      expect(fake.claims, 1);
      expect(find.text('Scan again'), findsOneWidget);
      app.dispose();
    });

    testWidgets('while waiting it names this phone', (tester) async {
      final fake = _FakeCp(answer: 'authorization_pending');
      final app = (await tester.runAsync(() => state(fetch: fake.fetch)))!;
      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink(_qr()))));
      await tester.tap(find.text('open'));
      await until(tester, 'Confirm on your computer');
      expect(find.text('Confirm on your computer'), findsOneWidget);
      expect(find.text('Your computer asks whether Pixel 8 may sign in. Choose Sign in there.'), findsOneWidget);
      // Leaving stops the polling.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final polled = fake.polls;
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('open'), findsOneWidget);
      expect(fake.polls, polled);
      app.dispose();
    });

    testWidgets('while waiting it shows the number to pick on the computer', (tester) async {
      final fake = _FakeCp(answer: 'authorization_pending', matchNumber: 47);
      final app = (await tester.runAsync(() => state(fetch: fake.fetch)))!;
      await tester.pumpWidget(host(app, QrSignInScreen(parsed: parseQrLink(_qr(v: '2')))));
      await tester.tap(find.text('open'));
      await until(tester, 'Confirm on your computer');
      expect(find.text('Your computer asks whether Pixel 8 may sign in. Pick this number there:'), findsOneWidget);
      expect(find.byKey(const Key('qr-match-number')), findsOneWidget);
      expect(find.text('47'), findsOneWidget);
      expect(find.bySemanticsLabel('Number to pick on your computer: 47'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      app.dispose();
    });

    testWidgets('no camera access: the system settings or the browser', (tester) async {
      final app = (await tester.runAsync(state))!;
      await tester.pumpWidget(host(app, const Scaffold(body: QrCameraProblem(denied: true))));
      await open(tester);
      expect(find.text('Allow camera access in Settings, or sign in with the browser'), findsOneWidget);
      expect(find.text('Open Settings'), findsOneWidget);
      await tester.tap(find.text('Sign in with browser'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);

      await tester.pumpWidget(host(app, const Scaffold(body: QrCameraProblem(denied: false))));
      await open(tester);
      expect(find.text('Open Settings'), findsNothing);
      expect(find.text('Sign in with browser'), findsOneWidget);
      app.dispose();
    });
  });
}

/// The build's own server (`api.example.test`, AS on the same host), answered
/// without a network: QR sign-in declared, every poll gets [answer].
class _FakeCp {
  _FakeCp({this.answer = 'access_denied', this.matchNumber});
  final String answer;
  final int? matchNumber;
  int claims = 0;
  int polls = 0;
  static const _as = 'https://api.example.test';

  Future<FetchResult> fetch(Uri url, {Map<String, String>? form, Object? json}) async {
    FetchResult ok(Object body, [int status = 200]) => FetchResult(status, jsonEncode(body));
    switch (url.path) {
      case '/.well-known/oauth-protected-resource':
        return ok({'resource': _as, 'authorization_servers': [_as]});
      case '/.well-known/oauth-authorization-server':
        return ok({
          'issuer': _as,
          'authorization_endpoint': '$_as/oauth/authorize',
          'token_endpoint': '$_as/oauth/token',
          'registration_endpoint': '$_as/oauth/register',
          'agentconnect_device_link_endpoint': '$_as/oauth/device-link',
        });
      case '/oauth/register':
        return ok({'client_id': 'client-1'}, 201);
      case '/oauth/device-link':
        claims++;
        return ok({
          'interval': 2,
          'expires_in': 60,
          'console_origin': 'https://console.example.test',
          'match_number': ?matchNumber,
        });
      case '/oauth/token':
        polls++;
        return ok({'error': answer}, 400);
    }
    return const FetchResult(404, '{}');
  }
}
