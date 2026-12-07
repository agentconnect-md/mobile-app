import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/pull_request.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:agentconnect/core/artifacts/cache.dart';

import 'artifact_fakes.dart';
import 'package:agentconnect/features/pull_request/pull_request_pane.dart';
import 'package:agentconnect/features/pull_request/pull_request_probe.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The console's `SessionPullRequestDto` as a current server sends it.
Map<String, dynamic> prJson({
  String state = 'open',
  bool degraded = false,
  List<Map<String, dynamic>>? checks,
  Map<String, Object?> extra = const {},
}) =>
    {
      'provider': 'github',
      'repoFullName': 'example-org/example-repo',
      'pullNumber': 1234,
      'title': 'Fix flaky retry in uploader',
      'body': 'Retries back off now.',
      'state': state,
      'isDraft': false,
      'url': 'https://github.com/example-org/example-repo/pull/1234',
      'headRef': 'feat/retry',
      'headOid': 'sha_HEAD',
      'baseRef': 'main',
      'additions': 120,
      'deletions': 14,
      'reviewDecision': 'changes_requested',
      'checks': checks ??
          [
            {'name': 'build (linux)', 'state': 'failure', 'detail': 'FAILURE', 'startedAt': '2026-12-01T00:00:00Z', 'completedAt': '2026-12-01T00:03:12Z', 'url': 'https://ci.example.test/1'},
            {'name': 'e2e', 'state': 'pending', 'detail': 'IN_PROGRESS', 'startedAt': null, 'completedAt': null, 'url': null},
            {'name': 'unit', 'state': 'success', 'detail': 'SUCCESS', 'startedAt': null, 'completedAt': null, 'url': null},
            {'name': 'lint', 'state': 'success', 'detail': 'SUCCESS', 'startedAt': null, 'completedAt': null, 'url': null},
          ],
      'checksTruncated': false,
      'reviews': [
        {'author': 'dana', 'state': 'changes_requested', 'isBot': false},
        {'author': 'review-bot', 'state': 'commented', 'isBot': true},
      ],
      'threads': [
        {'location': 'packages/uploader/src/retry/backoff.ts:88', 'body': 'This retry never backs off.', 'author': 'dana', 'isOutdated': true},
      ],
      'unresolvedCount': 1,
      'threadsTruncated': false,
      'autoMergeArmed': null,
      'canArmAutoMerge': true,
      'canMerge': true,
      'degraded': degraded,
      'degradedReason': degraded ? 'rate_limited' : null,
      'agentReview': degraded ? 'approved' : null,
      'linkedBy': 'run',
      'linkBranch': null,
      'linkScope': null,
      'linkAmbiguous': false,
      ...extra,
    };

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api(this.answer) : super('https://example.test/v1', _Tokens());
  final Object? Function() answer;
  final calls = <(String, Map<String, String?>?)>[];
  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    calls.add((path, query));
    final a = answer();
    if (a is Exception) throw a;
    return a;
  }
}

/// A probe over a scripted list of answers: a map is a pull request, null is a 404, an exception a failure.
class _Script {
  _Script(this.answers);
  final List<Object?> answers;
  final reads = <bool>[];
  Future<SessionPullRequest?> load({bool refresh = false}) async {
    reads.add(refresh);
    final a = answers.length > 1 ? answers.removeAt(0) : answers.first;
    if (a is Exception) throw a;
    return a == null ? null : SessionPullRequest.fromJson(a);
  }
}

Widget _wrap(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

void main() {
  group('SessionPullRequest', () {
    test('reads the console DTO, head and caller fields included', () {
      final pr = SessionPullRequest.fromJson(prJson());
      expect(pr.pullNumber, 1234);
      expect(pr.provider, 'github');
      expect(pr.headOid, 'sha_HEAD');
      expect(pr.canMerge, isTrue);
      expect(pr.count('failure'), 1);
      expect(pr.count('success'), 2);
      expect(pr.threads.single.isOutdated, isTrue);
      expect(pr.reviews.last.isBot, isTrue);
    });

    test('an older server: no provider reads as GitHub, no canMerge stays unknown', () {
      final j = prJson()
        ..remove('provider')
        ..remove('headOid')
        ..remove('canMerge')
        ..remove('linkedBy');
      final pr = SessionPullRequest.fromJson(j);
      expect(pr.provider, 'github');
      expect(pr.headOid, isNull);
      expect(pr.canMerge, isNull);
      expect(pr.linkedBy, 'run');
    });

    test('the client maps a 404 to no pull request and passes refresh', () async {
      final api = _Api(() => ApiException(404));
      expect(await api.pullRequest('org', 's-1'), isNull);
      final ok = _Api(() => prJson());
      expect((await ok.pullRequest('org', 's-1', refresh: true))!.pullNumber, 1234);
      expect(ok.calls.single.$1, '/orgs/org/sessions/s-1/pull-request');
      expect(ok.calls.single.$2, {'refresh': 'true'});
    });

    test('other errors are not "no pull request"', () async {
      final api = _Api(() => ApiException(503));
      await expectLater(api.pullRequest('org', 's-1'), throwsA(isA<ApiException>()));
    });

    test('left ellipsis keeps the file and line', () {
      expect(leftEllipsis('src/a.ts:1', 42), 'src/a.ts:1');
      final s = leftEllipsis('packages/uploader/src/retry/backoff/strategy/exponential.ts:88', 30);
      expect(s.length, 30);
      expect(s, startsWith('…'));
      expect(s, endsWith('exponential.ts:88'));
    });
  });

  group('PullRequestProbe', () {
    test('a 404 is retried at 2s, 5s and 15s, then left alone', () {
      fakeAsync((async) {
        final s = _Script([null]);
        final probe = PullRequestProbe(s.load)..start();
        async.flushMicrotasks();
        expect(probe.answer, PrAnswer.none);
        expect(probe.shown, isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(s.reads.length, 2);
        async.elapse(const Duration(seconds: 5));
        expect(s.reads.length, 3);
        async.elapse(const Duration(seconds: 15));
        expect(s.reads.length, 4);
        async.elapse(const Duration(minutes: 5));
        expect(s.reads.length, 4);
        probe.dispose();
      });
    });

    test('retries stop in the background and resume in front', () {
      fakeAsync((async) {
        final s = _Script([null]);
        final probe = PullRequestProbe(s.load)..start();
        async.flushMicrotasks();
        probe.setForeground(false);
        async.elapse(const Duration(minutes: 1));
        expect(s.reads.length, 1);
        probe.setForeground(true);
        async.elapse(const Duration(seconds: 2));
        expect(s.reads.length, 2);
        probe.dispose();
      });
    });

    test('a linked PR polls every 60s only while shown, and reads on showing', () {
      fakeAsync((async) {
        final s = _Script([prJson()]);
        final probe = PullRequestProbe(s.load)..start();
        async.flushMicrotasks();
        expect(probe.answer, PrAnswer.linked);
        expect(probe.shown, isTrue);
        async.elapse(const Duration(minutes: 3));
        expect(s.reads.length, 1);
        probe.setVisible(true);
        async.flushMicrotasks();
        expect(s.reads.length, 2);
        async.elapse(const Duration(seconds: 60));
        expect(s.reads.length, 3);
        probe.setVisible(false);
        async.elapse(const Duration(minutes: 3));
        expect(s.reads.length, 3);
        probe.dispose();
      });
    });

    test("a turn's end skips the cache and gives a 404 its retries again", () {
      fakeAsync((async) {
        final s = _Script([null]);
        final probe = PullRequestProbe(s.load)..start();
        async.elapse(const Duration(minutes: 1));
        expect(s.reads.length, 4);
        probe.turnEnded();
        async.flushMicrotasks();
        expect(s.reads.last, isTrue);
        async.elapse(const Duration(seconds: 2));
        expect(s.reads.length, 6);
        probe.dispose();
      });
    });

    test('a failed read shows the tab and keeps the last pull request', () {
      fakeAsync((async) {
        final s = _Script([prJson(), Exception('down')]);
        final probe = PullRequestProbe(s.load)..start();
        async.flushMicrotasks();
        probe.read();
        async.flushMicrotasks();
        expect(probe.answer, PrAnswer.failed);
        expect(probe.shown, isTrue);
        expect(probe.view!.pullNumber, 1234);
        probe.dispose();
      });
    });
  });

  group('PullRequestPane', () {
    Future<PullRequestProbe> pump(WidgetTester tester, Map<String, dynamic> json, {bool dense = true}) async {
      final probe = PullRequestProbe(({bool refresh = false}) async => SessionPullRequest.fromJson(json));
      probe.start();
      await tester.pumpWidget(_wrap(PullRequestPane(probe: probe, dense: dense)));
      await tester.pump();
      return probe;
    }

    testWidgets('the phone folds passed checks and lists the failing and running ones', (tester) async {
      final probe = await pump(tester, prJson());
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('#1234'), findsOneWidget);
      expect(find.text('feat/retry → main'), findsOneWidget);
      expect(find.text('View on GitHub'), findsOneWidget);
      expect(find.text('build (linux)'), findsOneWidget);
      expect(find.text('3m 12s'), findsOneWidget);
      expect(find.text('e2e'), findsOneWidget);
      expect(find.text('unit'), findsNothing);
      await tester.tap(find.text('Show all 4'));
      await tester.pump();
      expect(find.text('unit'), findsOneWidget);
      // Reviews fold to the decision and a count until tapped.
      expect(find.text('Changes requested'), findsOneWidget);
      expect(find.text('2 reviewers'), findsOneWidget);
      expect(find.text('dana'), findsOneWidget); // the thread's author only
      probe.dispose();
    });

    testWidgets('the Mac lists every check and reviewer', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      addTearDown(tester.view.resetPhysicalSize);
      final probe = await pump(tester, prJson(), dense: false);
      expect(find.text('unit'), findsOneWidget);
      expect(find.text('lint'), findsOneWidget);
      expect(find.text('review-bot'), findsOneWidget);
      expect(find.text('bot'), findsOneWidget);
      probe.dispose();
    });

    testWidgets('a thread opens in full and its location keeps the file', (tester) async {
      final probe = await pump(tester, prJson());
      expect(find.text('outdated'), findsOneWidget);
      expect(find.text('packages/uploader/src/retry/backoff.ts:88'), findsOneWidget);
      await tester.tap(find.text('This retry never backs off.'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      probe.dispose();
    });

    testWidgets('degraded: identity and the reason, no lists', (tester) async {
      final probe = await pump(tester, prJson(degraded: true));
      expect(find.text('Fix flaky retry in uploader'), findsOneWidget);
      expect(find.textContaining('GitHub is rate limiting'), findsOneWidget);
      expect(find.text("This agent’s recorded review: approved"), findsOneWidget);
      expect(find.text('Checks'), findsNothing);
      expect(find.text('Unresolved threads'), findsNothing);
      probe.dispose();
    });

    testWidgets('a shared checkout and an ambiguous branch say so', (tester) async {
      final probe = await pump(
          tester, prJson(extra: {'linkedBy': 'head-branch', 'linkBranch': 'feat/retry', 'linkScope': 'shared', 'linkAmbiguous': true}));
      expect(find.textContaining('other sessions sharing'), findsOneWidget);
      expect(find.text('Branch feat/retry has more than one open pull request. Showing the first one.'), findsOneWidget);
      probe.dispose();
    });

    testWidgets('a read that failed with nothing to show offers a retry', (tester) async {
      var fail = true;
      final probe = PullRequestProbe(({bool refresh = false}) async {
        if (fail) throw Exception('down');
        return SessionPullRequest.fromJson(prJson());
      })
        ..start();
      await tester.pumpWidget(_wrap(PullRequestPane(probe: probe)));
      await tester.pump();
      expect(find.text('Couldn’t read this session’s pull request.'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('#1234'), findsOneWidget);
      probe.dispose();
    });
  });

  testWidgets("the Mac's PR tab sits after Git and shows only while the probe offers it", (tester) async {
    final answers = <Object?>[null];
    final probe = PullRequestProbe(({bool refresh = false}) async {
      final a = answers.first;
      return a == null ? null : SessionPullRequest.fromJson(a);
    }, ladder: const []);
    final panel = SessionPanel();
    panel.publish(PanelWorkspace(
      ref: const WorkspaceRef(agentId: 'a', agentName: 'A', sessionId: 's-1'),
      tasks: const [],
      pullRequest: probe,
    ));
    probe.start();
    await tester.pump();
    expect(panel.tabs, isNot(contains(PanelTab.pr)));
    answers[0] = prJson();
    await probe.read();
    expect(panel.tabs, [PanelTab.sessions, PanelTab.files, PanelTab.git, PanelTab.pr, PanelTab.tasks]);
    probe.dispose();
    panel.dispose();
  });

  testWidgets('the workspace sheet offers PR once linked, and opening it reads without a build-time notify', (tester) async {
    ArtifactsAvailability.debugSet('https://example.test/v1', false);
    final reads = <bool>[];
    final probe = PullRequestProbe(({bool refresh = false}) async {
      reads.add(refresh);
      return SessionPullRequest.fromJson(prJson());
    })
      ..start();
    addTearDown(probe.dispose);
    // The screen's own listener, as the session screen has one: a setState on an ancestor.
    var screenBuilds = 0;
    await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(FakeArtifactApi()),
      StatefulBuilder(builder: (context, setState) {
        screenBuilds++;
        probe.addListener(() => setState(() {}));
        return Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => openWorkspace(
                context,
                const WorkspaceRef(agentId: 'a', agentName: 'A', sessionId: 's-1'),
                tasks: const [],
                pullRequest: probe,
              ),
              child: const Text('open'),
            ),
          ),
        );
      }),
    ));
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('PR'), findsOneWidget);
    await tester.tap(find.text('PR'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('#1234'), findsOneWidget);
    expect(reads.length, greaterThan(1)); // the read on showing the segment
    expect(screenBuilds, greaterThan(1));
  });

  test("a probe the list hint kept from reading on open reads at a turn's end", () {
    fakeAsync((async) {
      final s = _Script([prJson()]);
      final probe = PullRequestProbe(s.load);
      async.elapse(const Duration(minutes: 1));
      expect(s.reads, isEmpty);
      probe.setVisible(true);
      async.flushMicrotasks();
      expect(s.reads, isEmpty);
      probe.turnEnded();
      async.flushMicrotasks();
      expect(s.reads, [true]);
      expect(probe.shown, isTrue);
      probe.dispose();
    });
  });
}
