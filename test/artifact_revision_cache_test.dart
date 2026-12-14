import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/artifacts/revision_cache.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifacts_test.dart' show artifactJson, id, revisionJson;

/// A manifest file with [body]'s real sha256 and length.
ArtifactFile fileOf(String path, List<int> body, {String type = 'text/plain'}) =>
    ArtifactFile(path: path, bytes: body.length, mediaType: type, sha256: sha256.convert(body).toString());

/// Saves [body] as [f] of [revision] the way a read would, through a fetch that writes it.
Future<File?> save(ArtifactRevisionCache c, String owner, int revision, ArtifactFile f, List<int> body) =>
    c.put(owner, id, revision, f, (dest) => dest.writeAsBytes(body));

Map<String, dynamic> revisionBody(int n, List<ArtifactFile> files) => {
      ...revisionJson(n, entry: files.first.path, type: files.first.mediaType),
      'latestRevision': n,
      'manifest': {
        'entry': files.first.path,
        'files': [
          for (final f in files) {'path': f.path, 'sha256': f.sha256, 'bytes': f.bytes, 'mediaType': f.mediaType},
        ],
      },
    };

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'test-token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

void main() {
  late Directory dir;
  var clock = DateTime(2026, 12, 7);
  DateTime now() => clock = clock.add(const Duration(seconds: 1));
  final me = ArtifactRevisionCache.ownerOf(apiBase: 'https://a.example.test/v1', orgId: 'org', userId: 'me');
  final other = ArtifactRevisionCache.ownerOf(apiBase: 'https://a.example.test/v1', orgId: 'org-2', userId: 'me');

  setUp(() async => dir = await Directory.systemTemp.createTemp('artifact-cache-test-'));
  tearDown(() async {
    ArtifactRevisionCache.debugReset();
    await dir.delete(recursive: true);
  });

  ArtifactRevisionCache cache({int cap = artifactCacheCapBytes}) => ArtifactRevisionCache(dir, capBytes: cap, now: now);

  test('offline labels retain inherited access without saving the folder token or mutating the live response', () async {
    final c = cache();
    final general = {'tier': 'link', 'inherited': true, 'linkPath': '/share/folders/secret?artifact=$id'};
    final artifact = {...artifactJson(), 'sharing': {'generalAccess': general}};
    await c.putMeta(me, artifact, revisionBody(1, [fileOf('a.txt', [1])]));
    final saved = await c.read(me, id);
    expect(saved!.artifact.sharing!.generalAccess.inherited, isTrue);
    expect(saved.artifact.sharing!.generalAccess.linkPath, isNull);
    expect(general['linkPath'], isNotNull);
  });

  test('a saved file is checked against the manifest and found again by a later run', () async {
    final body = utf8.encode('# Notes\n');
    final f = fileOf('notes.md', body);
    final c = cache();
    final kept = await save(c, me, 2, f, body);
    expect(await kept!.readAsBytes(), body);
    expect((await c.file(me, id, 2, f))!.path, kept.path);
    // Another revision or another owner is not this copy.
    expect(await c.file(me, id, 3, f), isNull);
    expect(await c.file(other, id, 2, f), isNull);
    final again = cache();
    expect(await (await again.file(me, id, 2, f))!.readAsBytes(), body);
    // A manifest naming other bytes discards it.
    expect(await again.file(me, id, 2, fileOf('notes.md', utf8.encode('changed'))), isNull);
    expect(await again.file(me, id, 2, f), isNull);
  });

  test('bytes that differ from the manifest are refused and leave nothing behind', () async {
    final f = fileOf('a.txt', utf8.encode('expected'));
    final c = cache();
    await expectLater(save(c, me, 1, f, utf8.encode('tampered')), throwsA(isA<ArtifactFileMismatch>()));
    expect(await c.file(me, id, 1, f), isNull);
    expect(await c.size(), 0);
  });

  test('a saved copy changed on disk is discarded at its next use', () async {
    final body = utf8.encode('same length!');
    final f = fileOf('a.txt', body);
    final kept = (await save(cache(), me, 1, f, body))!;
    await kept.writeAsBytes(utf8.encode('SAME LENGTH!'));
    final c = cache();
    expect(await c.size(), body.length);
    expect(await c.file(me, id, 1, f), isNull);
    expect(kept.existsSync(), isFalse);
    expect(await c.size(), 0);
  });

  test('a file without a manifest sha256, or larger than the cap, is not saved', () async {
    final c = cache(cap: 10);
    expect(await c.put(me, id, 1, const ArtifactFile(path: 'a', bytes: 1, mediaType: 'text/plain', sha256: 'x'), (_) async {}),
        isNull);
    expect(await save(c, me, 1, fileOf('big', List.filled(11, 1)), List.filled(11, 1)), isNull);
    expect(await c.size(), 0);
  });

  test('past the cap, the revisions used least recently go first', () async {
    final c = cache(cap: 100);
    final body = List.filled(40, 7);
    final f = fileOf('a.bin', body);
    await save(c, me, 1, f, body);
    await save(c, me, 2, f, body);
    // Revision 1 is read again, so revision 2 is now the least recently used.
    expect(await c.file(me, id, 1, f), isNotNull);
    await save(c, me, 3, f, body);
    expect(await c.file(me, id, 2, f), isNull);
    expect(await c.file(me, id, 1, f), isNotNull);
    expect(await c.file(me, id, 3, f), isNotNull);
    expect(await c.size(), 80);
  });

  test('a save in flight during a clear is not kept', () async {
    final c = cache();
    final body = utf8.encode('hello');
    final f = fileOf('a.txt', body);
    final gate = Completer<void>();
    final saving = c.put(me, id, 1, f, (dest) async {
      await gate.future;
      await dest.writeAsBytes(body);
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await c.clear(owner: me);
    gate.complete();
    expect(await saving, isNull);
    expect(await c.file(me, id, 1, f), isNull);
    expect(await c.size(), 0);
    expect(Directory('${dir.path}/parts').listSync(), isEmpty);
  });

  test('files of one revision saved at once never pass the cap together', () async {
    final c = cache(cap: 100);
    final gates = [Completer<void>(), Completer<void>(), Completer<void>()];
    final saves = [
      for (var i = 0; i < 3; i++)
        c.put(me, id, 1, fileOf('f$i', List.filled(40, i)), (dest) async {
          await gates[i].future;
          await dest.writeAsBytes(List.filled(40, i));
        }),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 20));
    for (final g in gates) {
      g.complete();
    }
    final kept = await Future.wait(saves);
    expect(kept.whereType<File>(), hasLength(2));
    expect(await c.size(), 80);
  });

  test('the size counts files and metadata; clear removes one owner or everything', () async {
    final c = cache();
    final body = utf8.encode('hello');
    final f = fileOf('a.txt', body);
    await save(c, me, 1, f, body);
    await save(c, other, 1, f, body);
    await c.putMeta(me, artifactJson(), revisionBody(1, [f]));
    final size = await c.size();
    expect(size, greaterThan(2 * body.length));

    await c.clear(owner: me);
    expect(await c.file(me, id, 1, f), isNull);
    expect(await c.read(me, id), isNull);
    expect(await c.file(other, id, 1, f), isNotNull);
    expect(await c.size(), body.length);

    await c.clear();
    expect(await c.file(other, id, 1, f), isNull);
    expect(await c.size(), 0);
    expect(dir.listSync().whereType<Directory>().where((d) => !d.path.endsWith('/parts')), isEmpty);
  });

  test('a sign-out forgets that account, and the last sign-out everything', () async {
    final c = cache();
    ArtifactRevisionCache.debugUse(c);
    final body = utf8.encode('hello');
    final f = fileOf('a.txt', body);
    await save(c, me, 1, f, body);
    await save(c, other, 1, f, body);
    await ArtifactRevisionCache.forget(owner: me, last: false);
    expect(await c.file(me, id, 1, f), isNull);
    expect(await c.file(other, id, 1, f), isNotNull);
    await save(c, me, 1, f, body);
    await ArtifactRevisionCache.forget(owner: other, last: true);
    expect(await c.size(), 0);
  });

  test('the metadata reads back as the artifact and revision, the asked revision or else the newest saved', () async {
    final c = cache();
    final f = fileOf('index.md', utf8.encode('x'), type: 'text/markdown');
    await c.putMeta(me, artifactJson(), revisionBody(1, [f]));
    await c.putMeta(me, artifactJson(), revisionBody(2, [f]));
    final asked = (await c.read(me, id, revision: 1))!;
    expect(asked.artifact.title, 'Q4 sales dashboard');
    expect(asked.revision.summary.number, 1);
    expect(asked.revision.files.single.sha256, f.sha256);
    expect(asked.saved, [2, 1]);
    expect((await c.read(me, id, revision: 3))!.revision.summary.number, 2);
    expect((await c.read(me, id))!.revision.summary.number, 2);
    expect(await c.read(other, id), isNull);
  });

  test('folders the index does not name are removed when it is first read', () async {
    final stray = await Directory('${dir.path}/stray').create();
    await File('${stray.path}/x').writeAsString('x');
    expect(await cache().size(), 0);
    expect(stray.existsSync(), isFalse);
  });

  group('a member revision read through ArtifactFiles', () {
    late HttpServer server;
    final bucket = <String>[];
    final contents = {'notes.md': utf8.encode('# Notes\n'), 'big.txt': utf8.encode('x' * 100)};

    setUp(() async {
      bucket.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final res = req.response;
        if (req.uri.path.endsWith('/file')) {
          final p = req.uri.queryParameters['path']!;
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({
            'path': p,
            'sha256': '',
            'bytes': 0,
            'mediaType': 'text/plain',
            'url': 'http://127.0.0.1:${server.port}/bucket/$p',
            'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 30)).toIso8601String(),
          }));
        } else if (req.uri.path.startsWith('/bucket/')) {
          final p = req.uri.path.substring('/bucket/'.length);
          bucket.add(p);
          res.add(contents[p]!);
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() => server.close(force: true));

    ArtifactFiles files(ArtifactRevisionCache c, {bool offline = false}) => ArtifactFiles(
          client: ApiClient('http://127.0.0.1:${server.port}/v1', _Tokens()),
          orgId: 'o',
          artifactId: id,
          revision: 1,
          saved: (cache: c, owner: me),
          offline: offline,
        )..manifest([for (final e in contents.entries) fileOf(e.key, e.value)]);

    test('a text read saves the whole file, and offline it reads the saved copy', () async {
      final c = cache();
      final online = files(c);
      final r = await online.head('notes.md', max: 4);
      expect(utf8.decode(r.bytes), '# No');
      expect(r.truncated, isTrue);
      expect(bucket, ['notes.md']);
      await online.dispose();

      final offline = files(c, offline: true);
      expect(utf8.decode((await offline.head('notes.md')).bytes), '# Notes\n');
      expect((await offline.local('notes.md')).path, startsWith(dir.path));
      expect(bucket, ['notes.md']);
      await expectLater(offline.head('big.txt'), throwsA(isA<NetworkException>()));
      await expectLater(offline.local('big.txt'), throwsA(isA<NetworkException>()));
      await offline.dispose();
    });

    test('a share link view has no saved copies', () async {
      final shared = ArtifactFiles.signedBy(
        RevisionSigner((p) => ApiClient('http://127.0.0.1:${server.port}/v1', _Tokens()).artifactFileUrl('o', id, 1, p)),
        artifactId: id,
        revision: 1,
      )..manifest([for (final e in contents.entries) fileOf(e.key, e.value)]);
      await shared.head('notes.md');
      final f = await shared.local('notes.md');
      expect(f.path, isNot(startsWith(dir.path)));
      expect(await cache().size(), 0);
      await shared.dispose();
    });
  });
}
