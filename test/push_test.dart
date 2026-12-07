import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/desktop/attention.dart';
import 'package:agentconnect/core/desktop/presence.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/push/fallback.dart';
import 'package:agentconnect/core/push/push.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

const _device = PushDevice(
  provider: 'fcm',
  platform: 'android',
  appId: 'md.agentconnect.app',
  token: 'fcm-token-1',
  appVersion: '1.0.0',
);

/// A Control Plane with the push routes of the design (§4.1), recording each
/// request. Answers are set per org.
class _Server {
  late HttpServer server;
  final requests = <({String method, String path, Map<String, dynamic>? body})>[];

  /// orgId → status of PUT (200 answers `{delivery}` from [delivery]).
  final putStatus = <String, int>{};
  final delivery = <String, String>{};
  final deleteStatus = <String, int>{};
  final attention = <String, Object?>{};

  /// When set, a PUT is answered only once this completes.
  Completer<void>? putGate;

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty ? null : jsonDecode(text) as Map<String, dynamic>;
      requests.add((method: req.method, path: req.uri.path, body: body));
      final segs = req.uri.pathSegments;
      final org = segs.length > 2 ? segs[2] : '';
      final res = req.response..headers.contentType = ContentType.json;
      if (segs.contains('push-devices') && req.method == 'PUT') {
        await putGate?.future;
        res.statusCode = putStatus[org] ?? 200;
        if (res.statusCode == 200) {
          res.write(jsonEncode({
            'installationId': segs.last,
            'delivery': delivery[org] ?? 'on',
            'events': {'replies': true, 'approvals': true, 'allApprovals': false, 'requests': true},
          }));
        } else {
          res.write(jsonEncode({'statusCode': res.statusCode, 'message': 'no'}));
        }
      } else if (segs.contains('push-devices') && req.method == 'DELETE') {
        res.statusCode = deleteStatus[org] ?? 204;
      } else if (segs.last == 'attention') {
        final a = attention[org];
        if (a is int) {
          res.statusCode = a;
        } else {
          res.write(jsonEncode(a));
        }
      } else {
        res.statusCode = 404;
      }
      await res.close();
    });
  }

  String get base => 'http://${server.address.host}:${server.port}/v1';
}

Account _account(String id, String org, String base) => Account(
      id: id,
      apiBase: base,
      auth: const AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
      orgId: org,
      orgName: org,
      userId: 'u-$id',
      userName: 'Me',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('wire format', () {
    test('a native answer becomes the PUT body of the design', () {
      final d = PushDevice.from({
        'provider': 'fcm',
        'platform': 'android',
        'appId': 'md.agentconnect.app',
        'token': 'abc',
        'appVersion': '1.2.3',
      })!;
      expect(d.body(), {
        'provider': 'fcm',
        'platform': 'android',
        'appId': 'md.agentconnect.app',
        'token': 'abc',
        'appVersion': '1.2.3',
      });
      // APNs (ios/Runner/Push.swift answers this shape): the environment goes along.
      expect(
          PushDevice.from({
            'provider': 'apns',
            'platform': 'ios',
            'appId': 'md.agentconnect.app',
            'token': '0a1b2c',
            'appVersion': '1.2.3',
            'apnsEnvironment': 'sandbox',
          })!
              .body(),
          {
            'provider': 'apns',
            'platform': 'ios',
            'appId': 'md.agentconnect.app',
            'apnsEnvironment': 'sandbox',
            'token': '0a1b2c',
            'appVersion': '1.2.3',
          });
      expect(PushDevice.from(null), isNull);
      expect(PushDevice.from({'provider': 'fcm', 'platform': 'android', 'appId': 'x', 'token': ' '}), isNull);
    });

    test('the device\'s preferences go along as events; defaults when never chosen', () {
      const e = PushEvents(replies: false, approvals: true, allApprovals: true, requests: false);
      expect(_device.body(events: e)['events'],
          {'replies': false, 'approvals': true, 'allApprovals': true, 'requests': false});
      expect(_device.body().containsKey('events'), isFalse);
      expect(PushEvents.fromJson(null), const PushEvents());
      expect(const PushEvents().toJson(), {'replies': true, 'approvals': true, 'allApprovals': false, 'requests': true});
      expect(PushEvents.fromJson({'replies': false, 'approvals': 'x'}), const PushEvents(replies: false));
      // A choice stored before Requests existed keeps it on.
      expect(PushEvents.fromJson({'replies': true, 'approvals': true, 'allApprovals': false}).requests, isTrue);
      expect(PushEvents.fromJson(e.toJson()), e);
      expect(e == e.copyWith(requests: true), isFalse);
    });

    test('delivery: on (or the mode name direct) pushes; anything else does not', () {
      expect(deliveryOf({'delivery': 'on'}), PushDelivery.on);
      expect(deliveryOf({'delivery': 'direct'}), PushDelivery.on);
      expect(deliveryOf({'delivery': 'off', 'reason': 'not_configured'}), PushDelivery.off);
      expect(deliveryOf({}), PushDelivery.off);
      expect(deliveryOf(null), PushDelivery.off);
    });

    test('a refusal turns push off; a network error or 5xx keeps the last answer', () {
      expect(deliveryAfterError(ApiException(404), PushDelivery.on), PushDelivery.off);
      expect(deliveryAfterError(ApiException(400), PushDelivery.on), PushDelivery.off);
      expect(deliveryAfterError(ApiException(403), PushDelivery.unknown), PushDelivery.off);
      expect(deliveryAfterError(ApiException(503), PushDelivery.on), PushDelivery.on);
      expect(deliveryAfterError(ApiException(401), PushDelivery.on), PushDelivery.on);
      expect(deliveryAfterError(NetworkException(), PushDelivery.on), PushDelivery.on);
      expect(deliveryAfterError(NetworkException(), PushDelivery.unknown), PushDelivery.unknown);
    });

    test('installation ids are version 4 UUIDs, and a record survives a round trip', () {
      final id = newInstallationId(Random(1));
      expect(id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(newInstallationId(), isNot(newInstallationId()));
      final r = PushRecord(installationId: id, delivery: PushDelivery.on, pendingDelete: true);
      final back = PushRecord.decode(r.encode())!;
      expect((back.installationId, back.delivery, back.pendingDelete), (id, PushDelivery.on, true));
      expect(PushRecord.decode('not json'), isNull);
      expect(PushRecord.decode(null), isNull);
    });

    test('a conversation tag is conv:<id>, plus the short form when APNs would cut it', () {
      expect(conversationTags('8b1e'), ['conv:8b1e']);
      final long = 'x' * 80;
      final tags = conversationTags(long);
      expect(tags.first, 'conv:$long');
      expect(tags.last, startsWith('conv~'));
      expect(tags.last.length, 5 + 22);
      // The same id, the same short form (the server computes it the same way).
      expect(conversationTags(long).last, tags.last);
    });

    test('attention: the counts, and the badge as sent or as their sum', () {
      final a = Attention.fromJson({'unreadMyChats': 2, 'pendingApprovals': 1, 'pendingConfirmations': 0, 'badge': 3});
      expect((a.unreadMyChats, a.pendingApprovals, a.badge), (2, 1, 3));
      expect(Attention.fromJson({'unreadMyChats': 2, 'pendingApprovals': 1}).badge, 3);
      expect(Attention.fromJson({'badge': -1}).badge, 0);
    });

    test('one badge for the device: the accounts summed', () {
      expect(combinedBadge({'a': 2, 'b': 3}), 5);
      // The open account's server did not answer: its live lists count.
      expect(combinedBadge({'a': null, 'b': 3}, current: 'a', local: 4), 7);
      // Another account that did not answer counts nothing.
      expect(combinedBadge({'a': 1, 'b': null}, current: 'a', local: 4), 1);
      // Nobody answered: keep the app's own count.
      expect(combinedBadge({'a': null}, current: 'a', local: 4), isNull);
      expect(combinedBadge({}), isNull);
    });

    test('the counts handed to iOS are by organization, answered ones only', () {
      final a = _account('a', 'org-a', 'https://one.example/v1');
      final b = _account('b', 'org-b', 'https://two.example/v1');
      final c = _account('c', 'org-c', 'https://two.example/v1');
      expect(badgesByOrg([a, b, c], {'a': 2, 'b': null, 'c': 0}), {'org-a': 2, 'org-c': 0});
      expect(badgesByOrg([a], {}), isEmpty);
    });
  });

  group('a tapped push', () {
    test('opens its conversation in its organization', () {
      final t = OpenTarget.from({
        'push': {
          'v': '1',
          'kind': 'approval',
          'orgId': 'org-2',
          'target': '{"kind":"conversation","id":"s-9"}',
        }
      })!;
      expect((t.kind, t.id, t.orgId), ('conversation', 's-9', 'org-2'));
    });

    test('a confirm opens its conversation as an approval does', () {
      final t = OpenTarget.from({
        'push': {'v': '1', 'kind': 'confirm', 'orgId': 'org-2', 'target': '{"kind":"conversation","id":"s-7"}'}
      })!;
      expect((t.kind, t.id, t.orgId), ('conversation', 's-7', 'org-2'));
    });

    test('a request opens that capability request in its organization (FCM data and APNs `ac`)', () {
      final fcm = OpenTarget.from({
        'push': {'v': '1', 'kind': 'request', 'orgId': 'org-2', 'target': '{"kind":"capabilityRequest","id":"r-1"}'}
      })!;
      expect((fcm.kind, fcm.id, fcm.orgId), ('capabilityRequest', 'r-1', 'org-2'));
      final apns = OpenTarget.from({
        'push': {
          'v': 1,
          'kind': 'request',
          'orgId': 'org-3',
          'target': {'kind': 'capabilityRequest', 'id': 'r-2'},
        }
      })!;
      expect((apns.kind, apns.id, apns.orgId), ('capabilityRequest', 'r-2', 'org-3'));
    });

    test('a request\'s identifier is req:<id>, apart from the conversation tags', () {
      expect(requestTag('r-1'), 'req:r-1');
      expect(conversationTags('r-1'), isNot(contains(requestTag('r-1'))));
    });

    test('an APNs push: the `ac` object as sent, target as an object and v a number', () {
      final t = OpenTarget.from({
        'push': {
          'v': 1,
          'kind': 'reply',
          'orgId': 'org-3',
          'target': {'kind': 'conversation', 'id': 's-4'},
        }
      })!;
      expect((t.kind, t.id, t.orgId), ('conversation', 's-4', 'org-3'));
    });

    test('reads the target as separate fields or a session id too', () {
      final a = OpenTarget.fromPush({'orgId': 'o', 'targetKind': 'conversation', 'targetId': 's'})!;
      expect((a.kind, a.id, a.orgId), ('conversation', 's', 'o'));
      final b = OpenTarget.fromPush({'orgId': 'o', 'sessionId': 's'})!;
      expect((b.kind, b.id), ('conversation', 's'));
    });

    test('without a usable target it opens the organization; without one at all, nothing', () {
      final t = OpenTarget.fromPush({'orgId': 'o', 'target': 'garbage'})!;
      expect((t.kind, t.orgId), ('home', 'o'));
      expect(OpenTarget.fromPush({}), isNull);
      // A local notification has no organization: the open one.
      expect(OpenTarget.from({'kind': 'conversation', 'id': 's'})!.orgId, isNull);
    });
  });

  group('PushClient against a fake server', () {
    late _Server server;
    late MemoryStore secrets;
    late PushClient push;
    late Account a1, a2;

    Future<T> withClient<T>(Account a, Future<T> Function(ApiClient c) body) async {
      final c = ApiClient(a.apiBase, _Tokens());
      try {
        return await body(c);
      } finally {
        c.close();
      }
    }

    // The test binding answers every HTTP request with 400; this group talks
    // to a real local server.
    HttpOverrides? overrides;
    setUpAll(() {
      overrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });
    tearDownAll(() => HttpOverrides.global = overrides);

    setUp(() async {
      server = _Server();
      await server.start();
      secrets = MemoryStore();
      push = PushClient(secrets: secrets, withClient: withClient);
      a1 = _account('acc1', 'org-1', server.base);
      a2 = _account('acc2', 'org-2', server.base);
    });

    tearDown(() async {
      push.dispose();
      await server.server.close(force: true);
    });

    test('registers every account with its own installation id, and keeps it', () async {
      await push.register([a1, a2], _device);
      final puts = server.requests.where((r) => r.method == 'PUT').toList();
      expect(puts, hasLength(2));
      expect(puts[0].path, startsWith('/v1/orgs/org-1/me/push-devices/'));
      expect(puts[1].path, startsWith('/v1/orgs/org-2/me/push-devices/'));
      expect(puts[0].body, {
        'provider': 'fcm',
        'platform': 'android',
        'appId': 'md.agentconnect.app',
        'token': 'fcm-token-1',
        'appVersion': '1.0.0',
      });
      final id1 = push.recordOf('acc1')!.installationId;
      expect(id1, isNot(push.recordOf('acc2')!.installationId));
      expect(push.direct('acc1'), isTrue);
      expect(push.directOrgs([a1, a2]), {'org-1', 'org-2'});

      // A new token (or the next launch, from what was stored): the same row.
      final again = PushClient(secrets: secrets, withClient: withClient);
      await again.load([a1, a2]);
      expect(again.direct('acc1'), isTrue, reason: 'known before this launch answers');
      await again.register([a1], const PushDevice(provider: 'fcm', platform: 'android', appId: 'x', token: 't2'));
      expect(server.requests.last.path, '/v1/orgs/org-1/me/push-devices/$id1');
      expect(server.requests.last.body!['token'], 't2');
      again.dispose();
    });

    test('the events given are sent with every PUT', () async {
      const e = PushEvents(approvals: false);
      await push.register([a1, a2], _device, events: e);
      final puts = server.requests.where((r) => r.method == 'PUT').toList();
      expect(puts.map((r) => r.body!['events']),
          everyElement({'replies': true, 'approvals': false, 'allApprovals': false, 'requests': true}));
    });

    test('delivery off, or a server without the routes: local notifications stay', () async {
      server.delivery['org-1'] = 'off';
      server.putStatus['org-2'] = 404;
      await push.register([a1, a2], _device);
      expect(push.direct('acc1'), isFalse);
      expect(push.recordOf('acc1')!.delivery, PushDelivery.off);
      expect(push.recordOf('acc2')!.delivery, PushDelivery.off);
      expect(push.directOrgs([a1, a2]), isEmpty);
    });

    test('a server error keeps an account that was pushed for on push', () async {
      await push.register([a1], _device);
      server.putStatus['org-1'] = 503;
      await push.register([a1], _device);
      expect(push.direct('acc1'), isTrue);
    });

    test('turned off: DELETE each; one that fails is tried again later', () async {
      await push.register([a1, a2], _device);
      final id2 = push.recordOf('acc2')!.installationId;
      server.deleteStatus['org-2'] = 503;
      await push.unregister([a1, a2]);
      final deletes = server.requests.where((r) => r.method == 'DELETE').map((r) => r.path).toList();
      expect(deletes, hasLength(2));
      expect(push.direct('acc1'), isFalse);
      expect(push.recordOf('acc1')!.pendingDelete, isFalse);
      expect(push.recordOf('acc2')!.pendingDelete, isTrue);

      server.deleteStatus.remove('org-2');
      server.requests.clear();
      await push.retryPending([a1, a2]);
      expect(server.requests.map((r) => (r.method, r.path)), [('DELETE', '/v1/orgs/org-2/me/push-devices/$id2')]);
      expect(push.recordOf('acc2')!.pendingDelete, isFalse);
    });

    test('turned off while the first PUT is waiting: the registration is taken back', () async {
      var on = true;
      server.putGate = Completer<void>();
      final registering = push.register([a1], _device, wanted: () => on);
      // The PUT is on its way, not answered.
      while (!server.requests.any((r) => r.method == 'PUT')) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      on = false;
      final removing = push.unregister([a1]);
      server.putGate!.complete();
      await registering;
      await removing;
      final id = push.recordOf('acc1')!.installationId;
      final sent = server.requests.map((r) => (r.method, r.path)).toList();
      // The PUT, then its removal (the queued turn-off DELETEs again: harmless).
      expect(sent.first, ('PUT', '/v1/orgs/org-1/me/push-devices/$id'));
      expect(sent.skip(1), everyElement(('DELETE', '/v1/orgs/org-1/me/push-devices/$id')));
      expect(sent.length, greaterThan(1));
      expect(push.direct('acc1'), isFalse);
      expect(push.recordOf('acc1')!.pendingDelete, isFalse);
    });

    test('turned off before the token came: nothing is registered', () async {
      await push.register([a1], _device, wanted: () => false);
      expect(server.requests, isEmpty);
      expect(push.recordOf('acc1'), isNull);
    });

    test('attention is not asked of a server that does not push (it answers zeros)', () async {
      server.delivery['org-1'] = 'off';
      server.attention['org-1'] = {'unreadMyChats': 0, 'pendingApprovals': 0, 'pendingConfirmations': 0, 'badge': 0};
      await push.register([a1], _device);
      server.requests.clear();
      expect(await push.attention([a1]), {'acc1': null});
      expect(server.requests, isEmpty);
    });

    test('sign-out: DELETE and forget the installation id', () async {
      await push.register([a1], _device);
      final id = push.recordOf('acc1')!.installationId;
      await push.forget(a1);
      expect(server.requests.last.method, 'DELETE');
      expect(server.requests.last.path, '/v1/orgs/org-1/me/push-devices/$id');
      expect(push.recordOf('acc1'), isNull);
      expect(secrets.data.keys.where((k) => k.contains('acc1')), isEmpty);
      // Signing in again makes a new one.
      await push.register([a1], _device);
      expect(push.recordOf('acc1')!.installationId, isNot(id));
    });

    test('attention: each account\'s badge; a server without the route is asked once', () async {
      server.attention['org-1'] = {'unreadMyChats': 1, 'pendingApprovals': 1, 'pendingConfirmations': 0, 'badge': 2};
      server.attention['org-2'] = 404;
      await push.register([a1, a2], _device);
      server.requests.clear();
      expect(await push.attention([a1, a2]), {'acc1': 2, 'acc2': null});
      server.requests.clear();
      expect(await push.attention([a1, a2]), {'acc1': 2, 'acc2': null});
      expect(server.requests.map((r) => r.path), ['/v1/orgs/org-1/me/attention']);
    });
  });

  group('Presence with server push', () {
    final calls = <MethodCall>[];
    const channel = MethodChannel('agentconnect/native');

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    test('what the server pushes is not posted locally too; clearing still is', () async {
      for (final direct in [false, true]) {
        calls.clear();
        final org = _Lists([_chat('s1')]);
        final p = Presence(alertsOn: () => true, pushDirect: () => direct)..attach(org, null);
        org.set([_chat('s1', unread: true)]);
        await Future<void>.delayed(Duration.zero);
        final posted = calls.where((c) => c.method == 'notify').toList();
        expect(posted, direct ? isEmpty : hasLength(1), reason: 'direct: $direct');
        org.set([_chat('s1')]);
        await Future<void>.delayed(Duration.zero);
        final cleared = calls.where((c) => c.method == 'notifyClear').map((c) => c.arguments).toList();
        expect(cleared, [
          ['conv:s1']
        ], reason: 'direct: $direct');
        p.dispose();
        org.dispose();
      }
    });

    test('a kind turned off in Settings is not posted locally either', () async {
      for (final replies in [true, false]) {
        calls.clear();
        final org = _Lists([_chat('s1')]);
        final p = Presence(alertsOn: () => true, events: () => PushEvents(replies: replies))..attach(org, null);
        org.set([_chat('s1', unread: true)]);
        await Future<void>.delayed(Duration.zero);
        expect(calls.where((c) => c.method == 'notify'), replies ? hasLength(1) : isEmpty, reason: 'replies: $replies');
        p.dispose();
        org.dispose();
      }
      const noApprovals = PushEvents(approvals: false);
      expect(wantsNotice(noApprovals, NoticeKind.approval), isFalse);
      expect(wantsNotice(noApprovals, NoticeKind.waiting), isFalse);
      expect(wantsNotice(noApprovals, NoticeKind.finished), isTrue);
      expect(wantsNotice(const PushEvents(replies: false), NoticeKind.finished), isFalse);
      // Never pushed, so never switched off.
      expect(wantsNotice(const PushEvents(replies: false, approvals: false), NoticeKind.agentOffline), isTrue);
    });

    test('a background check posts only the kinds wanted', () async {
      final posted = <NoticeKind>[];
      Future<void> post(Notice n, String orgId, int badge) async => posted.add(n.kind);
      final gated = wantedPollPost(const PushEvents(approvals: false), post);
      await gated(const Notice(kind: NoticeKind.approval, agentName: 'bot', sessionId: 's'), 'o', 1);
      await gated(const Notice(kind: NoticeKind.finished, agentName: 'bot', sessionId: 's'), 'o', 1);
      expect(posted, [NoticeKind.finished]);
    });

    test('agent offline stays local; the rest is the push\'s', () {
      expect(coveredByPush(NoticeKind.finished), isTrue);
      expect(coveredByPush(NoticeKind.approval), isTrue);
      expect(coveredByPush(NoticeKind.waiting), isTrue);
      expect(coveredByPush(NoticeKind.agentOffline), isFalse);
    });

    test('the servers\' badge replaces the live lists\' count', () async {
      final org = _Lists([_chat('s1', unread: true)]);
      final badges = <int>[];
      final p = Presence(alertsOn: () => true, localBadgeChanged: badges.add)..attach(org, null);
      await Future<void>.delayed(Duration.zero);
      expect(badges, [1]);
      expect(calls.where((c) => c.method == 'notifyBadge').last.arguments, 1);
      p.serverBadge = 6;
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c.method == 'notifyBadge').last.arguments, 6);
      p.serverBadge = null;
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c.method == 'notifyBadge').last.arguments, 1);
      p.dispose();
      org.dispose();
    });
  });
}

class _NoTokens implements TokenProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Conversation _chat(String id, {bool unread = false}) => Conversation(key: id, platform: 'webchat', sessions: [
      SessionRow.fromJson({
        'sessionId': id,
        'agentId': 'a',
        'agentName': 'bot',
        'sessionKey': {'platform': 'webchat'},
        'triggeredBy': 'me',
        if (unread) 'unread': true,
      }),
    ]);

/// The org lists with My chats only.
class _Lists extends OrgData {
  _Lists(List<Conversation> mine) : super(ApiClient('https://api.example.test/v1', _NoTokens()), 'o1', null, userId: 'me') {
    recent = const [];
    myChats = mine;
  }

  void set(List<Conversation> mine) {
    myChats = mine;
    notifyListeners();
  }
}
