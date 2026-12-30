import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/desktop/attention.dart';
import 'package:agentconnect/core/desktop/presence.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/push/fallback.dart';
import 'package:agentconnect/core/push/push.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

/// A Control Plane with what a background check reads: My chats
/// (`GET /sessions?platform=webchat&triggeredBy=…`), the sessions awaiting a
/// decision and their permission requests, and `/me/attention`. Set per org.
class _Server {
  late HttpServer server;
  final requests = <String>[];

  /// orgId → My chats: conversations of one session each.
  final chats = <String, List<Map<String, Object?>>>{};

  /// orgId → pending requests (each names its agent and session).
  final approvals = <String, List<Map<String, Object?>>>{};
  final badge = <String, int>{};

  /// orgId → status every request answers instead (401: the sign-in was revoked).
  final status = <String, int>{};

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add('${req.method} ${req.uri}');
      final segs = req.uri.pathSegments;
      final org = segs.length > 2 ? segs[2] : '';
      final res = req.response..headers.contentType = ContentType.json;
      final forced = status[org];
      if (forced != null) {
        res.statusCode = forced;
        res.write(jsonEncode({'statusCode': forced}));
      } else if (segs.last == 'attention') {
        res.write(jsonEncode({'unreadMyChats': 0, 'pendingApprovals': 0, 'badge': badge[org] ?? 0}));
      } else if (segs.last == 'permission-requests') {
        final agent = segs[segs.length - 2];
        res.write(jsonEncode({
          'requests': [
            for (final a in approvals[org] ?? const <Map<String, Object?>>[])
              if (a['agentId'] == agent) a,
          ],
        }));
      } else if (segs.last == 'sessions' && req.uri.queryParameters['activityState'] == 'awaiting_permission') {
        res.write(jsonEncode({
          'sessions': [
            for (final a in approvals[org] ?? const <Map<String, Object?>>[])
              {
                'sessionId': a['sessionId'],
                'agentId': a['agentId'],
                'agentName': 'agent-${a['agentId']}',
                'platform': 'slack',
                'title': 'Deploy ${a['sessionId']}',
              },
          ],
        }));
      } else if (segs.last == 'sessions') {
        res.write(jsonEncode({
          'conversations': [
            for (final c in chats[org] ?? const <Map<String, Object?>>[])
              {
                'key': c['sessionId'],
                'platform': 'webchat',
                'sessions': [c],
              },
          ],
        }));
      } else {
        res.statusCode = 404;
        res.write('{}');
      }
      await res.close();
    });
  }

  String get base => 'http://${server.address.address}:${server.port}/v1';

  Future<void> stop() => server.close(force: true);
}

Map<String, Object?> _chat(String id, {bool unread = false, bool meeting = false, String title = 'Fix the build'}) => {
      'sessionId': id,
      'agentId': 'ag1',
      'agentName': 'deploy-bot',
      'platform': 'webchat',
      'title': title,
      'lastActivityAt': '2026-12-04T10:00:00Z',
      if (unread) 'unread': true,
      if (meeting) 'meeting': true,
    };

Account _account(String id, String org, String base) => Account(
      id: id,
      apiBase: base,
      auth: const AuthInfo(issuer: 'https://auth.example.test', tokenEndpoint: 'https://auth.example.test/t', clientId: 'c'),
      orgId: org,
      orgName: 'Org $org',
      userId: 'u1',
      userName: 'Ana',
    );

WatchedConversation _watched(String id, {bool unread = false}) => WatchedConversation(
      sessionId: id,
      sessionIds: {id},
      state: ActivityState.idle,
      title: 'Chat $id',
      agentName: 'deploy-bot',
      mine: true,
      unread: unread,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The fake servers below are real sockets.
  HttpOverrides? overrides;
  setUpAll(() {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = overrides);

  group('which accounts are checked in the background', () {
    final accounts = [
      _account('a', 'o1', 'https://api.example.test/v1'),
      _account('b', 'o2', 'https://api.example.test/v1'),
      _account('c', 'o3', 'https://self.example.test/v1'),
    ];
    final delivery = {'a': PushDelivery.on, 'b': PushDelivery.off, 'c': PushDelivery.unknown};
    List<String> polled({bool android = true, bool permitted = true, bool push = true}) => [
          for (final a in fallbackAccounts(accounts,
              android: android,
              permitted: permitted,
              pushSupported: push,
              delivery: (id) => delivery[id] ?? PushDelivery.unknown))
            a.id,
        ];

    test('an account whose registration answered on keeps FCM; off and no answer are checked', () {
      expect(polled(), ['b', 'c']);
    });

    test('a phone without a push client (no Play services, no Firebase) checks every account', () {
      expect(polled(push: false), ['a', 'b', 'c']);
    });

    test('nothing off Android, or without notification permission', () {
      expect(polled(android: false), isEmpty);
      expect(polled(permitted: false), isEmpty);
    });
  });

  group('advancePoll', () {
    test('the first reading is only remembered', () {
      final step = advancePoll(
        null,
        PollSnapshot(chats: [_watched('s1', unread: true)], approvals: const [WatchedApproval(id: 'p1', sessionId: 'x')]),
      );
      expect(step.notices, isEmpty);
      expect(step.clear, isEmpty);
      expect(step.ledger.unread, {'s1'});
      expect(step.ledger.approvals, {'p1'});
      expect(step.badge, 2);
    });

    test('a chat turning unread is announced once; read elsewhere takes it back', () {
      var ledger = advancePoll(null, PollSnapshot(chats: [_watched('s1'), _watched('s2')], approvals: const [])).ledger;
      final replied = advancePoll(ledger, PollSnapshot(chats: [_watched('s1', unread: true), _watched('s2')], approvals: const []));
      expect(replied.notices.map((n) => (n.kind, n.sessionId, n.id)), [(NoticeKind.finished, 's1', 'conv:s1')]);
      expect(replied.notices.single.title, 'Chat s1');
      expect(replied.notices.single.agentName, 'deploy-bot');
      ledger = replied.ledger;

      // Another reply while still unread, or the same state again: nothing new.
      final again = advancePoll(ledger, PollSnapshot(chats: [_watched('s1', unread: true), _watched('s2')], approvals: const []));
      expect(again.notices, isEmpty);
      ledger = again.ledger;

      final read = advancePoll(ledger, PollSnapshot(chats: [_watched('s1'), _watched('s2')], approvals: const []));
      expect(read.notices, isEmpty);
      expect(read.clear, ['conv:s1']);
      expect(read.ledger.unread, isEmpty);

      // Read, then a new reply: news again.
      final next = advancePoll(read.ledger, PollSnapshot(chats: [_watched('s1', unread: true), _watched('s2')], approvals: const []));
      expect(next.notices.single.sessionId, 's1');
    });

    test('a new approval request is announced once, and wins over its chat turning unread', () {
      final ledger = advancePoll(null, PollSnapshot(chats: [_watched('s1')], approvals: const [])).ledger;
      final step = advancePoll(
        ledger,
        PollSnapshot(
          chats: [_watched('s1', unread: true)],
          approvals: const [WatchedApproval(id: 'p1', sessionId: 's1', agentName: 'deploy-bot', title: 'Fix the build')],
        ),
      );
      expect(step.notices.map((n) => (n.kind, n.sessionId, n.approvalId)), [(NoticeKind.approval, 's1', 'p1')]);
      final again = advancePoll(
        step.ledger,
        PollSnapshot(chats: [_watched('s1', unread: true)], approvals: const [WatchedApproval(id: 'p1', sessionId: 's1')]),
      );
      expect(again.notices, isEmpty);
    });

    test('a list that could not be read announces nothing and keeps its part of the ledger', () {
      final ledger = advancePoll(null, PollSnapshot(chats: [_watched('s1', unread: true)], approvals: const [])).ledger;
      final step = advancePoll(ledger, const PollSnapshot(approvals: [WatchedApproval(id: 'p1', sessionId: 'z')]));
      expect(step.ledger.unread, {'s1'});
      expect(step.notices.single.kind, NoticeKind.approval);
      // My chats never read yet: its first reading is a baseline, not news.
      final fresh = advancePoll(const PollLedger(approvals: {}), PollSnapshot(chats: [_watched('s9', unread: true)]));
      expect(fresh.notices, isEmpty);
    });

    test('the badge is the larger of the lists and the server count', () {
      final step = advancePoll(
        null,
        PollSnapshot(chats: [_watched('s1', unread: true)], approvals: const [], serverBadge: 7),
      );
      expect(step.badge, 7);
    });

    test('a ledger keeps ids only and survives a round trip', () {
      const l = PollLedger(unread: {'s1', 's2'}, approvals: {'p1'}, stopped: true);
      expect(PollLedger.decode(l.encode()), l);
      expect(l.encode(), isNot(contains('Fix')));
      expect(PollLedger.decode('nonsense'), isNull);
    });
  });

  group('FallbackPoller against a server', () {
    late _Server server;
    late List<(String, String, String, int)> posted;
    late List<String> cleared;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      server = _Server();
      await server.start();
      posted = [];
      cleared = [];
    });
    tearDown(() => server.stop());

    FallbackPoller poller(PollLedgers ledgers) {
      Future<T> withClient<T>(Account a, Future<T> Function(ApiClient c) body) async {
        final c = ApiClient(a.apiBase, _Tokens());
        try {
          return await body(c);
        } finally {
          c.close();
        }
      }

      return FallbackPoller(
        withClient: withClient,
        ledgers: ledgers,
        post: (n, org, badge) async => posted.add((n.kind.name, n.id, org, badge)),
        clear: (tags) async => cleared.addAll(tags),
      );
    }

    test('a reply in a My chat: announced once with its organization, cleared once read on the web', () async {
      final a = _account('acc1', 'o1', server.base);
      server.chats['o1'] = [_chat('s1'), _chat('s2', unread: true)];
      final ledgers = PollLedgers();

      // First check: what is there is only remembered.
      expect(await poller(ledgers).poll([a]), {'acc1': PollOutcome.checked});
      expect(posted, isEmpty);
      final owned = server.requests.singleWhere((r) => r.contains('triggeredBy=u1'));
      expect(owned, contains('platform=webchat'));
      expect(owned, contains('kind=conversation'));
      expect(owned, isNot(contains('mine=')));

      server.chats['o1'] = [_chat('s1', unread: true), _chat('s2', unread: true)];
      await poller(ledgers).poll([a]);
      expect(posted, [('finished', 'conv:s1', 'o1', 2)]);

      // Nothing new: nothing posted, even by a fresh process reading the stored ledger.
      await poller(PollLedgers()).poll([a]);
      expect(posted, hasLength(1));

      server.chats['o1'] = [_chat('s1'), _chat('s2', unread: true)];
      await poller(PollLedgers()).poll([a]);
      expect(cleared, ['conv:s1']);
      expect(posted, hasLength(1));
    });

    test('an unread meeting is neither counted nor announced; the chat that asked for it is', () async {
      final a = _account('acc1', 'o1', server.base);
      server.chats['o1'] = [_chat('asking'), _chat('meet', meeting: true)];
      final ledgers = PollLedgers();
      await poller(ledgers).poll([a]);

      server.chats['o1'] = [
        _chat('asking', unread: true, title: 'Join my meeting'),
        _chat('meet', unread: true, meeting: true),
      ];
      await poller(ledgers).poll([a]);
      expect(posted, [('finished', 'conv:asking', 'o1', 1)]);
      expect(ledgers['acc1']!.unread, {'asking'});
    });

    test('a new approval request is announced, with the conversation title and never the command', () async {
      final a = _account('acc1', 'o1', server.base);
      final ledgers = PollLedgers();
      await poller(ledgers).poll([a]);
      server.approvals['o1'] = [
        {'id': 'p1', 'agentId': 'ag7', 'sessionId': 'sx', 'status': 'pending', 'command': 'rm -rf /tmp/x'},
      ];
      await poller(ledgers).poll([a]);
      expect(posted, [('approval', 'conv:sx', 'o1', 1)]);
      await poller(ledgers).poll([a]);
      expect(posted, hasLength(1));
    });

    test('a revoked sign-in (401): nothing shown and not asked again', () async {
      final a = _account('acc1', 'o1', server.base);
      final b = _account('acc2', 'o2', server.base);
      final ledgers = PollLedgers();
      await poller(ledgers).poll([a, b]);
      server.status['o1'] = 401;
      server.chats['o2'] = [_chat('t1', unread: true)];
      final outcome = await poller(ledgers).poll([a, b]);
      expect(outcome, {'acc1': PollOutcome.stopped, 'acc2': PollOutcome.checked});
      expect(posted, [('finished', 'conv:t1', 'o2', 1)]);
      expect(ledgers['acc1']!.stopped, isTrue);

      server.requests.clear();
      expect((await poller(PollLedgers()).poll([a]))['acc1'], PollOutcome.skipped);
      expect(server.requests, isEmpty);
    });

    test('a server error says nothing and keeps the ledger', () async {
      final a = _account('acc1', 'o1', server.base);
      server.chats['o1'] = [_chat('s1')];
      final ledgers = PollLedgers();
      await poller(ledgers).poll([a]);
      server.status['o1'] = 503;
      expect((await poller(ledgers).poll([a]))['acc1'], PollOutcome.failed);
      server.status.remove('o1');
      server.chats['o1'] = [_chat('s1', unread: true)];
      await poller(ledgers).poll([a]);
      expect(posted, [('finished', 'conv:s1', 'o1', 1)]);
    });

    test('a check asked to stop asks no further account', () async {
      final a = _account('acc1', 'o1', server.base);
      final b = _account('acc2', 'o2', server.base);
      var stop = false;
      final p = FallbackPoller(
        withClient: <T>(Account acc, Future<T> Function(ApiClient c) body) async {
          final c = ApiClient(acc.apiBase, _Tokens());
          try {
            return await body(c);
          } finally {
            c.close();
            stop = true;
          }
        },
        ledgers: PollLedgers(),
        post: (n, org, badge) async {},
        clear: (tags) async {},
        stopped: () => stop,
      );
      final outcome = await p.poll([a, b]);
      expect(outcome.keys, ['acc1']);
      expect(server.requests.where((r) => r.contains('/orgs/o2/')), isEmpty);
    });

    test('the account open in front is skipped (its live lists announce it)', () async {
      final a = _account('acc1', 'o1', server.base);
      expect(await poller(PollLedgers()).poll([a], skip: {'acc1'}), {'acc1': PollOutcome.skipped});
      expect(server.requests, isEmpty);
    });
  });

  group('with the native bridge', () {
    final calls = <MethodCall>[];
    const channel = MethodChannel('agentconnect/native');
    late _Server server;
    var granted = true;

    setUp(() async {
      calls.clear();
      granted = true;
      SharedPreferences.setMockInitialValues({});
      server = _Server();
      await server.start();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return switch (c.method) {
          'notifyStatus' => granted ? 'granted' : 'denied',
          'pushSupported' => false,
          _ => null,
        };
      });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      await server.stop();
    });

    Future<MemoryStore> signedIn(List<Account> accounts) async {
      final store = MemoryStore();
      await store.write('accounts.v2', Account.encodeList(accounts));
      for (final a in accounts) {
        await TokenStore(store).write(
            a.id,
            TokenSet(
              accessToken: 'at-${a.id}',
              refreshToken: 'rt-${a.id}',
              expiresAt: DateTime.now().add(const Duration(hours: 1)),
              scope: 'mcp:read mcp:write',
            ));
      }
      return store;
    }

    test('the headless check: baseline, then a reply posted with its organization, then done', () async {
      final store = await signedIn([_account('acc1', 'o1', server.base)]);
      server.chats['o1'] = [_chat('s1')];
      await runHeadlessPoll(secrets: store);
      expect(calls.where((c) => c.method == 'notify'), isEmpty);
      expect(calls.last.method, 'pollDone');

      server.chats['o1'] = [_chat('s1', unread: true)];
      calls.clear();
      await runHeadlessPoll(secrets: store);
      final notify = calls.singleWhere((c) => c.method == 'notify');
      final args = Map<String, Object?>.from(notify.arguments as Map);
      expect(args['id'], 'conv:s1');
      expect(args['title'], 'deploy-bot replied');
      expect(args['body'], 'Fix the build');
      expect(args['kind'], 'conversation');
      expect(args['target'], 's1');
      expect(args['org'], 'o1');
      expect(args['badge'], 1);
      expect(calls.last.method, 'pollDone');
    });

    test('the headless check without notification permission cancels the work and asks nothing', () async {
      final store = await signedIn([_account('acc1', 'o1', server.base)]);
      granted = false;
      await runHeadlessPoll(secrets: store);
      expect(server.requests, isEmpty);
      final schedule = calls.singleWhere((c) => c.method == 'pollSchedule');
      expect((schedule.arguments as Map)['on'], isFalse);
      expect(calls.last.method, 'pollDone');
    });

    test("an earlier build's notifications switch, left off, no longer stops the check", () async {
      final store = await signedIn([_account('acc1', 'o1', server.base)]);
      SharedPreferences.setMockInitialValues({'flutter.approvalAlerts': false});
      server.chats['o1'] = [_chat('s1')];
      await runHeadlessPoll(secrets: store);
      expect(server.requests, isNotEmpty);
    });

    test("the app's own notifications skip what a check announced, and record what they saw", () async {
      final org = _Lists([_conv('s1'), _conv('s2')]);
      var ledger = const PollLedger(unread: {'s1'}, approvals: {});
      final seen = <AttentionState>[];
      final p = Presence(
        alertsOn: () => true,
        alreadyNotified: (n) => n.kind == NoticeKind.finished && (ledger.unread?.contains(n.sessionId) ?? false),
        seen: seen.add,
      )..attach(org, null);
      // s1 was announced by a background check; s2 is news to both.
      org.set([_conv('s1', unread: true), _conv('s2', unread: true)]);
      await Future<void>.delayed(Duration.zero);
      final posted = calls.where((c) => c.method == 'notify').map((c) => (c.arguments as Map)['id']).toList();
      expect(posted, ['conv:s2']);
      expect(seen.last.conversations!.where((c) => c.unread).map((c) => c.sessionId), ['s1', 's2']);
      ledger = const PollLedger();
      p.dispose();
      org.dispose();
    });
  });

  test('a notification posted by a check opens its organization', () {
    final t = OpenTarget.from({'kind': 'conversation', 'id': 's1', 'orgId': 'o2'})!;
    expect((t.kind, t.id, t.orgId), ('conversation', 's1', 'o2'));
    expect(OpenTarget.from({'kind': 'conversation', 'id': 's1'})!.orgId, isNull);
  });
}

class _NoTokens implements TokenProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Conversation _conv(String id, {bool unread = false}) => Conversation(key: id, platform: 'webchat', sessions: [
      SessionRow.fromJson({
        'sessionId': id,
        'agentId': 'a',
        'agentName': 'bot',
        'sessionKey': {'platform': 'webchat'},
        'triggeredBy': 'me',
        if (unread) 'unread': true,
      }),
    ]);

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
