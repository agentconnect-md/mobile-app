import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/frames.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';

ChatController _chat(List<Map<String, dynamic>> sent) =>
    ChatController(client: ApiClient('https://api.example.test/v1', _NoTokens()), orgId: 'o', agentId: _a)
      ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));

// Frames in the shapes a two-agent conversation sends (captured on a test deployment).
String _ready(List<String> agents) => jsonEncode({
      'type': 'ready',
      'conversationId': 'c',
      'agentId': agents.first,
      'participants': [
        for (final (i, a) in agents.indexed) {'agentId': a, if (i == 0) 'primary': true}
      ],
      'features': <String>[],
    });

String _ack(String turnId, String agent, {bool accepted = true, String? reason}) => jsonEncode({
      'type': 'ack',
      'ack': {'accepted': accepted, 'turnId': turnId, 'agentId': agent, 'reason': ?reason}
    });

String _out(String turnId, String agent, int i, Map<String, Object?> event) => jsonEncode({
      'type': 'output',
      'output': {'conversationId': 'c', 'turnId': turnId, 'agentId': agent, 'index': i, 'event': event}
    });

String _text(String turnId, String agent, int i, String text, String seg) =>
    _out(turnId, agent, i, {'kind': 'message', 'text': text, 'segmentId': seg, 'postId': seg});

String _done(String turnId, String agent) => jsonEncode({
      'type': 'done',
      'done': {'conversationId': 'c', 'turnId': turnId, 'agentId': agent, 'stopReason': 'end_turn'}
    });

String _post(String agent, String postId, String text) => jsonEncode({
      'type': 'post',
      'post': {
        'postId': postId,
        'conversationId': 'c',
        'author': {'kind': 'agent', 'agentId': agent, 'hopCount': 0},
        'text': text,
      }
    });

/// The turn frame the chat sent last.
Map<String, dynamic> _turn(List<Map<String, dynamic>> sent) => sent.lastWhere((m) => m['turnId'] != null);

void main() {
  test('ready names the roster, primary first', () {
    final r = decodeFrame(_ready([_a, _b])) as ReadyFrame;
    expect(r.participants, 2);
    expect(r.roster.map((p) => p.agentId), [_a, _b]);
    expect(r.roster.first.primary, isTrue);
    expect(r.roster.last.primary, isFalse);
  });

  test('frames carry the agent they belong to', () {
    expect((decodeFrame(_ack('t', _b)) as AckFrame).agentId, _b);
    expect((decodeFrame(_text('t', _b, 0, 'x', 's')) as OutputFrame).agentId, _b);
    expect((decodeFrame(_done('t', _b)) as DoneFrame).agentId, _b);
    expect((decodeFrame(_post(_b, 'p', 'x')) as PostFrame).agentId, _b);
    final started = decodeFrame(jsonEncode({
      'type': 'output',
      'output': {'turnId': 'u', 'agentId': _b, 'index': 0, 'initiator': 'agent'}
    })) as OutputFrame;
    expect(started.byAgent, isTrue);
  });

  test('a send in a multi-agent room names every agent and waits for each', () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final frame = _turn(sent);
    expect(frame['mentions'], [_a, _b]);
    final id = frame['turnId'] as String;
    expect(c.lanes.map((l) => l.agentId), [_a, _b]);

    c
      ..debugFrame(_ack(id, _a))
      ..debugFrame(_ack(id, _b))
      // Each agent numbers its own stream from 0.
      ..debugFrame(_text(id, _a, 0, 'I am A', 'pa'))
      ..debugFrame(_text(id, _b, 0, 'I am B', 'pb'));
    final replies = c.items.where((i) => i.kind == LiveKind.agent).toList();
    expect(replies.map((i) => (i.text, i.agentId)), [('I am A', _a), ('I am B', _b)]);

    c.debugFrame(_done(id, _a));
    expect(c.busy, isTrue, reason: 'B is still writing');
    c.debugFrame(_text(id, _b, 1, '.', 'pb'));
    expect(replies.last.text, 'I am B.');
    c.debugFrame(_done(id, _b));
    expect(c.busy, isFalse);
    expect(c.lanes.every((l) => l.done), isTrue);
  });

  test('a single-agent chat sends no mentions and ends on its done', () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a]));
    c.send('hello');
    final frame = _turn(sent);
    expect(frame.containsKey('mentions'), isFalse);
    final id = frame['turnId'] as String;
    c
      ..debugFrame(_ack(id, _a))
      ..debugFrame(_text(id, _a, 0, 'hi', 's'))
      ..debugFrame(_done(id, _a));
    expect(c.busy, isFalse);
  });

  test('a turn sent before ready names the roster ready brings', () {
    final sent = <Map<String, dynamic>>[];
    final c = ChatController(client: ApiClient('https://api.example.test/v1', _NoTokens()), orgId: 'o', agentId: _a);
    c.send('early');
    expect(sent, isEmpty);
    c
      ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>))
      ..debugFrame(_ready([_a, _b]));
    expect(_turn(sent)['mentions'], [_a, _b]);
    expect(c.lanes.length, 2);
  });

  test('an agent that left the room ends its lane with a note, the other goes on', () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_ack(id, _a))
      ..debugFrame(_ack(id, _b, accepted: false, reason: 'not_participant'));
    expect(c.busy, isTrue);
    expect(c.note?.kind, ComposerNoteKind.notParticipant);
    expect(c.note?.agentId, _b);
    c.debugFrame(_done(id, _a));
    expect(c.busy, isFalse);
  });

  test('every target refusing ends the turn', () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_ack(id, _a, accepted: false, reason: 'paused'))
      ..debugFrame(_ack(id, _b, accepted: false, reason: 'paused'));
    expect(c.busy, isFalse);
  });

  test("one agent's output doesn't end another's wait notice", () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_out(id, _a, 0, {'kind': 'notice', 'text': 'Starting agent…'}))
      ..debugFrame(_out(id, _b, 0, {'kind': 'notice', 'text': 'Preparing workspace…'}))
      ..debugFrame(_text(id, _a, 1, 'A', 'pa'));
    final notices = c.items.where((i) => i.kind == LiveKind.notice).toList();
    expect(notices.map((i) => (i.text, i.agentId)), [('Preparing workspace…', _b)]);
  });

  test("a card is answered on its own agent's daemon", () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c.debugFrame(_out(id, _b, 0, {
      'kind': 'elicitation',
      'requestId': 'q1',
      'message': 'Which one?',
      'mode': 'form',
      'requestedSchema': {
        'type': 'object',
        'properties': {
          'choice': {'type': 'string', 'enum': ['x', 'y']}
        }
      }
    }));
    final card = c.items.firstWhere((i) => i.kind == LiveKind.elicit);
    expect(card.agentId, _b);
    expect(c.answerElicit(card, 'x'), isTrue);
    expect(sent.last['type'], 'elicitation_choice');
    expect(sent.last['agentId'], _b);

    c.debugFrame(_out(id, _b, 1, {'kind': 'permission', 'requestId': 'r1', 'tool': 'shell', 'detail': 'ls'}));
    final ask = c.items.firstWhere((i) => i.kind == LiveKind.permission);
    c.answerPermission(ask, true);
    expect(sent.last['agentId'], _b);
  });

  test("an agent's post isn't taken for another's streamed text", () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_text(id, _a, 0, 'Done.', 'pa'))
      ..debugFrame(_post(_a, 'pa', 'Done.'))
      ..debugFrame(_post(_b, 'pb', 'Done.'));
    final replies = c.items.where((i) => i.kind == LiveKind.agent).toList();
    expect(replies.map((i) => i.agentId), [_a, _b]);
  });

  test("an agent-started turn streams in a lane of its own without ending the person's", () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_ack(id, _a))
      ..debugFrame(_ack(id, _b))
      ..debugFrame(_done(id, _b))
      ..debugFrame(_text('peer-turn', _b, 0, '@A over to you', 'pp'))
      ..debugFrame(_done('peer-turn', _b));
    expect(c.busy, isTrue, reason: "A hasn't answered yet");
    expect(c.lanes.where((l) => l.turnId == 'peer-turn').single.done, isTrue);
    c.debugFrame(_done(id, _a));
    expect(c.busy, isFalse);
  });

  test("an agent-started lane that outlives the person's turn keeps its rows", () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.send('hello');
    final id = _turn(sent)['turnId'] as String;
    c
      ..debugFrame(_text(id, _a, 0, 'A', 'pa'))
      ..debugFrame(_text(id, _b, 0, 'B', 'pb'))
      ..debugFrame(_text('peer-turn', _b, 0, 'still', 'pp'))
      ..debugFrame(_done(id, _a))
      ..debugFrame(_done(id, _b));
    expect(c.busy, isFalse);
    expect(c.streaming, isTrue);
    c.dropSettled();
    c.debugFrame(_text('peer-turn', _b, 1, ' going', 'pp'));
    expect(c.items.where((i) => i.kind == LiveKind.agent).map((i) => i.text), contains('still going'));
    c.debugFrame(_done('peer-turn', _b));
    c.dropSettled();
    expect(c.items, isEmpty);
  });

  test('a lost connection ends the lanes of turns agents started', () {
    final sent = <Map<String, dynamic>>[];
    final c = _chat(sent)..debugFrame(_ready([_a, _b]));
    c.debugFrame(_text('peer-turn', _b, 0, 'x', 'pp'));
    expect(c.streaming, isTrue);
    c.debugClosed();
    expect(c.streaming, isFalse);
  });

  group('reconnecting mid-turn in a room', () {
    void reconnect(ChatController c, List<Map<String, dynamic>> sent) {
      c.debugClosed();
      c.debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));
      c.debugFrame(_ready([_a, _b]));
    }

    String resumed(String? turnId, String agent, {bool accepted = true, String? reason}) => jsonEncode({
          'type': 'resumed',
          'ack': {'accepted': accepted, 'turnId': ?turnId, 'agentId': agent, 'reason': ?reason}
        });

    List<Map<String, dynamic>> resumes(List<Map<String, dynamic>> sent) =>
        sent.where((m) => m['type'] == 'resume').toList();

    test('each lane resumes from its own last output', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('go');
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b))
        ..debugFrame(_text(id, _a, 0, 'A', 'pa'))
        ..debugFrame(_text(id, _a, 1, 'A', 'pa'))
        ..debugFrame(_text(id, _b, 0, 'B', 'pb'));
      reconnect(c, sent);
      expect(resumes(sent).map((m) => (m['agentId'], m['generation'], m['afterIndex'])), [(_a, 1, 1), (_b, 1, 0)]);
      c
        ..debugFrame(resumed(id, _a))
        ..debugFrame(resumed(id, _b))
        ..debugFrame(_text(id, _b, 1, '!', 'pb'))
        ..debugFrame(_text(id, _b, 0, 'B', 'pb'));
      expect(c.items.where((i) => i.agentId == _b && i.kind == LiveKind.agent).single.text, 'B!',
          reason: 'a replayed index is applied once');
      expect(c.busy, isTrue);
      c
        ..debugFrame(_done(id, _a))
        ..debugFrame(_done(id, _b));
      expect(c.busy, isFalse);
    });

    test('back in front after a while: the socket is rebuilt and a turn that ended meanwhile is found over', () async {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.conversationId = 'c';
      var reopened = 0;
      c.debugReopen = () async {
        reopened++;
        c.debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));
      };
      c.send('@A go');
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b))
        ..debugFrame(_done(id, _b));
      expect(c.busy, isTrue, reason: 'A is thinking');

      // A short trip away changes nothing.
      c.foreground(const Duration(seconds: 5));
      expect(reopened, 0);

      // Suspended long enough for the socket to have died silently, with A's done never arriving on it.
      c.foreground(const Duration(minutes: 3));
      expect(reopened, 1);
      await Future<void>.delayed(Duration.zero);
      c.debugFrame(_ready([_a, _b]));
      expect(resumes(sent).map((m) => m['agentId']), [_a]);
      // The daemon replays A's done, or holds no stream any more: either way the lane ends.
      c.debugFrame(resumed(id, _a, accepted: false, reason: 'stream_not_found'));
      expect(c.busy, isFalse);
      expect(c.lanes.every((l) => l.done), isTrue);
      expect(c.note, isNull, reason: 'an answered turn that is over needs no note');
    });

    test("one lane that can't resume ends alone, with a note naming its agent", () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('go');
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b));
      reconnect(c, sent);
      c
        ..debugFrame(resumed(id, _a))
        ..debugFrame(resumed(id, _b, accepted: false, reason: 'stream_cursor_invalid'));
      expect(c.busy, isTrue);
      expect((c.note?.kind, c.note?.agentId), (ComposerNoteKind.turnLost, _b));
      c.debugFrame(_done(id, _a));
      expect(c.busy, isFalse);
    });

    test('a lane another device resumed goes on from there; one whose start is gone is waited for', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      String attached(String agent, {String? turnId, int? generation, String? reason}) => jsonEncode({
            'type': 'attached',
            'ack': {
              'accepted': reason == null,
              'agentId': agent,
              'turnId': ?turnId,
              'generation': ?generation,
              'reason': ?reason,
            }
          });
      c.send('go');
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b));
      reconnect(c, sent);
      c
        ..debugFrame(resumed(id, _a, accepted: false, reason: 'stream_stale'))
        ..debugFrame(attached(_a, turnId: id, generation: 5))
        ..debugFrame(resumed(id, _b, accepted: false, reason: 'stream_gap'))
        ..debugFrame(attached(_b, turnId: id, reason: 'stream_gap'));
      expect(resumes(sent).last, containsPair('generation', 6));
      expect((c.busy, c.note), (true, null));
      c
        ..debugFrame(resumed(id, _a))
        ..debugFrame(_done(id, _a));
      expect(c.busy, isTrue, reason: 'the other agent still writes');
      c.debugFrame(attached(_b, reason: 'stream_not_found'));
      expect((c.busy, c.note), (false, null));
      c.dispose();
    });

    testWidgets('another turn that can only be waited for is still asked about once the first is done', (tester) async {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)
        ..attachOnReady = true
        ..debugFrame(_ready([_a, _b]));
      String attached(String agent, {String? turnId, int? generation, String? reason}) => jsonEncode({
            'type': 'attached',
            'ack': {
              'accepted': reason == null,
              'agentId': agent,
              'turnId': ?turnId,
              'generation': ?generation,
              'reason': ?reason,
            }
          });
      Iterable<Object?> asked() => sent.where((m) => m['type'] == 'attach').map((m) => m['agentId']);
      expect(asked(), [_a, _b]);
      c
        ..debugFrame(attached(_a, turnId: 'ta', generation: 1))
        ..debugFrame(attached(_b, turnId: 'tb', reason: 'stream_gap'))
        ..debugFrame(resumed('ta', _a))
        ..debugFrame(_done('ta', _a));
      expect(c.lanes.where((l) => !l.done).map((l) => l.agentId), [_b]);
      await tester.pump(const Duration(seconds: 6));
      expect(asked(), [_a, _b, _b]);
      c.debugFrame(attached(_b, reason: 'stream_not_found'));
      expect(c.lanes.where((l) => !l.done), isEmpty);
      expect((c.busy, c.streaming, c.note), (false, false, null));
      await tester.pump(const Duration(seconds: 30));
      expect(asked(), hasLength(3));
      c.dispose();
    });

    test('a turn no agent answered is sent again; a busy copy is resumed and, with no stream, was refused', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('go');
      final first = _turn(sent);
      final id = first['turnId'] as String;
      reconnect(c, sent);
      expect(sent.last, first, reason: 'the same frame, mentions included');
      expect(resumes(sent), isEmpty);
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b, accepted: false, reason: 'busy'));
      expect(resumes(sent).single['agentId'], _b);
      c.debugFrame(resumed(null, _b, accepted: false, reason: 'stream_not_found'));
      expect((c.note?.kind, c.note?.agentId), (ComposerNoteKind.turnBusy, _b));
      expect(c.busy, isTrue, reason: 'A took the copy');
    });

    test('resync resumes only the agents it names, and "not now" keeps the lane', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('go');
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_ack(id, _a))
        ..debugFrame(_ack(id, _b))
        ..debugFrame(jsonEncode({
          'type': 'resync',
          'agentIds': [_b]
        }));
      expect(resumes(sent).single['agentId'], _b);
      c.debugFrame(resumed(null, _b, accepted: false, reason: 'no_agent'));
      expect((c.busy, c.note), (true, null));
      expect(c.lanes.every((l) => !l.done), isTrue);
    });
  });

  group('opening a conversation mid-reply', () {
    String attached(String agent, {String? turnId, int? generation, String? reason}) => jsonEncode({
          'type': 'attached',
          'ack': {
            'accepted': turnId != null,
            'agentId': agent,
            'turnId': ?turnId,
            'generation': ?generation,
            'reason': ?reason,
          }
        });

    test('asks each agent and picks up the reply still being written', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a, _b]));
      expect(sent.map((m) => (m['type'], m['agentId'])), [('attach', _a), ('attach', _b)]);
      c
        ..debugFrame(attached(_a, reason: 'stream_not_found'))
        ..debugFrame(attached(_b, turnId: 'running', generation: 3));
      expect(c.busy, isTrue);
      expect(sent.last, {'type': 'resume', 'turnId': 'running', 'agentId': _b, 'generation': 4, 'afterIndex': -1});
      c
        ..debugFrame(jsonEncode({
          'type': 'resumed',
          'ack': {'accepted': true, 'turnId': 'running', 'agentId': _b}
        }))
        ..debugFrame(_text('running', _b, 0, 'half', 'pb'))
        ..debugFrame(_done('running', _b));
      expect(c.items.single.text, 'half');
      expect(c.busy, isFalse);
      c.debugFrame(_ready([_a, _b]));
      expect(sent.where((m) => m['type'] == 'attach'), hasLength(2), reason: 'asked once');
    });

    test("two agents writing different turns are both picked up, and both resume after a reconnect", () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a, _b]));
      c
        ..debugFrame(attached(_a, turnId: 'turn-a', generation: 1))
        ..debugFrame(attached(_b, turnId: 'turn-b', generation: 5));
      final resumes = sent.where((m) => m['type'] == 'resume').toList();
      expect(resumes.map((m) => (m['turnId'], m['agentId'], m['generation'])),
          [('turn-a', _a, 2), ('turn-b', _b, 6)]);
      c
        ..debugFrame(_text('turn-a', _a, 0, 'from A', 'pa'))
        ..debugFrame(_text('turn-b', _b, 0, 'from B', 'pb'));
      expect(c.items.map((i) => i.text), ['from A', 'from B']);

      c.debugClosed();
      c.debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));
      c.debugFrame(_ready([_a, _b]));
      final again = sent.where((m) => m['type'] == 'resume').skip(2).toList();
      expect(again.map((m) => (m['turnId'], m['agentId'], m['afterIndex'])),
          [('turn-a', _a, 0), ('turn-b', _b, 0)]);
      expect(sent.where((m) => m['type'] == 'attach'), hasLength(2), reason: 'the probe is asked once');

      c.debugFrame(_done('turn-a', _a));
      expect(c.busy, isFalse);
      expect(c.streaming, isTrue, reason: "B's turn goes on");
      c.debugFrame(_done('turn-b', _b));
      expect(c.streaming, isFalse);
    });

    test("resync resumes a lane picked up on open, before and after the person's turn ends", () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a, _b]));
      c
        ..debugFrame(attached(_a, turnId: 'turn-a', generation: 1))
        ..debugFrame(attached(_b, turnId: 'turn-b', generation: 1))
        ..debugFrame(jsonEncode({'type': 'resumed', 'ack': {'accepted': true, 'turnId': 'turn-a', 'agentId': _a}}))
        ..debugFrame(jsonEncode({'type': 'resumed', 'ack': {'accepted': true, 'turnId': 'turn-b', 'agentId': _b}}));
      String resync() => jsonEncode({
            'type': 'resync',
            'agentIds': [_b]
          });
      List<Map<String, dynamic>> resumesOfB() =>
          sent.where((m) => m['type'] == 'resume' && m['agentId'] == _b).toList();
      c.debugFrame(resync());
      expect(resumesOfB().map((m) => (m['turnId'], m['generation'])), [('turn-b', 2), ('turn-b', 3)]);
      c
        ..debugFrame(jsonEncode({'type': 'resumed', 'ack': {'accepted': true, 'turnId': 'turn-b', 'agentId': _b}}))
        ..debugFrame(_done('turn-a', _a));
      expect(c.busy, isFalse);
      c.debugFrame(resync());
      expect(resumesOfB().last['generation'], 4, reason: "B's lane is resumed after A's turn ended too");
    });

    test('a single-agent chat resumes the turn it finds', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a]));
      c.debugFrame(attached(_a, turnId: 'running', generation: 1));
      expect(c.busy, isTrue);
      expect(sent.last['type'], 'resume');
      expect(sent.last['generation'], 2);
      expect(sent.last['afterIndex'], -1);
    });

    test('a relay without attach answers an error that is not a failure', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a, _b]));
      c.debugFrame(jsonEncode({'type': 'error', 'message': 'unrecognized frame'}));
      expect((c.busy, c.error), (false, null));
      c.send('hi');
      expect(c.busy, isTrue);
    });

    test("once every agent answered the probe, a later error is the turn's", () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready([_a]));
      c.debugFrame(attached(_a, reason: 'stream_not_found'));
      c.debugFrame(jsonEncode({'type': 'error', 'message': 'boom'}));
      expect(c.error, isNotNull);
    });
  });
}
