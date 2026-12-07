import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cellular.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/artifacts/zip.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/artifacts/artifact_open.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'test-token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

const _id = '0b6d1d55-5f43-4c8e-9a51-2f0a8f5b1c3d';

/// A CP signing route and a bucket on one local port, serving [contents] by manifest path. [hold] keeps a path's
/// response open after its first chunk until it completes, so a test can cancel mid-download.
class _Server {
  _Server(this.contents);
  final Map<String, Uint8List> contents;
  late HttpServer server;
  final signedPaths = <String>[];
  final bucketAuth = <String?>[];
  final held = <String, Completer<void>>{};

  String get base => 'http://127.0.0.1:${server.port}';
  ApiClient get client => ApiClient('$base/v1', _Tokens());

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final res = req.response;
      if (req.uri.path == '/v1/orgs/o/artifacts/$_id/revisions/2/file') {
        final path = req.uri.queryParameters['path']!;
        signedPaths.add(path);
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'path': path,
          'sha256': '',
          'bytes': contents[path]?.length ?? 0,
          'mediaType': 'application/octet-stream',
          'url': '$base/bucket/${Uri.encodeComponent(path)}?sig=1',
          'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 30)).toIso8601String(),
        }));
        await res.close();
        return;
      }
      if (req.uri.path.startsWith('/bucket/')) {
        bucketAuth.add(req.headers.value(HttpHeaders.authorizationHeader));
        final path = Uri.decodeComponent(req.uri.path.substring('/bucket/'.length));
        final body = contents[path];
        if (body == null) {
          res.statusCode = 404;
          await res.close();
          return;
        }
        res.contentLength = body.length;
        final hold = held[path];
        if (hold != null) {
          res.add(body.sublist(0, 1));
          await res.flush();
          await hold.future;
          res.add(body.sublist(1));
        } else {
          res.add(body);
        }
        await res.close().catchError((_) {});
        return;
      }
      res.statusCode = 404;
      await res.close();
    });
  }

  ArtifactFile file(String path, String mediaType, {String? sha}) => ArtifactFile(
        path: path,
        bytes: contents[path]!.length,
        mediaType: mediaType,
        sha256: sha ?? sha256.convert(contents[path]!).toString(),
      );
}

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  // The widget tests' binding answers every HttpClient request with 400; these tests talk to a local server.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? overrides;
  setUpAll(() {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = overrides);

  late _Server s;
  late Directory tmp;
  late ArtifactFiles files;

  setUp(() async {
    s = _Server({
      'index.html': _bytes('<!doctype html><link rel=stylesheet href="css/site.css">${'<p>hello</p>' * 500}'),
      'css/site.css': _bytes('body { color: red }\n' * 200),
      'img/deep/logo.png': Uint8List.fromList(List.generate(3000, (i) => (i * 37) & 0xff)),
      'notes one.txt': _bytes('a file name with a space'),
    });
    await s.start();
    tmp = await Directory.systemTemp.createTemp('zip-test-');
    files = ArtifactFiles(client: s.client, orgId: 'o', artifactId: _id, revision: 2);
  });
  tearDown(() async {
    await files.dispose();
    await s.server.close(force: true);
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  List<ArtifactFile> manifest() => [
        s.file('index.html', 'text/html'),
        s.file('css/site.css', 'text/css'),
        s.file('img/deep/logo.png', 'image/png'),
        s.file('notes one.txt', 'text/plain'),
      ];

  test('zips every file under its manifest path, named after the title, with progress', () async {
    final progress = <ArtifactZipProgress>[];
    final zip = await zipArtifactRevision(files, manifest(), title: 'Q3 report: draft/2', into: tmp, onProgress: progress.add);
    expect(zip.uri.pathSegments.last, 'Q3 report- draft-2.zip');

    final archive = ZipDecoder().decodeBytes(await zip.readAsBytes());
    final names = [for (final f in archive.files) if (f.isFile) f.name]..sort();
    expect(names, ['css/site.css', 'img/deep/logo.png', 'index.html', 'notes one.txt']);
    for (final f in archive.files.where((f) => f.isFile)) {
      expect(f.content, s.contents[f.name], reason: f.name);
    }
    // An already-compressed type is stored, text is deflated.
    expect(archive.findFile('img/deep/logo.png')!.compression, CompressionType.none);
    expect(archive.findFile('css/site.css')!.compression, CompressionType.deflate);

    // Each file is signed on its own and the bucket gets no app credentials.
    expect(s.signedPaths.toSet(), {'index.html', 'css/site.css', 'img/deep/logo.png', 'notes one.txt'});
    expect(s.bucketAuth.every((a) => a == null), isTrue);

    final total = s.contents.values.fold<int>(0, (a, b) => a + b.length);
    final lastDownload = progress.lastWhere((p) => p.phase == ArtifactZipPhase.downloading);
    expect(lastDownload.filesDone, 4);
    expect(lastDownload.bytesDone, total);
    expect(lastDownload.bytesTotal, total);
    expect(progress.last.phase, ArtifactZipPhase.zipping);
    expect(progress.last.filesDone, 4);

    // Only the zip is left in its folder: the staged copies are gone.
    expect(zip.parent.listSync().map((e) => e.uri.pathSegments.where((p) => p.isNotEmpty).last), [
      'Q3 report- draft-2.zip',
    ]);
    await discardArtifactZip(zip);
    expect(zip.parent.existsSync(), isFalse);
  });

  test('a file whose sha256 differs from the manifest fails and leaves nothing behind', () async {
    final m = manifest();
    m[1] = s.file('css/site.css', 'text/css', sha: 'f' * 64);
    await expectLater(
      zipArtifactRevision(files, m, title: 'x', into: tmp),
      throwsA(isA<ArtifactFileMismatch>().having((e) => e.path, 'path', 'css/site.css')),
    );
    expect(tmp.listSync(), isEmpty);
  });

  test('a file whose length differs from the manifest fails', () async {
    final m = manifest();
    m[0] = ArtifactFile(path: 'index.html', bytes: 3, mediaType: 'text/html', sha256: m[0].sha256);
    await expectLater(zipArtifactRevision(files, m, title: 'x', into: tmp), throwsA(isA<ArtifactFileMismatch>()));
    expect(tmp.listSync(), isEmpty);
  });

  test('a path that would unzip outside its folder is refused before anything is fetched', () async {
    s.contents['../evil.txt'] = _bytes('no');
    await expectLater(
      zipArtifactRevision(files, [s.file('../evil.txt', 'text/plain')], title: 'x', into: tmp),
      throwsA(isA<ArtifactFileMismatch>()),
    );
    expect(s.signedPaths, isEmpty);
  });

  test('cancelling mid-download stops it and deletes the temporary files', () async {
    final hold = Completer<void>();
    s.held['index.html'] = hold;
    final cancel = Completer<void>();
    final run = zipArtifactRevision(files, manifest(), title: 'x', into: tmp, cancel: cancel.future, onProgress: (p) {
      if (p.bytesDone > 0 && !cancel.isCompleted) cancel.complete();
    });
    final outcome = expectLater(run, throwsA(isA<DownloadCancelled>()));
    // Let the held response finish once the cancel is in, so the read loop sees it.
    await cancel.future;
    hold.complete();
    await outcome;
    expect(tmp.listSync(), isEmpty);
  });

  test('cancelling while zipping stops the zip and deletes it', () async {
    final cancel = Completer<void>();
    await expectLater(
      zipArtifactRevision(files, manifest(), title: 'x', into: tmp, cancel: cancel.future, onProgress: (p) {
        if (p.phase == ArtifactZipPhase.zipping && !cancel.isCompleted) cancel.complete();
      }),
      throwsA(isA<DownloadCancelled>()),
    );
    expect(tmp.listSync(), isEmpty);
  });

  test('a revision past the limit is refused before anything is fetched', () async {
    final big = [
      ArtifactFile(path: 'a.bin', bytes: artifactMaxBytes, mediaType: 'application/octet-stream', sha256: '0' * 64),
      const ArtifactFile(path: 'b.bin', bytes: 1, mediaType: 'application/octet-stream', sha256: ''),
    ];
    await expectLater(
      zipArtifactRevision(files, big, title: 'x', into: tmp),
      throwsA(isA<ArtifactZipTooLarge>().having((e) => e.bytes, 'bytes', artifactMaxBytes + 1)),
    );
    final many = [
      for (var i = 0; i <= artifactMaxFiles; i++)
        ArtifactFile(path: 'f$i.txt', bytes: 1, mediaType: 'text/plain', sha256: '0' * 64),
    ];
    await expectLater(zipArtifactRevision(files, many, title: 'x', into: tmp), throwsA(isA<ArtifactZipTooLarge>()));
    expect(s.signedPaths, isEmpty);
    expect(tmp.listSync(), isEmpty);
  });

  test('artifactZipName follows the console', () {
    expect(artifactZipName('Site'), 'Site.zip');
    expect(artifactZipName('  a:b*c?  d  '), 'a-b-c- d.zip');
    expect(artifactZipName('...hidden'), 'hidden.zip');
    expect(artifactZipName(''), 'artifact.zip');
    expect(artifactZipName('x' * 200), '${'x' * 120}.zip');
  });

  testWidgets('the progress view shows files and bytes, then the zipping', (tester) async {
    final progress = ValueNotifier(const ArtifactZipProgress(
        phase: ArtifactZipPhase.downloading, filesDone: 1, filesTotal: 4, bytesDone: 2048, bytesTotal: 4096));
    var cancelled = false;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AlertDialog(
          content: ArtifactZipProgressView(progress: progress),
          actions: [TextButton(onPressed: () => cancelled = true, child: const Text('Cancel'))],
        ),
      ),
    ));
    expect(find.text('Downloading 1 of 4 files'), findsOneWidget);
    expect(find.textContaining(' of 4'), findsWidgets);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.5);

    progress.value = const ArtifactZipProgress(
        phase: ArtifactZipPhase.zipping, filesDone: 3, filesTotal: 4, bytesDone: 4096, bytesTotal: 4096);
    await tester.pump();
    expect(find.text('Zipping 3 of 4 files'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 0.75);

    await tester.tap(find.text('Cancel'));
    expect(cancelled, isTrue);
  });

  testWidgets('the download dialog follows the progress and Cancel stops it without sharing', (tester) async {
    CellularAsk.onCellular = () async => false;
    addTearDown(CellularAsk.debugReset);
    final hold = Completer<void>();
    s.held['index.html'] = hold;
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    late Future<void> run;
    await tester.runAsync(() async {
      run = downloadArtifactZip(ctx, files, manifest(), title: 'Site');
      // The three other files finish; index.html stays held after its first byte.
      for (var i = 0; i < 100 && s.signedPaths.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    expect(find.byType(ArtifactZipProgressView), findsOneWidget);
    expect(find.text('Downloading 3 of 4 files'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.runAsync(() async {
      hold.complete();
      await run;
    });
    await tester.pumpAndSettle();
    expect(find.byType(ArtifactZipProgressView), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
