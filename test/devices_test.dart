import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/web_host_native.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/account_store.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/device.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_web_fakes.dart';

/// One request as the fake Control Plane saw it. Tokens here are fake.
typedef Seen = ({String method, String path, String? bearer, String body});

/// A Control Plane on loopback: the API under `/v1` and the OAuth endpoints
/// at the root. Anything not scripted answers 404, as an older server does.
class _Server {
  late HttpServer server;
  final seen = <Seen>[];

  /// "METHOD /path" → status (and optional JSON body).
  final status = <String, int>{};
  final bodies = <String, Object?>{};

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      final route = '${req.method} ${req.uri.path}';
      seen.add((
        method: req.method,
        path: req.uri.path,
        bearer: auth?.startsWith('Bearer ') == true ? auth!.substring(7) : null,
        body: text,
      ));
      final res = req.response..headers.contentType = ContentType.json;
      res.statusCode = status[route] ?? 404;
      final body = bodies[route];
      if (body != null) {
        res.write(jsonEncode(body));
      } else if (res.statusCode >= 400) {
        res.write(jsonEncode({'statusCode': res.statusCode, 'message': 'no'}));
      }
      await res.close();
    });
  }

  String get origin => 'http://${server.address.host}:${server.port}';
  String get base => '$origin/v1';

  AuthInfo auth({bool revocation = true}) => AuthInfo(
        issuer: origin,
        tokenEndpoint: '$origin/oauth/token',
        clientId: 'client-fake',
        revocationEndpoint: revocation ? '$origin/oauth/revoke' : null,
      );

  List<Seen> to(String method, String path) => seen.where((r) => r.method == method && r.path == path).toList();

  /// The device and OAuth calls in the order they arrived.
  List<String> get deviceCalls => [
        for (final r in seen)
          if (r.path.startsWith('/oauth/') || r.path.startsWith('/v1/me/devices')) '${r.method} ${r.path}',
      ];
}

Account _account(String id, String org, String base, AuthInfo auth) => Account(
      id: id,
      apiBase: base,
      auth: auth,
      orgId: org,
      orgName: 'Org $org',
      userId: 'u1',
      userName: 'Pat',
    );

TokenSet _tokens(String name, {bool expired = false}) => TokenSet(
      accessToken: 'at-$name',
      refreshToken: 'rt-$name',
      expiresAt: expired ? DateTime(2020) : DateTime.now().add(const Duration(hours: 1)),
      scope: 'mcp:read mcp:write',
    );

final _phone = DeviceInfo(name: 'Pixel 8', platform: 'android', model: 'Pixel 8', osVersion: '15', appVersion: '1.2.3');

class _FixedTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'at-fixed';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The test binding answers every HttpClient request with 400; these talk to a real loopback server.
  HttpOverrides? overrides;
  setUpAll(() {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = overrides);
  late _Server server;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    await server.start();
  });
  tearDown(() => server.server.close(force: true));

  group('installation ids', () {
    test('one per server, kept until deleted', () async {
      final ids = InstallationIds(MemoryStore());
      final a = await ids.ensure('https://api.example.test/v1');
      expect(await ids.ensure('https://api.example.test/v1'), a);
      expect(await ids.ensure('https://other.example.test/v1'), isNot(a));
      final b = await ids.renew('https://api.example.test/v1');
      expect(b, isNot(a));
      expect(await ids.read('https://api.example.test/v1'), b);
      await ids.delete('https://api.example.test/v1');
      expect(await ids.read('https://api.example.test/v1'), isNull);
      expect(await ids.read('https://other.example.test/v1'), isNotNull);
    });

    test('fields are trimmed and never cut through a surrogate pair', () {
      expect(capField('  ', 10), isNull);
      expect(capField(' Pixel 8 ', 64), 'Pixel 8');
      // 63 units, then a 2-unit emoji: cutting at 64 would split it.
      expect(capField('${'a' * 63}😀b', 64), 'a' * 63);
    });
  });

  group('device name', () {
    test('the plugin\'s model name when it knows the hardware', () {
      expect(appleModelName(modelName: 'iPhone 17e', identifier: 'iPhone18,5', family: 'iPhone'), 'iPhone 17e');
      expect(appleModelName(modelName: 'MacBook Air (M4, 2025)', identifier: 'Mac16,12', family: 'Mac'),
          'MacBook Air (M4, 2025)');
    });

    test('hardware newer than the plugin: ours, else the family and identifier, never "Unknown device"', () {
      // device_info_plus 12.4 on an iPhone 18 Pro (and its simulator, whose identifier is the simulated model's).
      expect(appleModelName(modelName: 'Unknown device', identifier: 'iPhone19,2', family: 'iPhone'), 'iPhone 18 Pro');
      expect(appleModelName(modelName: 'Unknown device', identifier: 'iPhone19,3', family: 'iPhone'),
          'iPhone 18 Pro Max');
      expect(appleModelName(modelName: 'Unknown device', identifier: 'iPhone20,1', family: 'iPhone'),
          'iPhone (iPhone20,1)');
      expect(appleModelName(modelName: 'Unknown device', identifier: 'iPad18,1', family: 'iPad'), 'iPad (iPad18,1)');
      expect(appleModelName(modelName: 'Unknown Model', identifier: 'Mac17,3', family: 'Mac'), 'Mac (Mac17,3)');
      expect(appleModelName(modelName: '', identifier: 'iPhone20,1', family: 'iPhone'), 'iPhone (iPhone20,1)');
      // Nothing to tell it by.
      expect(appleModelName(modelName: 'Unknown device', identifier: '', family: 'iPhone'), 'iPhone');
      expect(appleModelName(modelName: 'Unknown device', identifier: 'arm64', family: 'iPhone'), 'iPhone');
      expect(appleModelName(), 'Apple device');
    });
  });

  group('bound organization', () {
    late ApiClient c;
    setUp(() {
      c = ApiClient(server.base, _FixedTokens());
      server.status['GET /v1/orgs'] = 200;
      server.bodies['GET /v1/orgs'] = [
        {'id': 'o1', 'name': 'Acme'},
        {'id': 'o2', 'name': 'Beta'},
      ];
      server.status['GET /v1/orgs/o2/agents'] = 200;
      server.bodies['GET /v1/orgs/o2/agents'] = [];
    });
    tearDown(() => c.close());

    TokenSet withOrg(String? id, String? name) => TokenSet(
          accessToken: 'at-fixed',
          refreshToken: null,
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          scope: 'mcp:read',
          orgId: id,
          orgName: name,
        );

    test('org_id and org_name from the token response: no probing', () async {
      final o = await boundOrg(c, withOrg('o1', 'Acme Inc'));
      expect((o!.id, o.name), ('o1', 'Acme Inc'));
      expect(server.seen, isEmpty);
    });

    test('org_id without a name: the name from /orgs, still no probing', () async {
      final o = await boundOrg(c, withOrg('o1', null));
      expect((o!.id, o.name), ('o1', 'Acme'));
      expect(server.seen.map((r) => r.path), ['/v1/orgs']);
    });

    test('an older server: probes each organization as before', () async {
      final o = await boundOrg(c, withOrg(null, null));
      expect(o!.id, 'o2');
      expect(server.seen.map((r) => r.path), ['/v1/orgs', '/v1/orgs/o1/agents', '/v1/orgs/o2/agents']);
    });
  });

  group('device sign-out', () {
    late MemoryStore secrets;
    late TokenStore store;
    late Devices devices;
    setUp(() {
      secrets = MemoryStore();
      store = TokenStore(secrets);
      devices = Devices(secrets: secrets, describe: () async => _phone);
    });

    Future<OAuthSession> session(Account a, String name) async {
      final t = _tokens(name);
      await store.write(a.id, t);
      return OAuthSession(accountId: a.id, info: a.auth, tokens: t, store: store, persisted: true);
    }

    test('the last organization on a server: DELETE /me/devices/current, then local only', () async {
      server.status['DELETE /v1/me/devices/current'] = 204;
      final a = _account('a', 'o1', server.base, server.auth());
      await devices.ids.ensure(a.apiBase);
      await devices.signOut(a, await session(a, 'a'), last: true);
      expect(server.deviceCalls, ['DELETE /v1/me/devices/current']);
      expect(server.to('DELETE', '/v1/me/devices/current').single.bearer, 'at-a');
      expect(await store.read('a'), isNull);
      expect(await devices.ids.read(a.apiBase), isNull);
    });

    test('an older server (404): the grant is revoked instead, and the sign-out completes', () async {
      server.status['POST /oauth/revoke'] = 200;
      final a = _account('a', 'o1', server.base, server.auth());
      await devices.ids.ensure(a.apiBase);
      await devices.signOut(a, await session(a, 'a'), last: true);
      expect(server.deviceCalls, ['DELETE /v1/me/devices/current', 'POST /oauth/revoke']);
      final form = Uri.splitQueryString(server.to('POST', '/oauth/revoke').single.body);
      expect(form, {'token': 'rt-a', 'token_type_hint': 'refresh_token', 'client_id': 'client-fake'});
      expect(await store.read('a'), isNull);
      expect(await devices.ids.read(a.apiBase), isNull);
    });

    test('one of several organizations: only its grant is revoked; the installation id stays', () async {
      server.status['POST /oauth/revoke'] = 200;
      final a = _account('a', 'o1', server.base, server.auth());
      final id = await devices.ids.ensure(a.apiBase);
      await devices.signOut(a, await session(a, 'a'), last: false);
      expect(server.deviceCalls, ['POST /oauth/revoke']);
      expect(await store.read('a'), isNull);
      expect(await devices.ids.read(a.apiBase), id);
    });

    test('a server that cannot be reached does not stop the sign-out', () async {
      final down = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final origin = 'http://${down.address.host}:${down.port}';
      await down.close(force: true);
      final a = _account(
        'a',
        'o1',
        '$origin/v1',
        AuthInfo(
            issuer: origin,
            tokenEndpoint: '$origin/oauth/token',
            clientId: 'client-fake',
            revocationEndpoint: '$origin/oauth/revoke'),
      );
      await devices.ids.ensure(a.apiBase);
      await devices.signOut(a, await session(a, 'a'), last: true);
      expect(await store.read('a'), isNull);
      expect(await devices.ids.read(a.apiBase), isNull);
    });
  });

  group('check-in', () {
    test('PUTs the app and OS version per live account; 404 is ignored; repeated calls are spaced', () async {
      var now = DateTime(2026, 12, 3, 9);
      final devices = Devices(secrets: MemoryStore(), describe: () async => _phone, now: () => now);
      final store = TokenStore(MemoryStore());
      final a = _account('a', 'o1', server.base, server.auth());
      final b = _account('b', 'o2', server.base, server.auth());
      final sessions = {
        'a': OAuthSession(accountId: 'a', info: a.auth, tokens: _tokens('a'), store: store),
        'b': OAuthSession(accountId: 'b', info: b.auth, tokens: _tokens('b'), store: store)..ended = true,
      };
      await devices.checkIn([a, b], (id) => sessions[id]);
      final put = server.to('PUT', '/v1/me/devices/current').single;
      expect(put.bearer, 'at-a');
      expect(jsonDecode(put.body), {'appVersion': '1.2.3', 'osVersion': '15'});
      expect(sessions['a']!.ended, isFalse);

      now = now.add(const Duration(hours: 1));
      await devices.checkIn([a, b], (id) => sessions[id]);
      expect(server.to('PUT', '/v1/me/devices/current'), hasLength(1));
      now = now.add(Devices.checkInEvery);
      await devices.checkIn([a, b], (id) => sessions[id]);
      expect(server.to('PUT', '/v1/me/devices/current'), hasLength(2));
    });
  });

  group('app state', () {
    late MemoryStore secrets;
    late AppState app;

    Future<AppState> start(List<(Account, TokenSet)> signedIn) async {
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
      );
      await app.init();
      await app.deviceCheckIn;
      return app;
    }

    tearDown(() => app.dispose());

    test('checks in at start; an ended sign-in of another account leaves the open one alone', () async {
      // b's access token expired and its refresh token was revoked on the server.
      server.status['POST /oauth/token'] = 400;
      server.bodies['POST /oauth/token'] = {'error': 'invalid_grant'};
      final a = _account('a', 'o1', server.base, server.auth());
      final b = _account('b', 'o2', server.base, server.auth());
      final cleared = <Object?>[];
      const channel = MethodChannel('agentconnect/native');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'notifyClearOrg') cleared.add(c.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await start([(a, _tokens('a')), (b, _tokens('b', expired: true))]);
      // b's delivered notifications go with its sign-in, a's stay.
      expect(cleared, ['o2']);

      // An older server: the PUT answers 404, which changes nothing.
      expect(server.to('PUT', '/v1/me/devices/current').map((r) => r.bearer), ['at-a']);
      expect(server.to('POST', '/oauth/token'), hasLength(1));
      expect(app.current!.id, 'a');
      expect(app.signInEnded, isFalse);

      // Opening b shows its "You were signed out" screen.
      await app.select(b);
      expect(app.signInEnded, isTrue);
      await app.select(a);
      expect(app.signInEnded, isFalse);
    });

    test('signing out of one organization revokes its grant; the last one signs the device out', () async {
      server.status['POST /oauth/revoke'] = 200;
      server.status['DELETE /v1/me/devices/current'] = 204;
      final a = _account('a', 'o1', server.base, server.auth());
      final b = _account('b', 'o2', server.base, server.auth());
      await start([(a, _tokens('a')), (b, _tokens('b'))]);
      final id = await app.devices.ids.ensure(server.base);
      final host = FakeHostDriver();
      final realHost = ArtifactHostDriver.instance;
      ArtifactHostDriver.instance = host;
      addTearDown(() => ArtifactHostDriver.instance = realHost);

      await app.signOut(a);
      expect(host.cleared, 0);
      expect(server.deviceCalls.where((c) => !c.startsWith('PUT')), ['POST /oauth/revoke']);
      expect(await TokenStore(secrets).read('a'), isNull);
      expect(await app.devices.ids.read(server.base), id);
      expect(app.current!.id, 'b');

      await app.signOut(b);
      expect(server.deviceCalls.where((c) => !c.startsWith('PUT')),
          ['POST /oauth/revoke', 'DELETE /v1/me/devices/current']);
      expect(server.to('DELETE', '/v1/me/devices/current').single.bearer, 'at-b');
      expect(await TokenStore(secrets).read('b'), isNull);
      expect(await app.devices.ids.read(server.base), isNull);
      expect(app.accounts, isEmpty);
      expect(app.signedIn, isFalse);
      // What artifact pages stored in the web view goes with the last account.
      expect(host.cleared, 1);
    });

    test('the last organization on one server is not the last of the app', () async {
      server.status['POST /oauth/revoke'] = 200;
      server.status['DELETE /v1/me/devices/current'] = 204;
      final a = _account('a', 'o1', server.base, server.auth());
      final other = _account('x', 'o9', 'https://other.example.test/v1', server.auth());
      await start([(a, _tokens('a')), (other, _tokens('x'))]);
      await app.devices.ids.ensure(server.base);
      await app.devices.ids.ensure(other.apiBase);

      await app.signOut(a);
      expect(server.to('DELETE', '/v1/me/devices/current').single.bearer, 'at-a');
      expect(server.to('POST', '/oauth/revoke'), isEmpty);
      expect(await app.devices.ids.read(server.base), isNull);
      expect(await app.devices.ids.read(other.apiBase), isNotNull);
      expect(app.current!.id, 'x');
    });
  });
}
