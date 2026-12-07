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
}
