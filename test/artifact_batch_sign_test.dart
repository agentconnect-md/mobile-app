import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'test-token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => false;
}

const _id = '0b6d1d55-5f43-4c8e-9a51-2f0a8f5b1c3d';

/// The single and batch signing routes (member and share link) and a bucket on one local port. Each signature is
/// numbered; the bucket refuses those listed in [refused].
class _Server {
  late HttpServer server;
  final singles = <String>[];
  final batches = <List<String>>[];
  final shareBodies = <Map<String, dynamic>>[];
  final refused = <String>{};
  int batchStatus = 200;
  Duration life = const Duration(minutes: 30);
  int _sig = 0;

  String get base => 'http://127.0.0.1:${server.port}';
  ApiClient get client => ApiClient('$base/v1', _Tokens());

  Map<String, Object?> _signed(String path) => {
        'path': path,
        'sha256': 'a' * 64,
        'bytes': 5,
        'mediaType': 'text/plain',
        'url': '$base/bucket/${Uri.encodeComponent(path)}?sig=${++_sig}',
        'expiresAt': DateTime.now().toUtc().add(life).toIso8601String(),
      };

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      final path = req.uri.path;
      Future<void> json(Object? body, [int status = 200]) async {
        res.statusCode = status;
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(body));
        await res.close();
      }

      if (path == '/v1/orgs/o/artifacts/$_id/revisions/2/file') {
        final p = req.uri.queryParameters['path']!;
        singles.add(p);
        return json(_signed(p));
      }
      if (path == '/v1/orgs/o/artifacts/$_id/revisions/2/files/sign' && req.method == 'POST') {
        final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        final paths = (body['paths'] as List).cast<String>();
        batches.add(paths);
        if (batchStatus != 200) return json({'code': 'NOT_FOUND'}, batchStatus);
        return json({'files': [for (final p in paths) _signed(p)]});
      }
      if (path == '/v1/artifact-shares/file' && req.method == 'POST') {
        final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        singles.add(body['path'] as String);
        return json(_signed(body['path'] as String));
      }
      if (path == '/v1/artifact-shares/files' && req.method == 'POST') {
        final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
        shareBodies.add(body);
        final paths = (body['paths'] as List).cast<String>();
        batches.add(paths);
        if (batchStatus != 200) return json({'code': 'ARTIFACT_SHARE_MEMBERS_ONLY'}, batchStatus);
        return json({'files': [for (final p in paths) _signed(p)]});
      }
      if (path.startsWith('/bucket/')) {
        if (refused.remove(req.uri.queryParameters['sig'])) {
          res.statusCode = 403;
          return res.close();
        }
        res.add(utf8.encode('hello'));
        return res.close();
      }
      res.statusCode = 404;
      await res.close();
    });
  }
}

void main() {
  late _Server s;
  setUp(() async {
    RevisionSigner.debugReset();
    s = _Server();
    await s.start();
  });
  tearDown(() => s.server.close(force: true));

  List<String> paths(int n) => [for (var i = 0; i < n; i++) 'f$i.txt'];

  ArtifactFiles member(List<String> manifest, {DateTime Function()? now}) {
    final c = s.client;
    final files = ArtifactFiles(
      client: c,
      orgId: 'o',
      artifactId: _id,
      revision: 2,
      signer: now == null
          ? null
          : RevisionSigner(
              (p) => c.artifactFileUrl('o', _id, 2, p),
              batch: (ps) => c.signArtifactFiles('o', _id, 2, ps),
              now: now,
            ),
    );
    files.signer.manifest(manifest);
    return files;
  }

  test('the first read signs the manifest in one request, in manifest order, and later reads reuse it', () async {
    final files = member(paths(5));
    final a = await files.sign('f3.txt');
    expect(s.batches, [paths(5)]);
    expect(s.singles, isEmpty);
    expect(a.url.queryParameters['sig'], '4');
    final b = await files.sign('f0.txt');
    expect(b.url.queryParameters['sig'], '1');
    expect(s.batches, hasLength(1));
    expect(s.singles, isEmpty);
  });

  test('a large manifest is signed in chunks of 200, each on its first read', () async {
    final files = member(paths(450));
    await Future.wait([files.sign('f0.txt'), files.sign('f1.txt')]);
    expect(s.batches.map((b) => b.length), [200]);
    await files.sign('f449.txt');
    expect(s.batches.map((b) => b.length), [200, 50]);
    expect(s.batches.last.first, 'f400.txt');
    await files.sign('f250.txt');
    expect(s.batches.map((b) => b.length), [200, 50, 200]);
    expect(s.singles, isEmpty);
  });

  test('a URL within a minute of its expiry is signed again singly', () async {
    var now = DateTime.now();
    final files = member(paths(3), now: () => now);
    await files.sign('f1.txt');
    now = now.add(const Duration(minutes: 29, seconds: 1));
    final again = await files.sign('f1.txt');
    expect(s.batches, hasLength(1));
    expect(s.singles, ['f1.txt']);
    expect(again.url.queryParameters['sig'], '4');
  });

  test('a reused URL the store refuses with 403 is signed again once and the read retried', () async {
    final files = member(paths(3));
    s.refused.add('2');
    final r = await files.head('f1.txt', max: 64);
    expect(utf8.decode(r.bytes), 'hello');
    expect(s.batches, hasLength(1));
    expect(s.singles, ['f1.txt']);
    await files.dispose();
  });

  for (final status in [404, 405]) {
    test('a CP without the batch route ($status) signs singly from then on', () async {
      s.batchStatus = status;
      final files = member(paths(450));
      await files.sign('f0.txt');
      await files.sign('f449.txt');
      await files.sign('f1.txt');
      expect(s.batches, hasLength(1));
      expect(s.singles, ['f0.txt', 'f449.txt', 'f1.txt']);
    });
  }

  test('a single-file revision signs singly', () async {
    final files = member(['only.txt']);
    await files.sign('only.txt');
    expect(s.batches, isEmpty);
    expect(s.singles, ['only.txt']);
  });

  test('fresh signs singly even when a batch URL is usable', () async {
    final files = member(paths(2));
    await files.sign('f0.txt');
    await files.sign('f0.txt', fresh: true);
    expect(s.singles, ['f0.txt']);
  });

  test('readers of one revision share its batch signature', () async {
    final c = s.client;
    final a = ArtifactFiles(client: c, orgId: 'o', artifactId: _id, revision: 2);
    a.signer.manifest(paths(3));
    await a.sign('f0.txt');
    final b = ArtifactFiles(client: c, orgId: 'o', artifactId: _id, revision: 2);
    await b.sign('f2.txt');
    expect(s.batches, hasLength(1));
    expect(s.singles, isEmpty);
  });

  group('a share link', () {
    ArtifactFiles shared(List<String> manifest) {
      final c = s.client;
      final files = ArtifactFiles.signedBy(
        RevisionSigner(
          (p) => c.sharedArtifactFileUrl('tok', p, revision: 2),
          batch: (ps) => c.signSharedArtifactFiles('tok', ps, revision: 2),
        ),
        artifactId: _id,
        revision: 2,
      );
      files.signer.manifest(manifest);
      return files;
    }

    test('batch-signs through /artifact-shares/files with its token and revision', () async {
      final files = shared(paths(3));
      await files.sign('f2.txt');
      await files.sign('f0.txt');
      expect(s.shareBodies, [
        {'token': 'tok', 'paths': paths(3), 'revision': 2},
      ]);
      expect(s.singles, isEmpty);
    });

    test('a refusal leaves the read to sign singly, which reports it; a later read asks for the batch again', () async {
      s.batchStatus = 409;
      final files = shared(paths(3));
      await files.sign('f2.txt');
      expect(s.singles, ['f2.txt']);
      s.batchStatus = 200;
      await files.sign('f1.txt');
      await files.sign('f0.txt');
      expect(s.batches, hasLength(2));
      expect(s.singles, ['f2.txt']);
    });
  });
}
