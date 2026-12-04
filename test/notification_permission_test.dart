import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/account_store.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/device.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/push/push.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notifications follow the system's permission alone (owner decision
/// 2026-12-04): asked once after sign-in, push registered while allowed and
/// removed once it is taken back. Tokens here are fake.
class _Server {
  late HttpServer server;
  final seen = <String>[];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      await utf8.decoder.bind(req).join();
      final route = '${req.method} ${req.uri.path}';
      final res = req.response..headers.contentType = ContentType.json;
      if (req.uri.path.contains('/me/push-devices/')) {
        seen.add('${req.method} push-device');
        if (req.method == 'PUT') {
          res.write(jsonEncode({'delivery': 'on'}));
        } else {
          res.statusCode = 204;
        }
      } else {
        // Everything else answers as an older server does.
        res.statusCode = route.startsWith('GET /v1/orgs/') ? 200 : 404;
        res.write(route.startsWith('GET /v1/orgs/') ? '[]' : jsonEncode({'statusCode': 404, 'message': 'no'}));
      }
      await res.close();
    });
  }

  String get base => 'http://${server.address.host}:${server.port}/v1';
}

final _phone = DeviceInfo(name: 'iPhone', platform: 'ios', model: 'iPhone', osVersion: '26', appVersion: '1.0.0');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? overrides;
  setUpAll(() {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = overrides);

  const channel = MethodChannel('agentconnect/native');
  late _Server server;
  late String status;
  late String answer;
  late int prompts;
  final pushState = <bool>[];
  AppState? app;

  setUp(() async {
    server = _Server();
    await server.start();
    status = 'undetermined';
    answer = 'granted';
    prompts = 0;
    pushState.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      switch (c.method) {
        case 'notifyStatus':
          return status;
        case 'notifyRequest':
          if (status == 'undetermined') {
            prompts++;
            status = answer;
          }
          return status == 'granted';
        case 'pushSupported':
          return true;
        case 'pushToken':
          return {'provider': 'apns', 'platform': 'ios', 'appId': 'md.agentconnect.app', 'token': 'tok'};
        case 'pushState':
          pushState.add((c.arguments as Map)['enabled'] as bool);
          return null;
      }
      return null;
    });
  });

  tearDown(() async {
    app?.dispose();
    app = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await server.server.close(force: true);
  });

  Account account() => Account(
        id: 'a',
        apiBase: server.base,
        auth: AuthInfo(issuer: server.base, tokenEndpoint: '${server.base}/token', clientId: 'c'),
        orgId: 'o1',
        orgName: 'Acme',
        userId: 'u1',
        userName: 'Pat',
      );

  Future<MemoryStore> signedIn({PushRecord? record}) async {
    final secrets = MemoryStore();
    final a = account();
    await AccountStore(secrets).save([a]);
    await TokenStore(secrets).write(
        a.id,
        TokenSet(
          accessToken: 'at-a',
          refreshToken: 'rt-a',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          scope: 'mcp:read mcp:write',
        ));
    if (record != null) await secrets.write('push.device.v1.a', record.encode());
    return secrets;
  }

  Future<AppState> start(MemoryStore secrets) async {
    final s = app = AppState(secrets: secrets, build: const BuildConfig(env: AppEnv.placeholder), deviceInfo: () async => _phone);
    await s.init();
    // The prompt and the registrations it starts are not waited on by init.
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    return s;
  }

  test('signed in and never asked: asked once at launch; allowed registers push', () async {
    SharedPreferences.setMockInitialValues({'flutter.approvalAlerts': false});
    final s = await start(await signedIn());
    expect(prompts, 1);
    expect(s.notificationsAllowed, isTrue);
    expect(server.seen, ['PUT push-device']);
    expect(pushState.last, isTrue);
    // The old switch is gone, and its "off" no longer counts.
    expect((await SharedPreferences.getInstance()).containsKey('approvalAlerts'), isFalse);

    // Coming to the front again asks nothing more.
    s.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(prompts, 1);
    expect(server.seen, ['PUT push-device']);
  });

  test('a denial is final: never asked again, nothing registered', () async {
    SharedPreferences.setMockInitialValues({});
    answer = 'denied';
    final s = await start(await signedIn());
    expect(prompts, 1);
    expect(s.notificationsAllowed, isFalse);
    expect(server.seen, isEmpty);

    app!.dispose();
    app = null;
    final again = await start(await signedIn());
    expect(prompts, 1);
    expect(again.notificationStatus, 'denied');
    expect(server.seen, isEmpty);
  });

  test('nobody signed in: no prompt', () async {
    SharedPreferences.setMockInitialValues({});
    await start(MemoryStore());
    expect(prompts, 0);
  });

  test('taken back in the system settings: found on coming to the front, the registration is deleted', () async {
    SharedPreferences.setMockInitialValues({});
    status = 'granted';
    final s = await start(await signedIn());
    expect(prompts, 0);
    expect(server.seen, ['PUT push-device']);

    status = 'denied';
    s.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(s.notificationsAllowed, isFalse);
    expect(server.seen, ['PUT push-device', 'DELETE push-device']);
    expect(pushState.last, isFalse);

    // Allowed again: registered again.
    status = 'granted';
    s.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.seen, ['PUT push-device', 'DELETE push-device', 'PUT push-device']);
  });

  test('taken back while the app was closed: the registration is deleted at launch, once', () async {
    SharedPreferences.setMockInitialValues({});
    status = 'denied';
    final secrets = await signedIn(record: const PushRecord(installationId: 'inst-1', delivery: PushDelivery.on));
    await start(secrets);
    expect(prompts, 0);
    expect(server.seen, ['DELETE push-device']);

    app!.dispose();
    app = null;
    await start(secrets);
    expect(server.seen, ['DELETE push-device']);
  });
}
