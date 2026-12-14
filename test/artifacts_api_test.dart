import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifacts_test.dart' show artifactJson, id, revisionJson;

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'test-token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

/// A CP and a bucket on one local port. The bucket answers Range requests and checks a signature the CP hands
/// out; [expired] makes it refuse the first signature it sees (a URL past its 30 minutes).
class _Server {
  late HttpServer server;
  final requests = <String>[];
  final bucketAuth = <String?>[];
  int signed = 0;
  bool expired = false;
  int artifactStatus = 200;
  String? artifactCode;
  int latest = 3;
  final restoreBodies = <Object?>[];
  final body = utf8.encode(List.generate(4000, (i) => 'line $i').join('\n'));

  String get base => 'http://127.0.0.1:${server.port}';
  ApiClient get client => ApiClient('$base/v1', _Tokens());

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      requests.add('${req.method} ${req.uri}');
      final res = req.response;
      Future<void> json(Object? body, [int status = 200]) async {
        res.statusCode = status;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(body));
        await res.close();
      }

      if (path == '/v1/runtime-config') {
        return json({
          'schemaVersion': '1',
          'artifacts': {'enabled': true, 'contentDomain': 'content.example.test'},
        });
      }
      if (path == '/v1/orgs/o/sessions/s-1/artifacts') {
        return json({
          'artifacts': [
            {...artifactJson(latest: latest), 'revisions': null, 'latest': revisionJson(latest)},
          ],
          'nextCursor': req.uri.queryParameters['cursor'] == null ? 'c2' : null,
        });
      }
      if (path == '/v1/orgs/o/artifacts/$id') {
        if (artifactStatus != 200) {
          return json({'statusCode': artifactStatus, 'code': ?artifactCode, 'message': 'no'}, artifactStatus);
        }
        return json(artifactJson(latest: latest, kept: [for (var n = latest; n >= 1; n--) n]));
      }
      if (path == '/v1/orgs/o/artifacts/$id/revisions/2') {
        return json({
          ...revisionJson(2, entry: 'notes.txt', type: 'text/plain', bytes: body.length),
          'artifactId': id,
          'latestRevision': latest,
          'manifest': {
            'entry': 'notes.txt',
            'files': [
              {'path': 'notes.txt', 'sha256': 'x', 'bytes': body.length, 'mediaType': 'text/plain'},
            ],
          },
        });
      }
      if (path == '/v1/orgs/o/artifacts/$id/revisions/2/restore') {
        restoreBodies.add(jsonDecode(await utf8.decoder.bind(req).join()));
        return json({
          ...artifactJson(latest: 4, kept: [4, 3, 2, 1]),
          'permissions': {'restore': true},
          'restoredRevision': 4,
        }, restoreBodies.length == 1 ? 201 : 200);
      }
      if (path == '/v1/orgs/o/artifacts/$id/revisions/2/file') {
        signed++;
        return json({
          'path': req.uri.queryParameters['path'],
          'sha256': 'x',
          'bytes': body.length,
          'mediaType': 'text/plain',
          'url': '$base/bucket/notes.txt?sig=$signed',
          'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 30)).toIso8601String(),
        });
      }
      if (path == '/bucket/notes.txt') {
        bucketAuth.add(req.headers.value(HttpHeaders.authorizationHeader));
        if (expired && req.uri.queryParameters['sig'] == '1') {
          res.statusCode = 403;
          await res.close();
          return;
        }
        final range = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(req.headers.value(HttpHeaders.rangeHeader) ?? '');
        if (range != null) {
          final start = int.parse(range.group(1)!);
          final end = int.parse(range.group(2)!).clamp(0, body.length - 1);
          res.statusCode = 206;
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${body.length}');
          res.add(body.sublist(start, end + 1));
        } else {
          res.contentLength = body.length;
          res.add(body);
        }
        await res.close();
        return;
      }
      await json({'statusCode': 404, 'message': 'not found'}, 404);
    });
  }
}

void main() {
  late _Server s;
  setUp(() async {
    s = _Server();
    await s.start();
    ArtifactsAvailability.debugSet(s.client.apiBase, null);
  });
  tearDown(() => s.server.close(force: true));

  test('the client reads the artifact routes', () async {
    final c = s.client;
    expect((await c.runtimeConfig()).artifactsEnabled, isTrue);
    final page = await c.sessionArtifacts('o', 's-1');
    expect(page.artifacts.single.title, 'Q4 sales dashboard');
    expect(page.artifacts.single.latest!.number, 3);
    expect(page.nextCursor, 'c2');
    expect((await c.sessionArtifacts('o', 's-1', cursor: 'c2')).nextCursor, isNull);
    expect(s.requests, contains('GET /v1/orgs/o/sessions/s-1/artifacts?limit=25&cursor=c2'));
    final a = await c.artifact('o', id);
    expect(a.revisions!.map((r) => r.number), [3, 2, 1]);
    final rev = await c.artifactRevision('o', id, 2);
    expect(rev.entry, 'notes.txt');
    final url = await c.artifactFileUrl('o', id, 2, 'notes.txt');
    expect(url.url.path, '/bucket/notes.txt');
    expect(s.requests.last, 'GET /v1/orgs/o/artifacts/$id/revisions/2/file?path=notes.txt');
  });

  test('availability is asked once per server', () async {
    expect(ArtifactsAvailability.known(s.client.apiBase), isNull);
    expect(await ArtifactsAvailability.of(s.client), isTrue);
    expect(await ArtifactsAvailability.of(s.client), isTrue);
    expect(s.requests.where((r) => r.contains('runtime-config')), hasLength(1));
    expect(ArtifactsAvailability.known(s.client.apiBase), isTrue);
  });

  test('restore POST reads the same revision from a 201 and its 200 replay', () async {
    final client = s.client;
    for (var i = 0; i < 2; i++) {
      final restored = await client.restoreArtifactRevision('o', id, 2, baseRevision: 3, idempotencyKey: 'one-restore');
      expect(restored.restoredRevision, 4);
      expect(restored.artifact.latestRevision, 4);
      expect(restored.artifact.permissions!.restore, isTrue);
      expect(restored.artifact.revisions!.map((r) => r.number), [4, 3, 2, 1]);
    }
    expect(s.requests, List.filled(2, 'POST /v1/orgs/o/artifacts/$id/revisions/2/restore'));
    expect(s.restoreBodies, List.filled(2, {'baseRevision': 3, 'idempotencyKey': 'one-restore'}));
  });

  test('a text entry reads only its first part, with a Range request and no app credentials', () async {
    final files = ArtifactFiles(client: s.client, orgId: 'o', artifactId: id, revision: 2);
    final r = await files.head('notes.txt', max: 1024);
    expect(r.bytes, hasLength(1024));
    expect(r.truncated, isTrue);
    expect(utf8.decode(r.bytes).startsWith('line 0\nline 1'), isTrue);
    final all = await files.head('notes.txt', max: s.body.length + 10);
    expect(all.truncated, isFalse);
    expect(all.bytes, hasLength(s.body.length));
    // The signature is reused while it lasts, and the store never sees the bearer token.
    expect(s.signed, 1);
    expect(s.bucketAuth, everyElement(isNull));
    await files.dispose();
  });

  test('an expired signature is signed again once and the read retried', () async {
    s.expired = true;
    final files = ArtifactFiles(client: s.client, orgId: 'o', artifactId: id, revision: 2);
    final r = await files.head('notes.txt', max: 64);
    expect(r.bytes, hasLength(64));
    expect(s.signed, 2);
    await files.dispose();
  });

  test('a download streams to a temporary file that is deleted afterwards', () async {
    final files = ArtifactFiles(client: s.client, orgId: 'o', artifactId: id, revision: 2);
    var progress = 0;
    final f = await files.download('notes.txt', onProgress: (n, _) => progress = n);
    expect(f.path.endsWith('/notes.txt'), isTrue);
    expect(await f.length(), s.body.length);
    expect(progress, s.body.length);
    await files.dispose();
    expect(f.existsSync(), isFalse);
    expect(f.parent.existsSync(), isFalse);
  });

  test('a cancelled download leaves no file behind', () async {
    final files = ArtifactFiles(client: s.client, orgId: 'o', artifactId: id, revision: 2);
    await expectLater(files.download('notes.txt', cancel: Future.value()), throwsA(isA<DownloadCancelled>()));
    await files.dispose();
  });

  group('the session cache', () {
    setUp(ArtifactCache.debugReset);

    test('one read per artifact; a newer card reads again', () async {
      final client = s.client;
      final cache = ArtifactCache.of(client, 'o', 's-1');
      expect(identical(cache, ArtifactCache.of(client, 'o', 's-1')), isTrue);
      expect(identical(cache, ArtifactCache.of(client, 'o', 's-2')), isFalse);
      expect(cache.lookup(id).state, ArtifactLookupState.loading);
      cache.lookup(id, minRevision: 2);
      await cache.refresh(id);
      expect(s.requests.where((r) => r == 'GET /v1/orgs/o/artifacts/$id'), hasLength(1));
      expect(cache.lookup(id, minRevision: 3).artifact!.latestRevision, 3);
      expect(s.requests.where((r) => r == 'GET /v1/orgs/o/artifacts/$id'), hasLength(1));

      // A card for r4 arrives: read again, and every card of the artifact sees it.
      s.latest = 4;
      var heard = 0;
      cache.addListener(() => heard++);
      cache.lookup(id, minRevision: 4);
      await cache.refresh(id);
      expect(cache.lookup(id).artifact!.latestRevision, 4);
      expect(heard, greaterThan(0));
    });

    test('404 is unavailable, 409 ARTIFACTS_NOT_ENABLED is not enabled', () async {
      s.artifactStatus = 404;
      final cache = ArtifactCache.of(s.client, 'o', 's-1');
      await cache.refresh(id);
      expect(cache.lookup(id).state, ArtifactLookupState.unavailable);
      s
        ..artifactStatus = 409
        ..artifactCode = artifactsNotEnabled;
      await cache.refresh(id);
      expect(cache.lookup(id).state, ArtifactLookupState.notEnabled);
      s
        ..artifactStatus = 500
        ..artifactCode = null;
      await cache.refresh(id);
      expect(cache.lookup(id).state, ArtifactLookupState.failed);
    });

    test('a list row does not replace the full revision list', () async {
      final cache = ArtifactCache.of(s.client, 'o', 's-1');
      await cache.refresh(id);
      cache.put(Artifact.fromJson({...artifactJson(), 'revisions': null, 'latest': revisionJson(3)})!);
      expect(cache.lookup(id).artifact!.revisions, isNotNull);
      cache.put(Artifact.fromJson({...artifactJson(latest: 5), 'revisions': null, 'latest': revisionJson(5)})!);
      expect(cache.lookup(id).artifact!.latestRevision, 5);
    });
  });
}
