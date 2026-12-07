import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/pull_request.dart';
import 'package:agentconnect/features/pull_request/merge_bar.dart';
import 'package:agentconnect/features/pull_request/pull_request_pane.dart';
import 'package:agentconnect/features/pull_request/pull_request_probe.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pull_request_test.dart' show prJson;

/// The server side of one session's pull request: what the read answers, and the writes it received.
class _Server {
  Map<String, dynamic> pr = prJson();
  final reads = <bool>[];
  final merges = <String>[];
  final arms = <bool>[];
  Object? mergeError;
  Object? armError;

  /// The next refreshing read fails.
  bool failRefresh = false;

  Future<SessionPullRequest?> load({bool refresh = false}) async {
    reads.add(refresh);
    if (refresh && failRefresh) {
      failRefresh = false;
      throw ApiException(503);
    }
    return SessionPullRequest.fromJson(pr);
  }

  PullRequestActions actions({bool canWrite = true}) => PullRequestActions(
        canWrite: canWrite,
        merge: (head) async {
          merges.add(head);
          final e = mergeError;
          mergeError = null;
          if (e != null) throw e;
          return true;
        },
        setAutoMerge: (on) async {
          arms.add(on);
          final e = armError;
          armError = null;
          if (e != null) throw e;
          return AutoMergeState(armed: on);
        },
      );
}

void main() {
  Future<(PullRequestProbe, _Server)> pump(WidgetTester tester, {_Server? server, bool canWrite = true}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = server ?? _Server();
    final probe = PullRequestProbe(s.load)..start();
    addTearDown(probe.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: PullRequestPane(probe: probe, actions: s.actions(canWrite: canWrite))),
    ));
    await tester.pump();
    return (probe, s);
  }

  FilledButton mergeButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Merge'));

  testWidgets('Merge confirms in a sheet read afresh and sends the head it showed', (tester) async {
    final (_, s) = await pump(tester);
    expect(s.reads, everyElement(isFalse));
    await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
    await tester.pumpAndSettle();
    // The sheet's own fresh read, skipping the server's cache.
    expect(s.reads.last, isTrue);
    expect(find.text('Merge #1234?'), findsOneWidget);
    expect(find.text('Squash and merge'), findsWidgets);
    expect(find.text('1 check failing'), findsOneWidget);
    // A later read with a new head does not change what the open sheet sends.
    s.pr = prJson(extra: {'headOid': 'sha_NEWER'});
    await tester.tap(find.text('Confirm merge'));
    await tester.pumpAndSettle();
    expect(s.merges, ['sha_HEAD']);
    expect(find.text('Merge #1234?'), findsNothing);
  });

  testWidgets('a failed fresh read keeps Confirm off rather than confirming an older snapshot', (tester) async {
    final (_, s) = await pump(tester);
    s.failRefresh = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
    await tester.pumpAndSettle();
    // The sheet says so (the pane behind it too) and offers no Confirm.
    expect(find.text('Couldn’t read this session’s pull request.'), findsWidgets);
    expect(find.text('Confirm merge'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm merge'));
    await tester.pumpAndSettle();
    expect(s.merges, ['sha_HEAD']);
  });

  testWidgets('a moved head reads again and asks again', (tester) async {
    final (_, s) = await pump(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Merge'));
    await tester.pumpAndSettle();
    s.mergeError = ApiException(409, prHeadMoved);
    s.pr = prJson(extra: {'headOid': 'sha_NEWER'});
    await tester.tap(find.text('Confirm merge'));
    await tester.pumpAndSettle();
    expect(find.text('New commits were pushed — review again.'), findsOneWidget);
    await tester.tap(find.text('Confirm merge'));
    await tester.pumpAndSettle();
    expect(s.merges, ['sha_HEAD', 'sha_NEWER']);
  });

  testWidgets('Merge when ready is confirmed once on and not off', (tester) async {
    final server = _Server()..pr = prJson(extra: {'autoMergeArmed': false});
    final (_, s) = await pump(tester, server: server);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Merge when ready?'), findsOneWidget);
    s.pr = prJson(extra: {'autoMergeArmed': true, 'autoMergeWaitingOn': 'checks running: e2e', 'autoMergePlacement': 'sandbox'});
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(s.arms, [true]);
    expect(find.text('Squash · waiting on checks running: e2e'), findsOneWidget);
    expect(find.textContaining('reclaiming the sandbox'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Merge when ready?'), findsNothing);
    expect(s.arms, [true, false]);
  });

  testWidgets('an arm refused as mergeable now opens the confirmed Merge', (tester) async {
    final server = _Server()
      ..pr = prJson(extra: {'autoMergeArmed': false})
      ..armError = ApiException(409, autoMergeAlreadyMergeable);
    await pump(tester, server: server);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('Merge #1234?'), findsOneWidget);
  });

  testWidgets('a sleeping sandbox says how to wake it', (tester) async {
    final server = _Server()
      ..pr = prJson(extra: {'autoMergeArmed': false})
      ..armError = ApiException(409, autoMergeSandboxAsleep);
    await pump(tester, server: server);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sandbox is asleep'), findsOneWidget);
  });

  testWidgets('a view-only sign-in sees the bar disabled and where to allow changes', (tester) async {
    await pump(tester, canWrite: false);
    expect(mergeButton(tester).onPressed, isNull);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    expect(find.textContaining('allow changes on the consent page'), findsOneWidget);
  });

  testWidgets('a server without canMerge offers no writes; a caller who may not send sees why', (tester) async {
    final older = _Server()..pr = (prJson()..remove('canMerge'));
    await pump(tester, server: older);
    expect(mergeButton(tester).onPressed, isNull);
    expect(find.textContaining('needs a newer AgentConnect server'), findsOneWidget);

    final forbidden = _Server()..pr = prJson(extra: {'canMerge': false});
    await pump(tester, server: forbidden);
    expect(find.widgetWithText(FilledButton, 'Merge'), findsNothing);
    expect(find.text('Only people who can send messages in this session can merge its pull request.'), findsOneWidget);
  });

  testWidgets('no merge bar for a merged or degraded pull request', (tester) async {
    await pump(tester, server: _Server()..pr = prJson(state: 'merged'));
    expect(find.widgetWithText(FilledButton, 'Merge'), findsNothing);
    await pump(tester, server: _Server()..pr = prJson(degraded: true));
    expect(find.widgetWithText(FilledButton, 'Merge'), findsNothing);
  });

  test('the reasons the bar is off come in order', () async {
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    final actions = _Server().actions();
    SessionPullRequest pr(Map<String, Object?> extra) => SessionPullRequest.fromJson(prJson(extra: extra));
    expect(mergeBarBlock(l, pr({}), actions), isNull);
    expect(mergeBarBlock(l, pr({'canArmAutoMerge': false}), actions), l.prAgentCantMerge);
    expect(mergeBarBlock(l, pr({'canMerge': false, 'canArmAutoMerge': false}), actions), l.prMergeForbidden);
    expect(mergeBarBlock(l, pr({}), _Server().actions(canWrite: false)), l.prViewOnlyMerge);
  });
}
