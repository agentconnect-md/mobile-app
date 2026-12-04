import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/edit.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_edit_test.dart' show forkId, forkJson;
import 'artifacts_test.dart' show id;

// `createArtifactFork` over a real socket (widget tests' bindings answer every HTTP request with 400).

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

void main() {
  group('forkArtifact on the wire', () {
    late HttpServer server;
    final bodies = <Object?>[];
    var answer = <String, Object?>{};
    var status = 201;

    setUp(() async {
      bodies.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        bodies.add(jsonDecode(await utf8.decodeStream(req)));
        req.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(answer));
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    ApiClient client() => ApiClient('http://127.0.0.1:${server.port}/v1', _Tokens());

    test('sends the revision and key, and reads the fork, its path and agent', () async {
      status = 201;
      answer = forkJson(agentId: 'a-9');
      final f = await client().forkArtifact('org', id, revision: 2, idempotencyKey: 'k-12345678');
      expect(bodies.single, {'revision': 2, 'idempotencyKey': 'k-12345678'});
      expect(f.artifact.id, forkId);
      expect(f.artifact.latestRevision, 1);
      expect(f.agentId, 'a-9');
      expect(f.linkPath, '/org/artifacts/$forkId');
      await client().forkArtifact('org', id, revision: 2, agentId: 'a-2', idempotencyKey: 'k-12345678');
      expect(bodies.last, {'revision': 2, 'agentId': 'a-2', 'idempotencyKey': 'k-12345678'});
    });

    test("a refusal carries its code and details' reason", () async {
      status = 409;
      answer = {
        'statusCode': 409,
        'code': 'ARTIFACT_FORK_AGENT_REQUIRED',
        'message': 'pick an agent',
        'details': {'reason': 'agent-deleted'},
      };
      final e = await client()
          .forkArtifact('org', id, revision: 3, idempotencyKey: 'k-12345678')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(e, isA<ApiException>());
      expect(forkRefusal(e!).pick, ArtifactForkReason.agentDeleted);
    });
  });
}
