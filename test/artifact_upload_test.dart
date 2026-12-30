import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/api/models.dart' show Org;
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/cellular.dart';
import 'package:agentconnect/core/artifacts/edit.dart';
import 'package:agentconnect/core/artifacts/upload.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/account_store.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/artifacts/artifact_upload.dart';
import 'package:agentconnect/features/artifacts/artifacts_page.dart';
import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_page_test.dart' show rowJson;
import 'artifacts_test.dart' show artifactJson;

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'app-token';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// A CP with the upload routes and its store, on a local port.
class _Server {
  late HttpServer server;
  final begun = <Map<String, dynamic>>[];
  final puts = <({Map<String, String> headers, List<int> body})>[];
  int completed = 0;
  String tier = 'restricted';
  bool ready = false;

  /// Answers the next `createArtifactUpload`s get instead of a grant.
  final refusals = <(int, Map<String, Object?>)>[];
  int putStatus = 200;

  /// Holds each PUT's answer until it completes.
  Completer<void>? hold;

  /// The same for the call that makes the artifact.
  Completer<void>? holdComplete;

  String get base => 'http://127.0.0.1:${server.port}';

  Future<void> start([int port = 0]) async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.listen((req) async {
      Future<void> json(Object? j, [int status = 200]) async {
        req.response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(j));
        await req.response.close();
      }

      final body = await req.fold<List<int>>([], (a, b) => a..addAll(b)).catchError((_) => <int>[]);
      final path = req.uri.path;
      if (req.method == 'PUT') {
        final headers = <String, String>{};
        req.headers.forEach((k, v) => headers[k] = v.join(','));
        puts.add((headers: headers, body: body));
        await hold?.future;
        req.response.statusCode = putStatus;
        return req.response.close().then<void>((_) {}, onError: (_) {});
      }
      if (path.endsWith('/artifacts/uploads')) {
        final m = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
        if (m.isEmpty) return json({'statusCode': 400}, 400);
        begun.add(m);
        if (refusals.isNotEmpty) {
          final (status, j) = refusals.removeAt(0);
          return json(j, status);
        }
        return json({
          'state': ready ? 'ready' : 'pending',
          'artifactId': 'up-${begun.length}',
          'generalAccess': {'tier': tier, 'role': 'viewer', 'listed': false, 'inherited': false},
          if (!ready)
            'upload': {
              'url': '$base/store/key?signature=1',
              'headers': {'x-amz-checksum-sha256': 'c', 'content-type': m['mediaType'], 'content-length': '${m['bytes']}'},
              'expiresAt': '2026-12-30T12:00:00.000Z',
            },
        }, ready ? 200 : 201);
      }
      if (path.endsWith('/complete')) {
        completed++;
        await holdComplete?.future;
        return json({
          ...artifactJson(latest: 1, kept: [1]),
          'id': 'up-1',
          'sharing': {'generalAccess': {'tier': tier, 'role': 'viewer', 'listed': false}},
        });
      }
      return json({'statusCode': 404}, 404);
    });
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactUploads.debugReset();
    CellularAsk.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });
  tearDown(ArtifactUploadPicker.debugReset);

  group('against a server', () {
    late _Server s;
    late Directory dir;
    late ArtifactUploads uploads;

    setUp(() async {
      HttpOverrides.global = null;
      s = _Server();
      await s.start();
      dir = await Directory.systemTemp.createTemp('upload-test-');
      uploads = ArtifactUploads(ApiClient('${s.base}/v1', _Tokens()), 'org');
    });
    tearDown(() async {
      uploads.dispose();
      await s.server.close(force: true);
      await dir.delete(recursive: true);
    });

    Future<PickedUpload> file(String name, List<int> body, {bool temporary = false}) async {
      final f = await File('${dir.path}/$name').writeAsBytes(body);
      return (path: f.path, name: name, bytes: body.length, temporary: temporary);
    }

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 500 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(done(), isTrue);
    }

    bool settled() => uploads.items.every((i) => !i.going);

    test('hashes, stores and finishes each file in turn, and tells the lists', () async {
      final changes = <String>[];
      final sub = ArtifactCache.changes.listen((c) => changes.add('${c.artifactId} ${c.revisionChanged}'));
      final a = await file('notes.md', utf8.encode('# Notes'), temporary: true);
      uploads.add([a, await file('b.bin', List.filled(200000, 7))]);
      await until(settled);
      expect(uploads.items.map((i) => i.stage), everyElement(UploadStage.done));
      expect(s.begun.first, {
        'fileName': 'notes.md',
        'mediaType': 'text/markdown',
        'bytes': 7,
        'sha256': sha256.convert(utf8.encode('# Notes')).toString(),
        'folderId': null,
        'idempotencyKey': s.begun.first['idempotencyKey'],
      });
      expect(s.begun.map((b) => b['idempotencyKey']).toSet(), hasLength(2));
      expect(s.puts.first.body, utf8.encode('# Notes'));
      expect(s.puts.first.headers['x-amz-checksum-sha256'], 'c');
      expect(s.puts.first.headers.containsKey('authorization'), isFalse, reason: 'the store never sees the sign-in');
      expect(s.puts.last.body, hasLength(200000));
      expect(s.completed, 2);
      expect(changes, ['up-1 true', 'up-1 true']);
      expect(File(a.path).existsSync(), isFalse, reason: "the picker's copy");
      expect(uploads.items.last.percent, 100);
      expect(uploads.items.last.public, isFalse);
      await sub.cancel();
    });

    test('Try again keeps the key, and takes a new one only where the old one is spent', () async {
      s.putStatus = 500;
      uploads.add([await file('a.txt', [1])]);
      await until(settled);
      expect(uploads.items.single.failure!.problem, UploadProblem.failed);
      s.putStatus = 200;
      s.refusals.add((409, {'code': 'ARTIFACT_IDEMPOTENCY_CONFLICT'}));
      uploads.retry(uploads.items.single);
      await until(settled);
      uploads.retry(uploads.items.single);
      await until(settled);
      final keys = [for (final b in s.begun) b['idempotencyKey']];
      expect(keys[1], keys[0]);
      expect(keys[2], isNot(keys[0]));
      expect(uploads.items.single.stage, UploadStage.done);
    });

    test('a file whose key already finished is not sent again', () async {
      s.ready = true;
      uploads.add([await file('a.txt', [1])]);
      await until(settled);
      expect(s.puts, isEmpty);
      expect(uploads.items.single.stage, UploadStage.done);
    });

    test('waits as long as a rate limit asks, then goes on by itself', () async {
      s.refusals.add((429, {'code': 'ARTIFACT_RATE_LIMITED', 'details': {'retryAfterSec': 2}}));
      final watch = Stopwatch()..start();
      uploads.add([await file('a.txt', [1])]);
      await until(settled);
      expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 2)));
      expect(uploads.items.single.stage, UploadStage.done);
    });

    test('a file anyone could open is not sent until that is confirmed', () async {
      s.tier = 'link';
      uploads.add([await file('a.txt', [1])]);
      await until(settled);
      expect(uploads.items.single.failure!.problem, UploadProblem.public);
      expect(s.puts, isEmpty);
      uploads.retry(uploads.items.single);
      await until(settled);
      expect(uploads.items.single.public, isTrue);
      expect(s.puts, hasLength(1));
    });

    test('Cancel stops the file under way and the next one starts', () async {
      s.hold = Completer<void>();
      uploads.add([await file('a.txt', [1]), await file('b.txt', [2])]);
      await until(() => s.puts.length == 1);
      uploads.dismiss(uploads.items.first);
      s.hold!.complete();
      s.hold = null;
      await until(settled);
      expect(uploads.items.single.file.name, 'b.txt');
      expect(uploads.items.single.stage, UploadStage.done);
      expect(s.completed, 1);
    });

    test('once the file is stored there is no Cancel, and the artifact is made', () async {
      s.holdComplete = Completer<void>();
      uploads.add([await file('a.txt', [1])]);
      await until(() => s.completed == 1);
      final item = uploads.items.single;
      expect(item.stage, UploadStage.finishing);
      expect(item.cancellable, isFalse);
      uploads.dismiss(item);
      expect(uploads.items, [item]);
      s.holdComplete!.complete();
      await until(settled);
      expect(item.stage, UploadStage.done);
    });

    test('uploads go on while another organization is open, and end at sign-out', () async {
      final secrets = MemoryStore();
      Account account(String id) => Account(
            id: id,
            apiBase: '${s.base}/v1',
            orgId: 'org-$id',
            orgName: id,
            userId: 'me',
            userName: 'Me',
            auth: AuthInfo(issuer: s.base, tokenEndpoint: '${s.base}/oauth/token', clientId: 'c'),
          );
      final a = account('a'), b = account('b');
      await AccountStore(secrets).save([a, b]);
      await AccountStore(secrets).setCurrentId('a');
      for (final x in ['a', 'b']) {
        await TokenStore(secrets).write(
            x,
            TokenSet(
                accessToken: 'at-$x',
                refreshToken: 'rt-$x',
                expiresAt: DateTime.now().add(const Duration(hours: 1)),
                scope: 'mcp:read mcp:write'));
      }
      final app = AppState(secrets: secrets, build: const BuildConfig(env: AppEnv.placeholder));
      await app.init();
      addTearDown(app.dispose);
      final mine = app.artifactUploads!;
      s.hold = Completer<void>();
      final waiting = await file('b.txt', [2], temporary: true);
      mine.add([await file('a.txt', [1]), waiting]);
      await until(() => s.puts.length == 1);
      await app.select(app.accounts.last);
      expect(app.artifactUploads, isNot(same(mine)));
      expect(app.artifactUploads!.items, isEmpty);
      s.hold!.complete();
      s.hold = null;
      await until(() => mine.items.every((i) => !i.going));
      expect(mine.items.map((i) => i.stage), everyElement(UploadStage.done));
      await app.select(app.accounts.first);
      expect(app.artifactUploads, same(mine));

      s.hold = Completer<void>();
      final left = await file('d.txt', [4], temporary: true);
      mine.add([await file('c.txt', [3]), left]);
      await until(() => s.puts.length == 3);
      await app.signOut(app.current!);
      s.hold!.complete();
      expect(mine.items, isEmpty);
      await until(() => !File(left.path).existsSync());
      expect(s.completed, 2);
    });

    test('one cut off in the background starts again once the app is back, with its key', () async {
      s.hold = Completer<void>();
      uploads.add([await file('a.txt', [1]), await file('b.txt', [2])]);
      await until(() => s.puts.length == 1);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final port = s.server.port;
      await s.server.close(force: true);
      await until(() => uploads.items.first.stage == UploadStage.waiting);
      expect(uploads.items.last.stage, UploadStage.waiting, reason: 'nothing starts in the background');
      s.hold = null;
      await s.start(port);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await until(settled);
      expect(uploads.items.map((i) => i.stage), everyElement(UploadStage.done));
      expect(s.begun[1]['idempotencyKey'], s.begun[0]['idempotencyKey']);
    });

    test('an empty, a too large and an unreadable file are refused before anything is sent', () async {
      uploads.add([
        (path: 'x', name: 'empty', bytes: 0, temporary: false),
        (path: 'x', name: 'huge', bytes: artifactUploadMaxBytes + 1, temporary: false),
        (path: 'x', name: 'gone', bytes: -1, temporary: false),
      ]);
      expect([for (final i in uploads.items) i.failure!.problem],
          [UploadProblem.empty, UploadProblem.tooLarge, UploadProblem.unreadable]);
      expect([for (final i in uploads.items) i.failure!.retry], everyElement(isFalse));
      uploads.add([(path: '${dir.path}/none', name: 'none', bytes: 4, temporary: false)]);
      await until(settled);
      expect(uploads.items.last.failure!.problem, UploadProblem.unreadable);
      expect(s.begun, isEmpty);
    });

    test('whether the server takes uploads is told by how it refuses an empty body', () async {
      final client = ApiClient('${s.base}/v1', _Tokens());
      expect(await client.takesArtifactUploads('org'), isTrue);
      expect(await FakeArtifactApi().takesArtifactUploads('org'), isFalse);
      expect(s.begun, isEmpty);
    });
  });

  test('refusals say what to do', () {
    UploadFailure of(int status, String code) => uploadFailureOf(ApiException(status, code));
    expect(of(429, 'ARTIFACT_UPLOADS_PENDING').problem, UploadProblem.tooManyPending);
    expect(of(409, 'ARTIFACT_ORG_LIMIT').problem, UploadProblem.orgLimit);
    expect(of(400, 'ARTIFACT_TOO_LARGE').retry, isFalse);
    expect(of(503, 'ARTIFACT_UPLOAD_UNAVAILABLE').problem, UploadProblem.unavailable);
    expect(uploadFailureOf(ApiException(403, null, 'viewers are read-only')).problem, UploadProblem.orgViewer);
    expect(uploadFailureOf(ApiException(403, null, 'this token is limited to read-only access')).problem, UploadProblem.readOnly);
    expect(uploadFailureOf(NetworkException()).retry, isTrue);
  });

  test("the library's made-up names become the time", () {
    final at = DateTime(2026, 12, 30, 9, 5);
    expect(libraryFileName('image_picker_1A2B.JPG', at, 0, 1), 'Photo 2026-12-30 09.05.jpg');
    expect(libraryFileName('image_picker_1A2B.mov', at, 1, 3), 'Video 2026-12-30 09.05 (2).mov');
    expect(libraryFileName('scaled_IMG_12.jpg', at, 0, 1), 'IMG_12.jpg');
  });

  test('an uploaded file has no agent, so Edit asks for one', () {
    final r = ArtifactRevisionSummary.fromJson(
        {'number': 1, 'entry': 'a.pdf', 'producedBy': {'agentId': null, 'name': 'Dana'}})!;
    expect(r.uploaded, isTrue);
    expect(artifactEditButton(const ArtifactEdit(action: 'edit', reason: 'no-agent'), 1, 1, roles: true),
        const ArtifactEditEdit(agentId: null, pick: ArtifactPickReason.noAgent));
  });

  group('Artifacts page', () {
    late List<XFile> chosen;
    late int asked;

    Future<_UploadApi> page(WidgetTester tester,
        {String role = 'member', bool writable = true, bool routes = true, TargetPlatform platform = TargetPlatform.iOS}) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.physicalSize = platform == TargetPlatform.macOS ? const Size(760, 1000) : const Size(375, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      asked = 0;
      chosen = [_Picked('report.pdf', 2048)];
      Future<List<XFile>> pick() async {
        asked++;
        return chosen;
      }

      ArtifactUploadPicker.files = pick;
      ArtifactUploadPicker.photos = pick;
      ArtifactUploads.hash = (_) async => 'a' * 64;
      final api = _UploadApi()
        ..role = role
        ..routes = routes;
      await tester.pumpWidget(wrapArtifactApp(_App(api, writable: writable), const ArtifactsPage()));
      await tester.pumpAndSettle();
      return api;
    }

    /// Lets a platform channel without its plugin answer, outside the test's clock.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    final button = find.byTooltip('Upload files that only you can open');

    testWidgets('Upload from a phone: where from, who can open it, then the row and the list', (tester) async {
      final api = await page(tester);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Photo library'), findsOneWidget);
      expect(find.textContaining('Only you can open what you upload, until you share it. Up to 200 MB'), findsOneWidget);
      await tester.tap(find.text('Files'));
      await settle(tester);
      expect(asked, 1);
      // There is no such file here, and the row says so.
      expect(find.text('report.pdf'), findsOneWidget);
      expect(find.textContaining('This file couldn’t be read.'), findsOneWidget);
      expect(api.uploads, 0);
      await tester.tap(find.byTooltip('Dismiss report.pdf'));
      await tester.pump();
      expect(find.text('report.pdf'), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the Mac goes straight to the file dialog', (tester) async {
      await page(tester, platform: TargetPlatform.macOS);
      chosen = [];
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(asked, 1);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('no Upload for a Viewer, a view-only sign-in or a server without the route', (tester) async {
      final viewer = await page(tester, role: 'viewer');
      expect(button, findsNothing);
      expect(viewer.probes, 0);
      ArtifactsAvailability.debugSet('https://example.test/v1', true);
      await page(tester, writable: false);
      expect(button, findsNothing);
      ArtifactsAvailability.debugSet('https://example.test/v1', true);
      await page(tester, routes: false);
      expect(button, findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('many bytes on a cellular network ask first', (tester) async {
      await page(tester);
      CellularAsk.onCellular = () async => true;
      final copy = File('${Directory.systemTemp.createTempSync('upload-copy-').path}/video.mov')..writeAsBytesSync([1]);
      addTearDown(() => copy.parent.deleteSync(recursive: true));
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, (_) async => Directory.systemTemp.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(paths, null));
      chosen = [_Picked('video.mov', 30 * 1024 * 1024, copy.path)];
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Photo library'));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.textContaining('over cellular?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('video.mov'), findsNothing);
      await settle(tester);
      expect(copy.existsSync(), isFalse, reason: "the picker's copy");
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('a finished upload opens, and a failure says why with Try again where that helps', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.physicalSize = const Size(375, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final uploads = ArtifactUploads(FakeArtifactApi(), 'org');
      uploads.add([(path: 'x', name: 'empty.txt', bytes: 0, temporary: false)]);
      await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(FakeArtifactApi()),
          Scaffold(body: ListView(children: [ArtifactUploadsView(uploads: uploads, onOpen: (_, _) {})]))));
      expect(find.text('This file is empty, so there’s nothing to upload.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.textContaining('Only you can open them until you share them.'), findsOneWidget);
      final item = uploads.items.single..failure = const UploadFailure(UploadProblem.orgLimit, retry: true);
      uploads.dismiss(item);
      uploads.items.add(item);
      await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(FakeArtifactApi()),
          Scaffold(body: ListView(children: [ArtifactUploadsView(uploads: uploads, onOpen: (_, _) {})]))));
      expect(find.textContaining('enough artifact storage left'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final handle = tester.ensureSemantics();
      final cancel = find.semantics.byPredicate((n) => n.tooltip.contains('Cancel uploading'));
      uploads.items.single
        ..failure = null
        ..stage = UploadStage.sending;
      uploads.notifyListeners();
      await tester.pump();
      expect(cancel, findsOne);
      uploads.items.single.stage = UploadStage.finishing;
      uploads.notifyListeners();
      await tester.pump();
      expect(cancel, findsNothing, reason: 'nor for a screen reader');
      handle.dispose();
      uploads.items.single.stage = UploadStage.failed;
      uploads.dismiss(uploads.items.single);
      await tester.pump();
      expect(find.text('empty.txt'), findsNothing);
      uploads.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
  });
}

class _Picked extends XFile {
  _Picked(this._name, this._size, [String? path]) : super(path ?? '/none/$_name');
  final String _name;
  final int _size;
  @override
  String get name => _name;
  @override
  Future<int> length() async => _size;
}

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true});
  final bool writable;
  @override
  bool get canWrite => writable;
}

class _UploadApi extends FakeArtifactApi {
  String role = 'member';
  bool routes = true;
  int probes = 0;
  int uploads = 0;

  @override
  Future<List<Org>> orgs() async => [Org.fromJson({'id': 'org', 'name': 'Org', 'slug': 'org', 'role': role})];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/orgs/org/artifacts' && method == 'GET') {
      return {'artifacts': [rowJson('a-1', 'Q4 sales dashboard')], 'nextCursor': null};
    }
    if (path == '/orgs/org/artifacts/uploads') {
      if ((body! as Map).isEmpty) {
        probes++;
        throw ApiException(routes ? 400 : 404);
      }
      uploads++;
    }
    return super.request(method, path, query: query, body: body);
  }
}
