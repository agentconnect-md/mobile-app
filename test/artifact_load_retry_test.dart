import 'dart:async';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/artifacts/load_retry.dart';
import 'package:agentconnect/core/artifacts/share_open.dart';
import 'package:agentconnect/features/artifacts/artifact_body.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_docx_fixture.dart' show docxMime;
import 'artifact_fakes.dart';
import 'artifact_revision_cache_test.dart' show fileOf;
import 'artifacts_test.dart' show id;

/// The artifact routes, each failing while [failures] has something to throw.
class _FlakyApi extends FakeArtifactApi {
  final failures = <Object>[];
  Object? always;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path.startsWith('/orgs/org/artifacts/')) {
      final e = failures.isNotEmpty ? failures.removeAt(0) : always;
      if (e != null) {
        paths.add(path);
        throw e;
      }
    }
    return super.request(method, path, query: query, body: body);
  }

  int get reads => paths.where((p) => p.startsWith('/orgs/org/artifacts/')).length;
}

void main() {
  late StreamController<void> network;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    RevisionSigner.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
    network = StreamController<void>.broadcast();
    LoadRetry.networkReturns = () => network.stream;
    LoadRetry.spread = () => 1;
  });
  tearDown(() {
    LoadRetry.debugReset();
    network.close();
  });

  void life(WidgetTester tester, List<AppLifecycleState> states) {
    for (final s in states) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  test('a failure is the connection, the server, or one that will not pass', () {
    for (final e in [NetworkException(), const SocketException('x'), TimeoutException('x')]) {
      expect(loadFailureOf(e), LoadFailure.unreachable);
    }
    for (final s in [408, 425, 429, 500, 502, 503]) {
      expect(loadFailureOf(ApiException(s)), LoadFailure.server);
    }
    expect(loadFailureOf(SignedFetchException(403)), LoadFailure.server, reason: 'an expired signature');
    expect(loadFailureOf(ApiException(409, 'ARTIFACT_SHARE_REVISION_CHANGED')), LoadFailure.server);
    expect(loadFailureOf(ApiException(404)), LoadFailure.gone);
    expect(loadFailureOf(SignedFetchException(404)), LoadFailure.gone);
    expect(loadFailureOf(ApiException(403)), LoadFailure.denied);
    expect(loadFailureOf(ApiException(400)), LoadFailure.refused);
    expect(loadFailureOf(const FormatException()), LoadFailure.unknown);
  });

  group('LoadRetry', () {
    late int loads;
    late LoadRetry retry;

    /// A read that fails at once, every time.
    void failing(WidgetTester tester, [Object? error]) {
      loads = 0;
      retry = LoadRetry(() {
        loads++;
        retry.failed(error ?? ApiException(503));
      });
    }

    testWidgets('tries seven more times over about ninety seconds, then says why', (tester) async {
      failing(tester);
      retry.failed(ApiException(503));
      final at = <int>[];
      for (var s = 1; s <= 100; s++) {
        final before = loads;
        await tester.pump(const Duration(seconds: 1));
        if (loads > before) at.add(s);
      }
      expect(at, [1, 3, 7, 15, 30, 60, 90]);
      expect(retry.problem, LoadFailure.server);
      expect(retry.waitingOn, isNull);
      retry.retry();
      expect(loads, 8);
      expect(retry.problem, isNull, reason: 'a new series');
      retry.dispose();
    });

    testWidgets('stops two minutes after the first failure, however slow each read is', (tester) async {
      var now = DateTime(2026);
      LoadRetry.clock = () => now;
      failing(tester);
      retry.failed(ApiException(503));
      now = now.add(const Duration(seconds: 121));
      await tester.pump(const Duration(seconds: 1));
      expect(loads, 0);
      expect(retry.problem, LoadFailure.server);
      retry.dispose();
    });

    testWidgets('a failure that will not pass is said at once and never tried again', (tester) async {
      failing(tester);
      retry.failed(ApiException(403));
      expect(retry.problem, LoadFailure.denied);
      network.add(null);
      await tester.pump(const Duration(minutes: 3));
      expect(loads, 0);
      retry.dispose();
    });

    testWidgets('asks nothing in the background, and again soon after coming back', (tester) async {
      failing(tester);
      retry.failed(NetworkException());
      life(tester, away);
      await tester.pump(const Duration(minutes: 5));
      expect(loads, 0);
      life(tester, back);
      await tester.pump(const Duration(seconds: 2));
      expect(loads, 1);
      retry.dispose();
    });

    testWidgets('a returning network wakes it, also once trying has stopped', (tester) async {
      failing(tester, NetworkException());
      retry.failed(NetworkException());
      await tester.pump(const Duration(seconds: 100));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 30));
      }
      expect(retry.problem, LoadFailure.unreachable);
      final before = loads;
      network.add(null);
      await tester.pump();
      expect(retry.problem, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(loads, before + 1);
      retry.dispose();
    });
  });

  Future<_FlakyApi> open(WidgetTester tester, {List<Object> failures = const [], Object? always}) async {
    final api = _FlakyApi()
      ..entry = 'data.bin'
      ..entryType = 'application/octet-stream'
      ..failures.addAll(failures)
      ..always = always;
    await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(api), const ArtifactViewer(artifactId: id)));
    await tester.pump();
    await tester.pump();
    return api;
  }

  group('viewer', () {
    testWidgets('opens by itself once the server answers again', (tester) async {
      await open(tester, failures: [ApiException(503), NetworkException()]);
      expect(find.text('Try again'), findsNothing);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump();
      await tester.pump();
      expect(find.text('Q4 sales dashboard'), findsOneWidget);
      expect(find.text('data.bin'), findsOneWidget);
    });

    testWidgets("the revision's read is tried again as well", (tester) async {
      final api = await open(tester);
      expect(api.reads, greaterThan(1));
      await tester.pumpWidget(const SizedBox());
      ArtifactCache.debugReset();
      // The artifact answers, its revision fails once.
      final next = _RevisionFails()
        ..entry = 'data.bin'
        ..entryType = 'application/octet-stream';
      await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(next), const ArtifactViewer(artifactId: id)));
      await tester.pump();
      await tester.pump();
      expect(find.text('data.bin'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump();
      expect(find.text('data.bin'), findsOneWidget);
    });

    for (final (error, title, still) in [
      (NetworkException(), 'The connection failed', 'No connection yet. Still trying…'),
      (ApiException(500), 'The server had a problem', 'The server isn’t answering properly. Still trying…'),
    ]) {
      testWidgets('$title: explained while it lasts, then said with Try again', (tester) async {
        final api = await open(tester, always: error);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(find.text(still), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(find.text(title), findsOneWidget);
        api.always = null;
        await tester.tap(find.text('Try again'));
        await tester.pump();
        await tester.pump();
        await tester.pump();
        expect(find.text('data.bin'), findsOneWidget);
      });
    }

    testWidgets('no access is said at once', (tester) async {
      final api = await open(tester, always: ApiException(403));
      expect(find.text('You don’t have access to this artifact'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      final reads = api.reads;
      await tester.pump(const Duration(minutes: 3));
      expect(api.reads, reads);
    });
  });

  for (final (path, type) in [
    ('notes.txt', 'text/plain'),
    ('rows.csv', 'text/csv'),
    ('photo.png', 'image/png'),
    ('report.pdf', 'application/pdf'),
    ('brief.docx', docxMime),
  ]) {
    testWidgets('a read of $path cut off by leaving ends quietly', (tester) async {
      final entry = fileOf(path, [1, 2, 3], type: type);
      final cut = Completer<ArtifactFileUrl>();
      var asked = 0;
      final files = ArtifactFiles.signedBy(RevisionSigner((_) {
        asked++;
        return cut.future;
      }), artifactId: id, revision: 1);
      await tester.pumpWidget(wrapArtifactApp(
        FakeArtifactApp(FakeArtifactApi()),
        Scaffold(
          body: ArtifactBody(
            revision: ArtifactRevision(
              summary: ArtifactRevisionSummary(number: 1, entry: path, entryMediaType: type),
              latestRevision: 1,
              files: [entry],
            ),
            files: files,
            onDownload: () {},
            onOpenInBrowser: () {},
          ),
        ),
      ));
      for (var i = 0; i < 50 && asked == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(asked, 1);
      await tester.pumpWidget(const SizedBox());
      cut.completeError(const SocketException('closed'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await files.dispose();
    });
  }

  testWidgets("a page's host plan is read again when the server did not answer", (tester) async {
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    final api = _ConfigFails();
    await ArtifactsAvailability.of(api);
    expect(ArtifactsAvailability.failure(api.apiBase), isA<NetworkException>());
    api.down = false;
    await ArtifactsAvailability.of(api);
    expect(ArtifactsAvailability.failure(api.apiBase), isNull);
  });

  test('an expired or lost shared link read keeps its error', () async {
    ShareOpener.debugReset();
    final r = await ShareOpener(anonymous: _FlakyShare(), accounts: const []).open('tok');
    expect(loadFailureOf(r.error!), LoadFailure.server);
  });
}

class _RevisionFails extends FakeArtifactApi {
  bool _failed = false;
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path.contains('/revisions/') && !_failed) {
      _failed = true;
      throw ApiException(502);
    }
    return super.request(method, path, query: query, body: body);
  }
}

class _ConfigFails extends FakeArtifactApi {
  bool down = true;
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (down) throw NetworkException();
    return super.request(method, path, query: query, body: body);
  }
}

class _FlakyShare extends FakeArtifactApi {
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async =>
      throw ApiException(503);
}
