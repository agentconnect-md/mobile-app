import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/account_store.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/device.dart';
import 'package:agentconnect/core/auth/http_fetch.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/org_switch.dart';
import 'package:agentconnect/core/auth/sign_in_flow.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/settings/org_switcher.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/adaptive.dart';
import 'package:agentconnect/ui/icons.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Control Plane on loopback with the token exchange: OAuth at the root, the
/// API under `/v1`. [exchange] answers the exchanges in order. Tokens are fake.
class _Cp {
  late HttpServer server;
  final seen = <({String method, String path, String? bearer, Map<String, String> form})>[];
  bool exchangeListed = true;
  final exchange = <Object>[];
  List<Map<String, Object?>> orgs = const [];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final form = req.headers.contentType?.subType == 'x-www-form-urlencoded' ? Uri.splitQueryString(text) : <String, String>{};
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      seen.add((method: req.method, path: req.uri.path, bearer: auth?.substring(7), form: form));
      final res = req.response..headers.contentType = ContentType.json;
      void send(int status, Object body) {
        res.statusCode = status;
        res.write(jsonEncode(body));
      }

      switch ('${req.method} ${req.uri.path}') {
        case 'GET /.well-known/oauth-authorization-server':
          send(200, {
            'issuer': origin,
            'token_endpoint': '$origin/oauth/token',
            'grant_types_supported': [
              'authorization_code',
              'refresh_token',
              if (exchangeListed) tokenExchangeGrantType,
            ],
          });
        case 'POST /oauth/token':
          final next = exchange.isEmpty ? ('invalid_grant', null) : exchange.removeAt(0);
          if (next is Map) {
            send(200, next);
          } else {
            final (code, description) = next as (String, String?);
            send(400, {'error': code, 'error_description': ?description});
          }
        case 'GET /v1/orgs':
          send(200, orgs);
        case 'PUT /v1/me/devices/current':
          send(200, {});
        default:
          send(404, {'message': 'no'});
      }
      await res.close();
    });
  }

  String get origin => 'http://${server.address.host}:${server.port}';
  String get base => '$origin/v1';

  AuthInfo get auth => AuthInfo(issuer: origin, tokenEndpoint: '$origin/oauth/token', clientId: 'client-fake');

  List<Map<String, String>> exchanges() => [
        for (final r in seen)
          if (r.path == '/oauth/token') r.form,
      ];

  static Map<String, Object> tokens({String org = 'o2', String name = 'Beta', String scope = 'mcp:read mcp:write'}) => {
        'access_token': 'at-new',
        'issued_token_type': 'urn:ietf:params:oauth:token-type:access_token',
        'token_type': 'Bearer',
        'expires_in': 3600,
        'refresh_token': 'rt-new',
        'scope': scope,
        'org_id': org,
        'org_name': name,
      };
}

Account _account(String id, String org, String base, AuthInfo auth, {String? console}) => Account(
      id: id,
      apiBase: base,
      auth: auth,
      orgId: org,
      orgName: 'Org $org',
      userId: 'u1',
      userName: 'Pat Example',
      consoleOrigin: console,
    );

TokenSet _tokens(String name, {String scope = 'mcp:read mcp:write'}) => TokenSet(
      accessToken: 'at-$name',
      refreshToken: 'rt-$name',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
      scope: scope,
    );

final _phone = DeviceInfo(name: 'Pixel 8', platform: 'android', model: 'Pixel 8', osVersion: '15', appVersion: '1.2.3');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the exchange request', () {
    test('a device grant\'s refresh token for the target organization; scope only when asked', () async {
      final calls = <(Uri, Map<String, String>?)>[];
      Future<FetchResult> fetch(Uri url, {Map<String, String>? form, Object? json}) async {
        calls.add((url, form));
        return FetchResult(200, jsonEncode(_Cp.tokens(scope: 'mcp:read')));
      }

      final t = await exchangeForOrg('https://api.example.test/oauth/token', 'client-1', 'rt-source', 'o2', fetch: fetch);
      expect(calls.single.$1.toString(), 'https://api.example.test/oauth/token');
      expect(calls.single.$2, {
        'grant_type': 'urn:ietf:params:oauth:grant-type:token-exchange',
        'subject_token': 'rt-source',
        'subject_token_type': 'urn:ietf:params:oauth:token-type:refresh_token',
        'client_id': 'client-1',
        'audience': 'o2',
      });
      expect(t.orgId, 'o2');
      expect(t.orgName, 'Beta');
      expect(t.refreshToken, 'rt-new');
      expect(t.canWrite, isFalse);

      await exchangeForOrg('https://api.example.test/oauth/token', 'client-1', 'rt-source', 'o2',
          scope: 'mcp:read', fetch: fetch);
      expect(calls.last.$2!['scope'], 'mcp:read');
    });

    test('the metadata says whether the server can exchange', () async {
      Fetch answer(int status, Object body) => (url, {form, json}) async {
            expect(url.toString(), 'https://api.example.test/.well-known/oauth-authorization-server');
            return FetchResult(status, jsonEncode(body));
          };
      expect(
          await supportsTokenExchange('https://api.example.test',
              fetch: answer(200, {
                'grant_types_supported': ['authorization_code', 'refresh_token', tokenExchangeGrantType]
              })),
          isTrue);
      expect(
          await supportsTokenExchange('https://api.example.test',
              fetch: answer(200, {
                'grant_types_supported': ['authorization_code', 'refresh_token']
              })),
          isFalse);
      expect(await supportsTokenExchange('https://api.example.test', fetch: answer(200, {})), isFalse);
      expect(await supportsTokenExchange('https://api.example.test', fetch: answer(404, {})), isFalse);
      expect(supportsTokenExchange('https://api.example.test', fetch: answer(503, {})), throwsA(isA<NetworkException>()));
    });

    test('each refusal has its answer', () {
      OrgSwitchFailure of(String code, [String? d, int status = 400]) =>
          switchFailureOf(OAuthError(code, status: status, description: d));
      expect(of('invalid_target', 'organization requires single sign-on'), OrgSwitchFailure.sso);
      expect(of('invalid_target', 'not a member of the organization'), OrgSwitchFailure.failed);
      expect(of('invalid_grant'), OrgSwitchFailure.browser);
      expect(of('unsupported_grant_type'), OrgSwitchFailure.browser);
      expect(of('invalid_client', null, 401), OrgSwitchFailure.browser);
      expect(of('invalid_request', 'too many switches'), OrgSwitchFailure.rateLimited);
      expect(of('invalid_scope'), OrgSwitchFailure.failed);
      expect(of('server_error', null, 503), OrgSwitchFailure.network);
    });
  });

  group('the list', () {
    final auth = AuthInfo(issuer: 'https://api.example.test', tokenEndpoint: 't', clientId: 'c');
    const one = 'https://api.example.test/v1', two = 'https://api.other.example.test/v1';
    String name(String s) => Uri.parse(s).host;

    test('grouped by server, the open one\'s first; signed-in organizations carry their account', () {
      final a = _account('a', 'o1', one, auth);
      final b = _account('b', 'o9', two, auth);
      final groups = orgGroups(
        accounts: [a, b],
        current: b,
        fetched: {
          one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
          two: const [Org(id: 'o8', name: 'Gamma'), Org(id: 'o9', name: 'Delta')],
        },
        serverName: name,
      );
      expect(groups.map((g) => g.name), ['api.other.example.test', 'api.example.test']);
      expect(groups[0].entries.map((e) => (e.org.name, e.signedIn, e.current)),
          [('Gamma', false, false), ('Delta', true, true)]);
      expect(groups[1].entries.map((e) => (e.org.name, e.signedIn, e.current)),
          [('Acme', true, false), ('Beta', false, false)]);
      expect(groups[1].entries.first.account, same(a));
    });

    test('before or without GET /orgs: the organizations signed in here', () {
      final a = _account('a', 'o1', one, auth);
      final c = _account('c', 'o3', one, auth);
      final groups = orgGroups(
        accounts: [a, c],
        current: a,
        fetched: {
          one: const [Org(id: 'o1', name: 'Acme')],
        },
        failed: {two},
        serverName: name,
      );
      expect(groups, hasLength(1));
      // An account the list lacks still shows, after the listed ones.
      expect(groups.single.entries.map((e) => (e.org.id, e.org.name, e.signedIn)), [('o1', 'Acme', true), ('o3', 'Org o3', true)]);
      expect(orgGroups(accounts: [a], current: a, fetched: {}, failed: {one}, serverName: name).single.loadFailed, isTrue);
    });
  });

  group('switching', () {
    // The test binding answers every HttpClient request with 400; these talk to a real loopback server.
    HttpOverrides? overrides;
    setUpAll(() {
      overrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });
    tearDownAll(() => HttpOverrides.global = overrides);

    late _Cp cp;
    late MemoryStore secrets;
    late AppState app;
    AppEnv? browserEnv;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      cp = _Cp();
      await cp.start();
      browserEnv = null;
    });
    tearDown(() async {
      app.dispose();
      await cp.server.close(force: true);
    });

    Future<void> start(List<(Account, TokenSet)> signedIn) async {
      secrets = MemoryStore();
      await AccountStore(secrets).save([for (final (a, _) in signedIn) a]);
      for (final (a, t) in signedIn) {
        await TokenStore(secrets).write(a.id, t);
      }
      await AccountStore(secrets).setCurrentId(signedIn.first.$1.id);
      app = AppState(
        secrets: secrets,
        build: const BuildConfig(env: AppEnv.placeholder),
        deviceInfo: () async => _phone,
        flow: (env, clients) {
          browserEnv = env;
          return SignInFlow(env: env, clients: clients, fetch: (u, {form, json}) => throw NetworkException());
        },
      );
      await app.init();
      await app.deviceCheckIn;
    }

    test('a new organization opens without the browser, stored like a sign-in; the source is untouched', () async {
      cp.exchange.add(_Cp.tokens());
      final a = _account('a', 'o1', cp.base, cp.auth, console: 'https://console.example.test');
      await start([(a, _tokens('a'))]);

      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta (listed)')), isNull);
      expect(cp.exchanges().single, {
        'grant_type': tokenExchangeGrantType,
        'subject_token': 'rt-a',
        'subject_token_type': refreshTokenType,
        'client_id': 'client-fake',
        'audience': 'o2',
      });
      final n = app.current!;
      expect(n.id, isNot('a'));
      expect((n.apiBase, n.orgId, n.orgName), (cp.base, 'o2', 'Beta'));
      expect((n.userId, n.userName), ('u1', 'Pat Example'));
      expect(n.consoleOrigin, 'https://console.example.test');
      expect(n.auth.clientId, 'client-fake');
      expect(n.auth.tokenEndpoint, cp.auth.tokenEndpoint);
      expect(app.accounts.map((x) => x.orgId), ['o1', 'o2']);
      expect((await app.store.load()).map((x) => x.orgId), ['o1', 'o2']);
      expect(await app.store.currentId(), n.id);
      expect((await TokenStore(secrets).read(n.id))!.refreshToken, 'rt-new');
      // The exchange neither rotates nor consumes the source refresh token.
      expect((await TokenStore(secrets).read('a'))!.refreshToken, 'rt-a');
      // The device's check-in for the new grant.
      await app.deviceCheckIn;
      expect(cp.seen.where((r) => r.method == 'PUT' && r.path == '/v1/me/devices/current').last.bearer, 'at-new');

      // Back to the first one: as before, no exchange.
      expect(await app.switchToOrg(cp.base, const Org(id: 'o1', name: 'Org o1')), isNull);
      expect(app.current!.id, 'a');
      expect(cp.exchanges(), hasLength(1));
    });

    test('a view-only sign-in switches view only (no scope sent)', () async {
      cp.exchange.add(_Cp.tokens(scope: 'mcp:read'));
      final a = _account('a', 'o1', cp.base, cp.auth);
      await start([(a, _tokens('a', scope: 'mcp:read'))]);
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), isNull);
      expect(cp.exchanges().single.containsKey('scope'), isFalse);
      expect(app.canWrite, isFalse);
    });

    test('an organization that requires single sign-on is refused; nothing is stored', () async {
      cp.exchange.add(('invalid_target', 'organization requires single sign-on'));
      final a = _account('a', 'o1', cp.base, cp.auth);
      await start([(a, _tokens('a'))]);
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), OrgSwitchFailure.sso);
      expect(app.accounts.map((x) => x.id), ['a']);
      expect(app.current!.id, 'a');
    });

    test('a sign-in that is not a device grant: another account on the server is tried, the open one first', () async {
      cp.exchange
        ..add(('invalid_grant', 'not a device grant'))
        ..add(_Cp.tokens(org: 'o3', name: 'Gamma'));
      final a = _account('a', 'o1', cp.base, cp.auth);
      final b = _account('b', 'o2', cp.base, cp.auth);
      final other = _account('x', 'o9', 'https://api.other.example.test/v1', cp.auth);
      await start([(b, _tokens('b')), (a, _tokens('a')), (other, _tokens('x'))]);
      expect(app.current!.id, 'b');
      expect(await app.switchToOrg(cp.base, const Org(id: 'o3', name: 'Gamma')), isNull);
      expect(cp.exchanges().map((f) => f['subject_token']), ['rt-b', 'rt-a']);
      expect(app.current!.orgId, 'o3');
    });

    test('no account can exchange: the browser is offered', () async {
      cp.exchange.add(('invalid_grant', null));
      final a = _account('a', 'o1', cp.base, cp.auth);
      await start([(a, _tokens('a'))]);
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), OrgSwitchFailure.browser);
      expect(app.accounts, hasLength(1));
    });

    test('an older server: unsupported grant type, or metadata without it (then nothing is sent)', () async {
      cp.exchange.add(('unsupported_grant_type', null));
      final a = _account('a', 'o1', cp.base, cp.auth);
      await start([(a, _tokens('a'))]);
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), OrgSwitchFailure.browser);

      cp.exchangeListed = false;
      cp.seen.clear();
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), OrgSwitchFailure.browser);
      expect(cp.exchanges(), isEmpty);
    });

    test('rate limited', () async {
      cp.exchange.add(('invalid_request', 'too many organization switches'));
      final a = _account('a', 'o1', cp.base, cp.auth);
      await start([(a, _tokens('a'))]);
      expect(await app.switchToOrg(cp.base, const Org(id: 'o2', name: 'Beta')), OrgSwitchFailure.rateLimited);
    });

    test('GET /orgs per server lists every membership; a server that fails is told apart', () async {
      cp.orgs = [
        {'id': 'o1', 'name': 'Acme'},
        {'id': 'o2', 'name': 'Beta'},
      ];
      final a = _account('a', 'o1', cp.base, cp.auth);
      // Nothing answers on this one.
      final other = _account('x', 'o9', 'http://127.0.0.1:1/v1', cp.auth);
      await start([(a, _tokens('a')), (other, _tokens('x'))]);
      final orgs = await app.memberOrgs();
      expect(orgs[cp.base]!.map((o) => o.name), ['Acme', 'Beta']);
      expect(cp.seen.where((r) => r.path == '/v1/orgs').single.bearer, 'at-a');
      expect(orgs.containsKey(other.apiBase), isTrue);
      expect(orgs[other.apiBase], isNull);
    });

    test('the browser sign-in offered for a server goes to that server', () async {
      // A server first reached with a QR code: its console takes the callback.
      const base = 'https://api.other.example.test/v1';
      final a = _account('a', 'o1', base, cp.auth, console: 'https://console.other.example.test');
      await start([(a, _tokens('a'))]);
      expect(await app.signInToServer(base), SignInFailure.network);
      expect(browserEnv!.apiBase, base);
      expect(browserEnv!.callbackHost, 'console.other.example.test');
      expect(app.env.apiBase, AppEnv.placeholder.apiBase);
    });
  });

  group('screens', () {
    final l = lookupAppLocalizations(const Locale('en'));
    const one = 'https://api.example.test/v1', two = 'https://api.other.example.test/v1';
    final auth = AuthInfo(issuer: 'https://api.example.test', tokenEndpoint: 't', clientId: 'c');

    AppState state(List<Account> accounts) {
      final app = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
      app.accounts = accounts;
      app.current = accounts.first;
      return app;
    }

    Widget host(AppState app, Widget child) => AppScope(
          state: app,
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        );

    late Completer<OrgSwitchFailure?> answer;
    late List<String> switched, browsed;
    OrgSwitcherModel model(Map<String, List<Org>?> orgs) {
      answer = Completer();
      switched = [];
      browsed = [];
      return OrgSwitcherModel(
        load: () async => orgs,
        switchTo: (s, o) {
          switched.add(o.id);
          return answer.future;
        },
        browser: (s) async {
          browsed.add(s);
          return SignInFailure.cancelled;
        },
      );
    }

    Finder row(String name) => find.ancestor(of: find.text(name), matching: find.byType(ListTile));

    testWidgets('signed-in rows carry a check mark; picking another shows a spinner on its row', (tester) async {
      final a = _account('a', 'o1', one, auth);
      final app = state([a]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
      });
      var opened = 0;
      await tester.pumpWidget(host(app, OrgList(model: m, onOpened: () => opened++)));
      await tester.pump();
      expect(find.text('Acme'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      // One server: no server headings.
      expect(find.text('Test'), findsNothing);
      expect(find.descendant(of: row('Acme'), matching: find.byIcon(AppIcons.check)), findsOneWidget);
      expect(find.descendant(of: row('Beta'), matching: find.byIcon(AppIcons.check)), findsNothing);
      expect(find.text('Current · Pat Example'), findsOneWidget);

      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(switched, ['o2']);
      expect(find.descendant(of: row('Beta'), matching: find.byType(Spinner)), findsOneWidget);
      expect(find.descendant(of: row('Acme'), matching: find.byType(Spinner)), findsNothing);
      // Nothing else can be picked meanwhile.
      await tester.tap(find.text('Acme'));
      await tester.pump();
      expect(switched, ['o2']);

      answer.complete(null);
      await tester.pump();
      expect(opened, 1);
      expect(find.byType(Spinner), findsNothing);
      app.dispose();
    });

    testWidgets('the sheet closes once the picked organization is open', (tester) async {
      final app = state([_account('a', 'o1', one, auth)]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
      });
      await tester.pumpWidget(host(
          app,
          Builder(
              builder: (c) =>
                  TextButton(onPressed: () => showOrgSwitcher(c, model: m), child: const Text('switch')))));
      await tester.tap(find.text('switch'));
      await tester.pumpAndSettle();
      expect(find.text('Organizations'), findsOneWidget);
      await tester.tap(find.text('Beta'));
      await tester.pump();
      answer.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('Organizations'), findsNothing);
      expect(switched, ['o2']);
      app.dispose();
    });

    testWidgets('several servers: grouped under their names', (tester) async {
      final app = state([_account('a', 'o1', one, auth), _account('b', 'o9', two, auth)]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme')],
        two: null,
      });
      await tester.pumpWidget(host(app, OrgList(model: m)));
      await tester.pump();
      // The build's own server by its name, another by its host.
      expect(find.text('Test'), findsOneWidget);
      expect(find.text('api.other.example.test'), findsOneWidget);
      expect(find.text('Org o9'), findsOneWidget);
      expect(find.text('Couldn\'t load your other organizations on api.other.example.test.'), findsOneWidget);
      app.dispose();
    });

    testWidgets('single sign-on: the message and the browser sign-in for that server', (tester) async {
      final app = state([_account('a', 'o1', one, auth)]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
      });
      await tester.pumpWidget(host(app, OrgList(model: m)));
      await tester.pump();
      await tester.tap(find.text('Beta'));
      answer.complete(OrgSwitchFailure.sso);
      await tester.pumpAndSettle();
      expect(find.text('Beta requires single sign-on. Please sign in with the browser'), findsOneWidget);
      await tester.tap(find.text('Sign in with browser'));
      await tester.pumpAndSettle();
      expect(browsed, [one]);
      // Cancelled in the browser: the offer stays, without an error.
      expect(find.text('Sign in with browser'), findsOneWidget);
      app.dispose();
    });

    testWidgets('a sign-in that cannot switch offers the browser for that organization', (tester) async {
      final app = state([_account('a', 'o1', one, auth)]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
      });
      await tester.pumpWidget(host(app, OrgList(model: m)));
      await tester.pump();
      await tester.tap(find.text('Beta'));
      answer.complete(OrgSwitchFailure.browser);
      await tester.pumpAndSettle();
      expect(find.text('Sign in to Beta with the browser'), findsOneWidget);
      await tester.tap(find.text('Sign in to Beta with the browser'));
      await tester.pumpAndSettle();
      expect(browsed, [one]);
      app.dispose();
    });

    testWidgets('Settings: sign-out on signed-in rows only', (tester) async {
      final a = _account('a', 'o1', one, auth);
      final app = state([a]);
      final m = model({
        one: const [Org(id: 'o1', name: 'Acme'), Org(id: 'o2', name: 'Beta')],
      });
      final out = <String>[];
      await tester.pumpWidget(host(app, OrgList(model: m, manage: true, onSignOut: (a) async => out.add(a.id))));
      await tester.pump();
      expect(find.byTooltip(l.signOut), findsOneWidget);
      expect(find.descendant(of: row('Acme'), matching: find.byTooltip(l.signOut)), findsOneWidget);
      await tester.tap(find.byTooltip(l.signOut));
      expect(out, ['a']);
      app.dispose();
    });
  });
}
