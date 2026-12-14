import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/artifacts/artifacts_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show artifactJson, id, revisionJson;

const _artifactPath = '/orgs/org/artifacts/$id';
final _restoreButton = find.widgetWithText(TextButton, 'Restore this revision');

class _RestoreApi extends FakeArtifactApi {
  _RestoreApi() {
    entry = 'attachment.zip';
    entryType = 'application/zip';
  }

  bool? canRestore = true;
  bool revisionOffline = false;
  Future<Map<String, Object?>>? artifactRead;
  final answers = <FutureOr<Object> Function()>[];
  final bodies = <Map<String, Object?>>[];
  var listReads = 0;

  Map<String, Object?> get artifactBody => {
    ...artifactJson(latest: latest, kept: kept),
    'permissions': {'restore': ?canRestore},
  };

  Map<String, Object?> publish({int revision = 4, int? restored}) {
    latest = revision;
    kept = [for (var n = latest; n >= 1; n--) n];
    return {...artifactBody, 'restoredRevision': restored ?? latest};
  }

  @override
  Future<dynamic> request(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
  }) async {
    if (method == 'GET' && path == _artifactPath) {
      final pending = artifactRead;
      artifactRead = null;
      return pending == null ? artifactBody : await pending;
    }
    if (method == 'POST' && path == '$_artifactPath/revisions/2/restore') {
      bodies.add(body! as Map<String, Object?>);
      final answer = await (answers.isEmpty
          ? publish()
          : answers.removeAt(0)());
      if (answer is Exception) throw answer;
      return answer;
    }
    if (method == 'GET' && path == '/orgs/org/artifacts') {
      listReads++;
      return {
        'artifacts': [
          {
            ...artifactBody,
            'revisions': null,
            'latest': revisionJson(latest),
            'kind': 'document',
          },
        ],
      };
    }
    if (revisionOffline && path.startsWith('$_artifactPath/revisions/')) {
      throw NetworkException();
    }
    return super.request(method, path, body: body);
  }
}

class _App extends FakeArtifactApp {
  _App(super.client, this.writable);
  final bool writable;
  @override
  bool get canWrite => writable;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  Future<void> viewer(
    WidgetTester tester,
    _RestoreApi api, {
    int revision = 2,
    bool writable = true,
  }) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapArtifactApp(
        _App(api, writable),
        ArtifactViewer(artifactId: id, revision: revision),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'restores immediately, blocks repeated taps, and keeps the old revisions',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final response = Completer<Object>();
        final api = _RestoreApi()..answers.add(() => response.future);
        await viewer(tester, api);
        final cache = ArtifactCache.of(api, 'org', 'another-session');
        await cache.refresh(id);
        final staleRead = Completer<Map<String, Object?>>();
        final oldArtifact = api.artifactBody;

        await tester.tap(_restoreButton);
        await tester.tap(_restoreButton);
        await tester.pump();
        expect(api.bodies, hasLength(1));
        expect(api.bodies.single['baseRevision'], 3);
        expect(
          (api.bodies.single['idempotencyKey']! as String).length,
          inInclusiveRange(8, 128),
        );
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, 'Restoring…'))
              .onPressed,
          isNull,
        );
        expect(find.byType(AlertDialog), findsNothing);
        api.artifactRead = staleRead.future;
        final refresh = cache.refresh(id);

        response.complete(api.publish());
        await tester.pumpAndSettle();
        expect(find.text('Restored as r4.'), findsOneWidget);
        expect(find.text('r4'), findsOneWidget);
        expect(_restoreButton, findsNothing);
        staleRead.complete(oldArtifact);
        await refresh;
        expect(cache.lookup(id).artifact!.latestRevision, 4);
        expect(cache.lookup(id).artifact!.revisions!.map((r) => r.number), [
          4,
          3,
          2,
          1,
        ]);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'a restore refreshes the Artifacts list and replaces its latest row revision',
    (tester) async {
      final api = _RestoreApi();
      await tester.pumpWidget(
        wrapArtifactApp(_App(api, true), const ArtifactsPage()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Q4 sales dashboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('r3'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('r2').first);
      await tester.pumpAndSettle();
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ArtifactPageRow>(find.byType(ArtifactPageRow))
            .artifact
            .latestRevision,
        4,
      );
      expect(api.listReads, 2);
    },
  );

  testWidgets(
    'a copy failure and a lost response retry the same key and base, even after a newer publish',
    (tester) async {
      final api = _RestoreApi();
      api.answers.addAll([
        () => ApiException(503, 'ARTIFACT_RESTORE_COPY_FAILED'),
        () => NetworkException(),
        () => <String, Object?>{}, // A malformed response is ambiguous too.
        () => api.publish(revision: 5, restored: 4),
      ]);
      await viewer(tester, api);
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Couldn’t copy the artifact’s files. Try again.'),
        findsOneWidget,
      );
      for (var i = 0; i < 2; i++) {
        await tester.tap(_restoreButton);
        await tester.pumpAndSettle();
      }
      api.publish(revision: 5, restored: 4);
      await ArtifactCache.of(api, 'org', null).refresh(id);
      await tester.pumpAndSettle();
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      expect(api.bodies, List.filled(4, api.bodies.first));
      expect(api.bodies.first['baseRevision'], 3);
      expect(find.text('r4'), findsOneWidget);
      expect(find.text('Restored as r4.'), findsOneWidget);
    },
  );

  testWidgets(
    'a stale base shows the server revision and refreshes before a fresh click',
    (tester) async {
      final api = _RestoreApi();
      api.answers.add(() {
        api.publish(revision: 4);
        return ApiException(409, 'ARTIFACT_STALE_BASE', null, {
          'latest': {'revision': 4},
        });
      });
      api.answers.add(() => api.publish(revision: 5));
      await viewer(tester, api);
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      expect(
        find.text('r4 is now the latest revision. Review it before restoring.'),
        findsOneWidget,
      );
      expect(find.text('r2'), findsOneWidget);
      expect(api.bodies, hasLength(1));
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      expect(api.bodies.last['baseRevision'], 4);
      expect(
        api.bodies.last['idempotencyKey'],
        isNot(api.bodies.first['idempotencyKey']),
      );
      expect(find.text('r5'), findsOneWidget);
    },
  );

  testWidgets(
    'restore sends the base displayed before a cache update can repaint',
    (tester) async {
      final api = _RestoreApi();
      await viewer(tester, api);
      expect(find.text('A newer revision (r3) is available.'), findsOneWidget);
      api.publish(revision: 4);
      api.answers.add(
        () => ApiException(409, 'ARTIFACT_STALE_BASE', null, {
          'latest': {'revision': 4},
        }),
      );
      ArtifactCache.changed(id, Artifact.fromJson(api.artifactBody));
      await tester.tap(_restoreButton);
      await tester.pumpAndSettle();
      expect(api.bodies.single['baseRevision'], 3);
      expect(
        find.text('r4 is now the latest revision. Review it before restoring.'),
        findsOneWidget,
      );
    },
  );

  for (final (name, error, message, canRetry)
      in <(String, ApiException, String, bool)>[
        (
          'already latest',
          ApiException(409, 'ARTIFACT_RESTORE_LATEST'),
          'This revision is already the latest.',
          false,
        ),
        (
          'storage limit',
          ApiException(409, 'ARTIFACT_ORG_LIMIT'),
          'Your organization has used all of its artifact storage.',
          true,
        ),
        (
          'key conflict',
          ApiException(409, 'ARTIFACT_IDEMPOTENCY_CONFLICT'),
          'This restore request conflicts with another one.',
          true,
        ),
        (
          'forbidden',
          ApiException(403, 'ARTIFACT_RESTORE_FORBIDDEN'),
          'You don’t have permission to restore this artifact.',
          false,
        ),
        (
          'gone or old endpoint',
          ApiException(404),
          'This revision is unavailable for restore.',
          false,
        ),
      ]) {
    testWidgets(
      '$name leaves the history visible and never retries automatically',
      (tester) async {
        final api = _RestoreApi()..answers.add(() => error);
        await viewer(tester, api);
        await tester.tap(_restoreButton);
        await tester.pumpAndSettle();
        expect(find.textContaining(message), findsOneWidget);
        expect(find.text('r2'), findsOneWidget);
        expect(api.bodies, hasLength(1));
        expect(_restoreButton, canRetry ? findsOneWidget : findsNothing);
        if (error.code == 'ARTIFACT_IDEMPOTENCY_CONFLICT') {
          await tester.tap(_restoreButton);
          await tester.pumpAndSettle();
          expect(
            api.bodies.last['idempotencyKey'],
            isNot(api.bodies.first['idempotencyKey']),
          );
        }
      },
    );
  }

  for (final (name, permission, writable, revision, offline)
      in <(String, bool?, bool, int, bool)>[
        ('viewer or Notes', false, true, 2, false),
        ('old server', null, true, 2, false),
        ('read-only sign-in', true, false, 2, false),
        ('latest revision', true, true, 3, false),
        ('unretained revision', true, true, 1, false),
        ('offline revision read', true, true, 2, true),
      ]) {
    testWidgets('restore is hidden for $name', (tester) async {
      final api = _RestoreApi()
        ..canRestore = permission
        ..revisionOffline = offline;
      if (name == 'unretained revision') api.kept = [3, 2];
      await viewer(tester, api, revision: revision, writable: writable);
      expect(_restoreButton, findsNothing);
      expect(api.bodies, isEmpty);
    });
  }
}
