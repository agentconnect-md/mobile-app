import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/pull_request.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/pull_request/instructions.dart';
import 'package:agentconnect/features/pull_request/merge_bar.dart';
import 'package:agentconnect/features/pull_request/pull_request_pane.dart';
import 'package:agentconnect/features/pull_request/pull_request_probe.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pull_request_test.dart' show prJson;

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

ChatController _chat(List<Map<String, dynamic>> sent) =>
    ChatController(client: ApiClient('https://api.example.test/v1', _NoTokens()), orgId: 'o', agentId: 'a')
      ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));

String _ready({int participants = 1}) => jsonEncode({
      'type': 'ready',
      'conversationId': 'c',
      'participants': [
        for (var i = 0; i < participants; i++) {'agentId': 'a$i', 'name': 'A$i'}
      ],
      'features': const <String>[],
    });

String _ack(String turnId) =>
    jsonEncode({'type': 'ack', 'ack': {'accepted': true, 'turnId': turnId, 'agentId': 'a'}});

String _done(String turnId) =>
    jsonEncode({'type': 'done', 'done': {'conversationId': 'c', 'turnId': turnId, 'stopReason': 'end_turn'}});

/// A posted turn's text, from the frame the chat wrote.
String _textOf(Map<String, dynamic> frame) => frame['text'] as String;

void main() {
  group('a standalone turn', () {
    test('goes only while nothing runs, and is never queued or steered', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent);
      c.debugFrame(_ready());
      expect(c.standaloneIdle, isTrue);
      expect(c.sendStandalone('fix it'), isTrue);
      final id = sent.last['turnId'] as String;
      expect(_textOf(sent.last), 'fix it');
      c.debugFrame(_ack(id));
      expect(c.standaloneIdle, isFalse);
      final before = sent.length;
      expect(c.sendStandalone('again'), isFalse);
      expect(sent.length, before);
      expect(c.queue, isEmpty);
      c.debugFrame(_done(id));
      expect(c.standaloneIdle, isTrue);
      c.dispose();
    });

    test('is not offered with more than one agent', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready(participants: 2));
      expect(c.standaloneIdle, isFalse);
      expect(c.sendStandalone('fix it'), isFalse);
      c.dispose();
    });
  });

  group('instructions (copies of the console text, decision 13)', () {
    test('Auto-fix names every thread and asks to resolve what it fixes', () {
      expect(
        autoFixInstruction(SessionPullRequest.fromJson(prJson())),
        'Fix the unresolved review threads on pull request #1234 (example-org/example-repo):\n'
        '\n'
        '1. packages/uploader/src/retry/backoff.ts:88 — dana: This retry never backs off.\n'
        '\n'
        'Address each thread in this session’s worktree, commit and push the fixes, then resolve the threads you fixed on GitHub.',
      );
    });

    test('Create pull request publishes the branch when needed and names the base', () {
      expect(
        createPullRequestInstruction('feat/retry', 'origin/feat/retry', 'main'),
        'Open a pull request for this session’s branch (feat/retry):\n'
        '\n'
        '1. Commit anything outstanding in this worktree that belongs in the pull request.\n'
        '2. Push the branch to its upstream (origin/feat/retry).\n'
        '3. If the branch already has an open pull request, reply with its URL instead of opening another; otherwise create one against main and reply with its URL.',
      );
      final bare = createPullRequestInstruction(null, null, null);
      expect(bare, startsWith('Open a pull request for this session’s branch:'));
      expect(bare, contains('`git push -u`'));
      expect(bare, contains('against the branch this worktree was created from'));
      expect(baseBranchOf('origin/main'), 'main');
      expect(baseBranchOf('develop'), 'develop');
      expect(baseBranchOf(null), isNull);
    });
  });

  group('the pane', () {
    late List<String> posts;
    late bool ready;
    late ChatHandle turns;

    setUp(() {
      posts = [];
      ready = true;
      turns = ChatHandle.bound(() => ready, (t) {
        if (!ready) return false;
        posts.add(t);
        ready = false;
        return true;
      });
    });

    Future<PullRequestProbe> pump(WidgetTester tester, Map<String, dynamic>? json,
        {bool canWrite = true, PrBranch? branch}) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final probe = PullRequestProbe(({bool refresh = false}) async => json == null ? null : SessionPullRequest.fromJson(json),
          ladder: const [])
        ..start();
      addTearDown(probe.dispose);
      await tester.pump();
      if (branch != null) probe.branch = branch;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PullRequestPane(
            probe: probe,
            actions: PullRequestActions(
              merge: (_) async => true,
              setAutoMerge: (on) async => AutoMergeState(armed: on),
              canWrite: canWrite,
              turns: turns,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return probe;
    }

    testWidgets('Auto-fix posts the threads in one tap and waits for its turn', (tester) async {
      await pump(tester, prJson());
      await tester.tap(find.text('Auto-fix'));
      await tester.pump();
      expect(posts, [autoFixInstruction(SessionPullRequest.fromJson(prJson()))]);
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Auto-fix')).onPressed, isNull);
      // The turn ends: the button comes back.
      ready = true;
      turns.changed();
      await tester.pumpAndSettle();
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Auto-fix')).onPressed, isNotNull);
    });

    testWidgets('a running turn disables Auto-fix and says why', (tester) async {
      ready = false;
      await pump(tester, prJson());
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Auto-fix')).onPressed, isNull);
      expect(find.textContaining('A turn is already running'), findsOneWidget);
    });

    testWidgets('a view-only sign-in sees Auto-fix disabled with the consent-page hint', (tester) async {
      await pump(tester, prJson(), canWrite: false);
      expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Auto-fix')).onPressed, isNull);
      expect(find.textContaining('to ask the agent, sign in again'), findsOneWidget);
    });

    testWidgets('no pull request: Create pull request with the branch, then Ask again', (tester) async {
      await pump(tester, null, branch: const PrBranch(branch: 'feat/retry', base: 'main'));
      expect(find.textContaining('Branch feat/retry isn’t tracking a remote branch yet'), findsOneWidget);
      await tester.tap(find.text('Create pull request'));
      await tester.pump();
      expect(posts, [createPullRequestInstruction('feat/retry', null, 'main')]);
      ready = true;
      turns.changed();
      await tester.pumpAndSettle();
      expect(find.text('Ask again'), findsOneWidget);
      expect(find.textContaining('A pull request was requested'), findsOneWidget);
    });
  });
}
