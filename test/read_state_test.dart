import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/desktop/attention.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/read_state.dart';
import 'package:agentconnect/core/streaming/live_updates.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// Records the requests it is sent and answers from [answer].
class _Api extends ApiClient {
  _Api([this.answer]) : super('https://example.test/v1', _Tokens());
  final Object? Function(String method, String path, ApiQuery query)? answer;
  final calls = <(String, String, ApiQuery, Object?)>[];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    calls.add((method, path, query ?? const {}, body));
    return answer?.call(method, path, query ?? const {});
  }
}

/// The server's side of read-state calls: each call waits until [answerAll].
class _Server {
  final sent = <List<String>>[];
  final _waiting = <Completer<void>>[];
  Future<void> send(List<String> ids) {
    sent.add([...ids]..sort());
    final c = Completer<void>();
    _waiting.add(c);
    return c.future;
  }

  void answerAll() {
    for (final c in _waiting) {
      c.complete();
    }
    _waiting.clear();
  }

  /// Everything sent since the last look, each call's ids sorted.
  List<List<String>> take() {
    final out = [...sent];
    sent.clear();
    return out;
  }
}

SessionRow row(String id, {bool unread = false, String? channel, String platform = 'webchat', String? by}) =>
    SessionRow.fromJson({
      'sessionId': id,
      'agentId': 'a',
      'agentName': 'bot',
      'sessionKey': {'platform': platform, 'channel': ?channel},
      'triggeredBy': ?by,
      if (unread) 'unread': true,
    });

Conversation conversation(String id, {bool unread = false, String? by}) =>
    Conversation(key: id, platform: 'webchat', sessions: [row(id, unread: unread, by: by)]);

void main() {
  group('session rows and the list filter', () {
    test('unread is read from the row; absent means read', () {
      expect(row('s', unread: true).unread, isTrue);
      expect(row('s').unread, isFalse);
      expect(SessionRow.fromJson({'sessionId': 's', 'unread': 'yes'}).unread, isFalse);
    });

    test('meeting is read from the row, absent means no, and a rename keeps it', () {
      final meeting = SessionRow.fromJson({'sessionId': 's', 'meeting': true});
      expect(meeting.meeting, isTrue);
      expect(meeting.withTitle('Weekly sync').meeting, isTrue);
      expect(row('s').meeting, isFalse);
    });

    test('only Home asks for named shares and retains triggeredBy for older servers', () {
      const own = {
        'kind': ['conversation'], 'tasks': 'exclude', 'dreams': 'exclude', 'platform': 'webchat', 'triggeredBy': 'u1',
      };
      expect(SessionFilters.ownChats('u1').query, own);
      expect(SessionFilters.myChats('u1').query, {...own, 'mine': 'true'});
    });

    test('unread rows go first, each group keeping the list order', () {
      final rows = [('a', false), ('b', true), ('c', false), ('d', true)];
      expect(unreadFirst(rows, (r) => r.$2).map((r) => r.$1), ['b', 'd', 'a', 'c']);
    });

    test('read-state sends ids in calls of at most 50, without repeats', () async {
      final api = _Api();
      await api.markSessionsRead('org', [for (var i = 0; i < 120; i++) 's$i', 's0', '']);
      expect(api.calls.map((c) => (c.$1, c.$2)), everyElement(('PUT', '/orgs/org/sessions/read-state')));
      expect(api.calls.map((c) => ((c.$4 as Map)['sessionIds'] as List).length), [50, 50, 20]);
    });
  });

  group('ReadState', () {
    test('what comes on screen is marked read; leaving marks it once more', () async {
      final server = _Server();
      final reads = ReadState(send: server.send);
      final owner = Object();
      reads.show(owner, {'s1', 's2'});
      expect(reads.reading, {'s1', 's2'});
      expect(server.take(), [
        ['s1', 's2'],
      ]);
      // A task shown later joins what is being read.
      reads.show(owner, {'s1', 's2', 'task'});
      expect(server.take(), [
        ['task'],
      ]);
      reads.hide(owner);
      expect(reads.reading, isEmpty);
      expect(server.take(), [
        ['s1', 's2', 'task'],
      ]);
      reads.dispose();
    });

    test('the app going to the back marks what was on screen; coming back marks it again', () {
      final server = _Server();
      final reads = ReadState(send: server.send)..show(Object(), {'s1'});
      server.take();
      reads.front = false;
      expect(reads.reading, isEmpty);
      expect(server.take(), [
        ['s1'],
      ]);
      reads.front = true;
      expect(server.take(), [
        ['s1'],
      ]);
      reads.dispose();
    });

    testWidgets('activity on screen marks again, at most once per throttle', (tester) async {
      final server = _Server();
      final events = StreamController<LiveEvent>.broadcast();
      addTearDown(events.close);
      final reads = ReadState(send: server.send, events: events.stream, throttle: const Duration(seconds: 2))
        ..show(Object(), {'s1'});
      server.take();
      events.add(const LiveEvent('session-activity', sessionId: 'other'));
      await tester.pump();
      expect(server.take(), isEmpty, reason: 'activity elsewhere is not read here');
      events.add(const LiveEvent('session-activity', sessionId: 's1'));
      await tester.pump();
      expect(server.take(), [
        ['s1'],
      ]);
      events.add(const LiveEvent('session-activity', sessionId: 's1'));
      events.add(const LiveEvent('session-state', sessionId: 's1'));
      await tester.pump();
      expect(server.take(), isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(server.take(), [
        ['s1'],
      ], reason: 'one trailing mark for the burst');
      // In the back nothing is read.
      reads.front = false;
      server.take();
      events.add(const LiveEvent('session-activity', sessionId: 's1'));
      await tester.pump(const Duration(seconds: 3));
      expect(server.take(), isEmpty);
      reads.dispose();
    });

    test('a list that still says unread for what is on screen marks it again', () {
      final server = _Server();
      final reads = ReadState(send: server.send, throttle: Duration.zero)..show(Object(), {'coord'});
      server.take();
      server.answerAll();
      return Future<void>.delayed(Duration.zero, () {
        // The coordinator's task replied: the list says unread.
        reads.listsChanged(rows: [row('coord', unread: true), row('else', unread: true)], asOf: reads.tick);
        expect(server.take(), [
          ['coord'],
        ]);
        // While that mark is on its way, a list saying so again adds nothing.
        reads.listsChanged(rows: [row('coord', unread: true)], asOf: reads.tick);
        expect(server.take(), isEmpty);
        reads.dispose();
      });
    });

    test('a mark hides unread from list data older than its answer', () async {
      final server = _Server();
      final reads = ReadState(send: server.send);
      final r = row('s1', unread: true);
      final before = reads.tick;
      expect(reads.isUnread(r, before), isTrue);
      reads.markRead(['s1']);
      expect(reads.isUnread(r, before), isFalse, reason: 'on its way');
      server.answerAll();
      await Future<void>.delayed(Duration.zero);
      expect(reads.tick, before + 1);
      expect(reads.isUnread(r, before), isFalse, reason: 'that list was asked for before the answer');
      // A list asked for after the answer is the server's word: a later reply is unread again.
      expect(reads.isUnread(r, reads.tick), isTrue);
      expect(reads.isUnread(row('s1'), reads.tick), isFalse);
      reads.dispose();
    });

    test('what is being read never shows as unread', () {
      final reads = ReadState(send: (_) async {})..show(Object(), {'s1'});
      expect(reads.isUnread(row('s1', unread: true), 99), isFalse);
      expect(reads.conversationUnread(conversation('s2', unread: true), 99), isTrue);
      reads.dispose();
    });

    test('a chat started here is read through its conversation once a list holds its session', () {
      final server = _Server();
      var known = <String>{};
      final reads = ReadState(send: server.send)..resolve = (conv) => conv == 'c1' ? known : {};
      final owner = Object();
      reads.showConversation(owner, 'c1');
      expect(reads.reading, isEmpty);
      known = {'s-new'};
      reads.listsChanged();
      expect(reads.reading, {'s-new'});
      expect(server.take(), [
        ['s-new'],
      ]);
      reads.hide(owner);
      expect(server.take(), [
        ['s-new'],
      ]);
      reads.dispose();
    });

    test('the Mac: a screen counts only while the window shows its conversation', () {
      final server = _Server();
      final reads = ReadState(send: server.send)..desktopVisible = const {};
      reads.show(Object(), {'conv', 'task'});
      expect(reads.reading, isEmpty, reason: 'another destination is shown');
      reads.desktopVisible = {'conv'};
      expect(reads.reading, {'conv', 'task'});
      expect(server.take(), [
        ['conv', 'task'],
      ]);
      reads.desktopVisible = {'other'};
      expect(reads.reading, {'other'});
      reads.dispose();
    });

    test('the Mac: a new chat counts only while the window shows it', () {
      final server = _Server();
      final reads = ReadState(send: server.send)
        ..resolve = ((conv) => conv == 'c1' ? {'s-new'} : {})
        ..desktopShows({}, newChat: true);
      reads.showConversation(Object(), 'c1');
      expect(reads.reading, {'s-new'});
      server.take();
      // Home or Agents chosen: the chat's page stays alive, but is not read.
      reads.desktopShows({});
      expect(reads.reading, isEmpty);
      expect(server.take(), [
        ['s-new'],
      ], reason: 'leaving marks once more, as the console does on hiding');
      // Another conversation beside the list: not the new chat either.
      reads.desktopShows({'other'});
      expect(reads.reading, {'other'});
      reads.dispose();
    });

    test('a failed call is best effort: the server decides at the next list', () async {
      final reads = ReadState(send: (_) async => throw Exception('offline'));
      reads.markRead(['s1']);
      await Future<void>.delayed(Duration.zero);
      expect(reads.isUnread(row('s1', unread: true), reads.tick), isTrue);
      reads.dispose();
    });
  });

  group('My chats, unread and notifications together', () {
    test('OrgData reads My chats with the member\'s filter and counts the unread ones', () async {
      final reads = ReadState(send: (_) async {});
      final api = _Api((method, path, query) {
        if (path != '/orgs/org/sessions') return null;
        final mine = query['triggeredBy'] == 'me';
        return {
          'conversations': [
            for (final (id, unread) in mine ? [('m1', false), ('m2', true), ('m3', true)] : [('r1', true)])
              {
                'key': id,
                'platform': 'webchat',
                'sessions': [
                  {'sessionId': id, 'agentId': 'a', 'platform': 'webchat', 'unread': unread},
                ],
              },
          ],
        };
      });
      final org = OrgData(api, 'org', null, userId: 'me', reads: reads);
      await org.refresh();
      final listed = api.calls.where((c) => c.$2 == '/orgs/org/sessions').map((c) => c.$3).toList();
      expect(listed, contains(allOf(containsPair('platform', 'webchat'), containsPair('triggeredBy', 'me'),
          containsPair('limit', '50'))));
      expect(org.myChats!.map((c) => c.key), ['m1', 'm2', 'm3']);
      expect(org.unreadMyChats, 2);
      // Read here: no longer counted, at once.
      reads.markRead(['m2']);
      expect(org.unreadMyChats, 1);
      final state = AttentionState.of(org, null);
      expect(state.badge, 1);
      expect(state.conversations!.where((c) => c.mine).map((c) => c.sessionId), ['m1', 'm2', 'm3']);
      org.dispose();
      reads.dispose();
    });

    test('OrgData leaves meetings out of My chats and the count; the chat that asked for one stays', () async {
      Map<String, Object?> s(String id, {bool meeting = false}) =>
          {'sessionId': id, 'agentId': 'a', 'platform': 'webchat', 'unread': true, if (meeting) 'meeting': true};
      final api = _Api((method, path, query) {
        if (path != '/orgs/org/sessions') return null;
        return {
          'conversations': [
            {'key': 'asking', 'platform': 'webchat', 'title': 'Join my meeting', 'sessions': [s('asking')]},
            {'key': 'meet', 'platform': 'webchat', 'sessions': [s('meet', meeting: true)]},
            // One meeting session is enough, whichever it is.
            {'key': 'group', 'platform': 'webchat', 'sessions': [s('g1'), s('g2', meeting: true)]},
          ],
        };
      });
      final org = OrgData(api, 'org', null, userId: 'me');
      await org.refresh();
      expect(org.myChats!.map((c) => c.key), ['asking']);
      expect(org.unreadMyChats, 1);
      // The organization's recent list keeps them, but they are not the member's to count.
      expect(org.recent!.map((c) => c.key), ['asking', 'meet', 'group']);
      expect(AttentionState.of(org, null).badge, 1);
      org.dispose();
    });

    test('replied in a chat of mine: announced; read on the web: taken back', () {
      final w = AttentionWatcher(hold: Duration.zero);
      final t0 = DateTime(2026, 12, 1);
      WatchedConversation c(bool unread) =>
          WatchedConversation(sessionId: 's', sessionIds: {'s'}, state: ActivityState.idle, mine: true, unread: unread);
      w.advance(AttentionState(conversations: [c(false)], approvals: const [], agents: const []), now: t0);
      final replied = w.advance(AttentionState(conversations: [c(true)], approvals: const [], agents: const []), now: t0);
      expect(replied.single.kind, NoticeKind.finished);
      // The open conversation in front: never announced, whatever the list says.
      final w2 = AttentionWatcher(hold: Duration.zero)
        ..advance(AttentionState(conversations: [c(false)], approvals: const [], agents: const []), now: t0);
      expect(w2.advance(AttentionState(conversations: [c(true)], approvals: const [], agents: const []),
          now: t0, reading: {'s'}), isEmpty);
      // A later list says read (it was read on the web).
      w.advance(AttentionState(conversations: [c(false)], approvals: const [], agents: const []), now: t0);
      expect(w.cleared, ['s']);
    });
  });
}
