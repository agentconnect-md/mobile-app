import 'dart:async';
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
import 'package:agentconnect/features/settings/settings_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Notifications follow the system's permission alone (owner decision
/// 2026-12-04): asked once after sign-in, push registered while allowed and
/// removed once it is taken back. Tokens here are fake.
class _Server {
  late HttpServer server;
  final seen = <String>[];
  final putBodies = <Map<String, dynamic>>[];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final route = '${req.method} ${req.uri.path}';
      final res = req.response..headers.contentType = ContentType.json;
      if (req.uri.path.contains('/me/push-devices/')) {
        seen.add('${req.method} push-device');
        if (req.method == 'PUT') {
          putBodies.add(jsonDecode(text) as Map<String, dynamic>);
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
  Completer<String>? statusAnswer;
  final pushState = <bool>[];
  AppState? app;

  setUp(() async {
    server = _Server();
    await server.start();
    status = 'undetermined';
    answer = 'granted';
    prompts = 0;
    statusAnswer = null;
    pushState.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      switch (c.method) {
        case 'notifyStatus':
          if (statusAnswer != null) return statusAnswer!.future;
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

  test('a system slow to answer: launch goes on as never asked, and takes the answer once it comes', () async {
    SharedPreferences.setMockInitialValues({});
    final wait = AppState.notificationStatusWait;
    AppState.notificationStatusWait = const Duration(milliseconds: 50);
    addTearDown(() => AppState.notificationStatusWait = wait);
    final answer = statusAnswer = Completer<String>();
    final s = app = AppState(
        secrets: await signedIn(), build: const BuildConfig(env: AppEnv.placeholder), deviceInfo: () async => _phone);
    final init = s.init();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    // Ready (no white screen), nothing registered or withdrawn yet.
    expect(s.ready, isTrue);
    expect(s.notificationStatus, 'undetermined');
    expect(server.seen, isEmpty);

    status = 'granted';
    statusAnswer = null;
    answer.complete('granted');
    await init;
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(s.notificationsAllowed, isTrue);
    expect(prompts, 0);
    expect(server.seen, ['PUT push-device']);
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

  test('a kind switched in Settings: kept for the device and sent to every account the server pushes for', () async {
    SharedPreferences.setMockInitialValues({});
    status = 'granted';
    final secrets = await signedIn();
    final s = await start(secrets);
    expect(server.putBodies.single['events'], {'replies': true, 'approvals': true, 'allApprovals': false, 'requests': true});

    await s.setPushEvents(const PushEvents(replies: false, allApprovals: true));
    expect(server.seen, ['PUT push-device', 'PUT push-device']);
    expect(server.putBodies.last['events'], {'replies': false, 'approvals': true, 'allApprovals': true, 'requests': true});
    expect(server.putBodies.last['token'], 'tok');

    // The same again asks nothing.
    await s.setPushEvents(const PushEvents(replies: false, allApprovals: true));
    expect(server.seen, hasLength(2));

    // The next launch starts from it.
    app!.dispose();
    app = null;
    final again = await start(secrets);
    expect(again.pushEvents, const PushEvents(replies: false, allApprovals: true));
    expect(server.putBodies.last['events'], {'replies': false, 'approvals': true, 'allApprovals': true, 'requests': true});
  });

  test('Requests switched off: the on-account is told with events.requests false', () async {
    SharedPreferences.setMockInitialValues({});
    status = 'granted';
    final s = await start(await signedIn());
    await s.setPushEvents(s.pushEvents.copyWith(requests: false));
    expect(server.seen, ['PUT push-device', 'PUT push-device']);
    expect(server.putBodies.last['events'], {'replies': true, 'approvals': true, 'allApprovals': false, 'requests': false});
  });

  test('a kind switched while notifications are blocked: kept, nothing sent', () async {
    SharedPreferences.setMockInitialValues({});
    status = 'denied';
    final s = await start(await signedIn());
    await s.setPushEvents(const PushEvents(approvals: false));
    expect(server.seen, isEmpty);
    expect(s.pushEvents.approvals, isFalse);
  });

  group('Settings > Notifications switches', () {
    Future<AppState> show(WidgetTester tester, {required bool push}) async {
      final s = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder))..pushSupported = push;
      await tester.pumpWidget(AppScope(
        state: s,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: NotificationKinds()),
        ),
      ));
      return s;
    }

    Switch switchOf(WidgetTester tester, String title) => tester.widget<Switch>(
        find.descendant(of: find.ancestor(of: find.text(title), matching: find.byType(Row)).first, matching: find.byType(Switch)));

    testWidgets('every approval is greyed out while approvals are off', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final s = await show(tester, push: true);
      expect(find.text('Replies'), findsOneWidget);
      expect(find.text('By default only the person an approval is routed to is notified.'), findsOneWidget);
      expect(switchOf(tester, 'Replies').value, isTrue);
      expect(switchOf(tester, 'Every approval I can answer').value, isFalse);
      expect(switchOf(tester, 'Every approval I can answer').onChanged, isNotNull);

      await tester.tap(find.text('Every approval I can answer'));
      await tester.pump();
      expect(s.pushEvents.allApprovals, isTrue);

      await tester.tap(find.text('Approvals and changes'));
      await tester.pump();
      expect(s.pushEvents.approvals, isFalse);
      expect(switchOf(tester, 'Every approval I can answer').onChanged, isNull);
      expect(switchOf(tester, 'Every approval I can answer').value, isFalse);

      await tester.tap(find.text('Replies'));
      await tester.pump();
      expect(s.pushEvents, const PushEvents(replies: false, approvals: false, allApprovals: true));
      expect((await SharedPreferences.getInstance()).getString('push.events.v1'), isNotNull);
    });

    testWidgets('without server push (the Mac) only the kinds the app posts itself', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await show(tester, push: false);
      expect(find.text('Replies'), findsOneWidget);
      expect(find.text('Approvals and changes'), findsOneWidget);
      expect(find.text('Every approval I can answer'), findsNothing);
      expect(find.text('Requests'), findsNothing);
    });

    testWidgets('Requests: on by default where server push is, and toggles', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final s = await show(tester, push: true);
      expect(find.text('Access requests agents send you'), findsOneWidget);
      expect(switchOf(tester, 'Requests').value, isTrue);
      await tester.tap(find.text('Requests'));
      await tester.pump();
      expect(s.pushEvents.requests, isFalse);
      expect(switchOf(tester, 'Requests').value, isFalse);
      // Independent of approvals.
      await tester.tap(find.text('Approvals and changes'));
      await tester.pump();
      expect(switchOf(tester, 'Requests').onChanged, isNotNull);
    });
  });
}
