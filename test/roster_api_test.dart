import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/frames.dart';
import 'package:flutter_test/flutter_test.dart';

// Real sockets: no widget tests in this file (they stub every HttpClient).
const _conv = '7d1e0c55-1b2a-4c3d-9e8f-0a1b2c3d4e5f';
const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';
const _c = '0b6f3a52-9d2e-4c1b-8f7a-5e4d3c2b1a09';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

Map<String, Object?> _participants(List<String> ids) => {
      'participants': [
        for (final (i, id) in ids.indexed) {'agentId': id, if (i == 0) 'primary': true}
      ]
    };

/// A local CP and relay: mints grants, opens sockets that answer `ready` with the roster, and adds or removes agents.
class _Server {
  late HttpServer server;
  final mints = <Map<String, dynamic>>[];
  final calls = <(String, String, Map<String, dynamic>)>[];
  final sockets = <WebSocket>[];
  final closed = <int>{};
  final roster = [_a];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path == '/webchat') {
        final ws = await WebSocketTransformer.upgrade(req);
        final i = sockets.length;
        sockets.add(ws);
        ws.listen((_) {}, onDone: () => closed.add(i));
        ws.add(jsonEncode({'type': 'ready', 'conversationId': _conv, ..._participants(roster), 'features': <String>[]}));
        return;
      }
      final text = await utf8.decoder.bind(req).join();
      final body = text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>;
      final path = req.uri.path;
      req.response.headers.contentType = ContentType.json;
      const agents = '/v1/orgs/o/webchat/conversations/$_conv/agents';
      if (path == '/v1/orgs/o/webchat/conversations/token') {
        mints.add(body);
        req.response.write(jsonEncode({
          'protocol': 'legacy',
          'token': 't',
          'relayUrl': 'http://127.0.0.1:${server.port}',
          'conversationId': _conv,
          'expiresAt': '2026-12-07T00:05:00.000Z',
        }));
      } else if (path == agents && req.method == 'POST') {
        calls.add((req.method, path, body));
        if (body['agentId'] == _c) {
          req.response.statusCode = 409;
          req.response.write(jsonEncode({'statusCode': 409, 'message': 'conversation is full'}));
        } else {
          if (!roster.contains(body['agentId'])) roster.add(body['agentId'] as String);
          req.response.write(jsonEncode(_participants(roster)));
        }
      } else if (path.startsWith('$agents/') && req.method == 'DELETE') {
        calls.add((req.method, path, body));
        roster.remove(path.split('/').last);
        req.response.write(jsonEncode(_participants(roster)));
      } else {
        req.response.statusCode = 404;
        req.response.write('{}');
      }
      await req.response.close();
    });
  }

  ApiClient get client => ApiClient('http://127.0.0.1:${server.port}/v1', _Tokens());
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 250 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(ok(), isTrue);
}

void main() {
  group('api and controller', () {
    late _Server s;
    setUp(() async {
      s = _Server();
      await s.start();
    });
    tearDown(() => s.server.close(force: true));

    test('add and remove name the conversation and agent, and answer with the roster', () async {
      final added = await s.client.addConversationAgent('o', _conv, _b);
      expect(s.calls.last.$1, 'POST');
      expect(s.calls.last.$2, '/v1/orgs/o/webchat/conversations/$_conv/agents');
      expect(s.calls.last.$3, {'agentId': _b});
      expect(added.map((p) => p.agentId), [_a, _b]);
      expect(added.map((p) => p.primary), [true, false]);
      final left = await s.client.removeConversationAgent('o', _conv, _b);
      expect(s.calls.last.$1, 'DELETE');
      expect(s.calls.last.$2, '/v1/orgs/o/webchat/conversations/$_conv/agents/$_b');
      expect(left.map((p) => p.agentId), [_a]);
      await expectLater(
          s.client.addConversationAgent('o', _conv, _c),
          throwsA(isA<ApiException>()
              .having((e) => e.status, 'status', 409)
              .having((e) => e.message, 'message', 'conversation is full')));
    });

    test('between turns the chat rebuilds its socket and takes the new roster, without counting it lost', () async {
      final chat = ChatController(client: s.client, orgId: 'o', agentId: _a, conversationId: _conv);
      addTearDown(chat.dispose);
      await chat.connect();
      await _until(() => chat.conn == ChatConn.ready);
      expect(chat.roster.map((p) => p.agentId), [_a]);
      final next = await s.client.addConversationAgent('o', _conv, _b);
      final ok =
          await chat.changeRoster([for (final p in next) Participant(p.agentId, primary: p.primary)], notice: 'Added beta');
      expect(ok, isTrue);
      expect(chat.roster.map((p) => p.agentId), [_a, _b], reason: 'optimistic, before the new ready');
      await _until(() => s.sockets.length == 2 && chat.conn == ChatConn.ready);
      expect(s.mints.length, 2);
      expect(s.mints.last['conversationId'], _conv, reason: 'the same conversation, on a fresh grant');
      await _until(() => s.closed.contains(0));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(chat.conn, ChatConn.ready, reason: 'closing the old socket is not a lost connection');
      expect(chat.note, isNull);
      expect(chat.multi, isTrue);
      expect(chat.items.last.kind, LiveKind.notice);
      expect(chat.items.last.text, 'Added beta');
    });

    test('the socket is not rebuilt while a turn runs', () async {
      final sent = <String>[];
      final chat = ChatController(client: s.client, orgId: 'o', agentId: _a, conversationId: _conv)
        ..debugConnect(sent.add)
        ..send('hello');
      addTearDown(chat.dispose);
      expect(chat.busy, isTrue);
      expect(chat.idle, isFalse);
      expect(await chat.reconnect(), isFalse);
      expect(s.mints, isEmpty);
    });
  });

}
