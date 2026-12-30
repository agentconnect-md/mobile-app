import 'dart:async';

import 'package:agentconnect/core/api/agent_mcp.dart';
import 'package:agentconnect/core/api/agent_move.dart';
import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/features/agents/agent_detail_screen.dart';
import 'package:agentconnect/features/agents/agent_editor.dart';
import 'package:agentconnect/features/agents/agent_move_sheet.dart';
import 'package:agentconnect/features/agents/choice_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agent_fakes.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  Map<String, dynamic> daemon(String id, [Map<String, dynamic> more = const {}]) =>
      daemonJson({'daemonId': id, 'name': id, ...more});
  const builders = {
    'setId': 'g1',
    'name': 'Builders',
    'memberDaemonIds': ['d2', 'd3']
  };
  // Memory with the server, so that groups and Cloud are open to it.
  Map<String, dynamic> movable([Map<String, dynamic> more = const {}]) => agentJson({
        'memory': {'provider': 'managed', 'home': 'control-plane'},
        ...more
      });

  group('targets', () {
    List<MoveTarget> targets(Map<String, dynamic> agent, List<Map<String, dynamic>> daemons,
            {List<Map<String, dynamic>> groups = const [], List<String> orgServers = const []}) =>
        moveTargets(Agent.fromJson(agent),
            daemons: DaemonFacts.listFromJson(daemons, null),
            groups: DaemonGroup.listFromJson(groups),
            providers: [for (final n in orgServers) McpProvider(id: n, name: n)]);
    MoveBlock? block(Map<String, dynamic> target, {Map<String, dynamic>? agent, Map<String, dynamic> source = const {}}) =>
        targets(agent ?? movable(), [daemon('d1', source), daemon('d2', target)]).firstWhere((t) => t.id == 'd2').block;

    test('a daemon is judged as the server judges it', () {
      expect(block({}), isNull);
      expect(block({'approval': {'status': 'pending'}}), MoveBlock.approval);
      expect(block({'status': 'offline'}), MoveBlock.offline);
      expect(block({'status': 'draining'}), MoveBlock.offline);
      expect(block({'capabilities': {'features': ['other']}}), MoveBlock.outdated);
      expect(block({'load': {'agents': 4}, 'maxAgents': 4}), MoveBlock.full);
      expect(block({'load': {'agents': 4}, 'maxAgents': 0}), isNull); // no limit
      expect(block({'runtimeProfiles': [codexProfile]}), MoveBlock.runtime);
      expect(block({'runtimeProfiles': <Object>[]}), isNull); // nothing reported yet
    });

    test('a missing model stops it only when the list is confirmed', () {
      final old = {...claudeProfile, 'models': ['claude-haiku']};
      expect(block({'runtimeProfiles': [old]}), MoveBlock.model);
      expect(block({'runtimeProfiles': [{...old, 'modelsSource': 'cached'}]}), isNull);
      expect(block({'runtimeProfiles': [{...old, 'models': <String>[]}]}), isNull);
      expect(block({'runtimeProfiles': [old]}, agent: movable({'model': null})), isNull);
    });

    test('an MCP server that lives on the old daemon stops it; one it can\'t place does not', () {
      final agent = movable({'mcpServers': ['files']});
      const files = {
        'mcpServers': [
          {'name': 'files', 'transport': 'stdio'}
        ]
      };
      expect(block({}, agent: agent, source: files), MoveBlock.mcp);
      expect(block(files, agent: agent, source: files), isNull);
      expect(block({}, agent: agent), isNull); // perhaps the organization's, not visible to me
      final http = targets(agent, [
        daemon('d1'),
        daemon('d2', {'runtimeProfiles': [{...claudeProfile, 'mcpCapabilities': {'http': false, 'sse': false}}]})
      ], orgServers: ['files']);
      expect(http.last.block, MoveBlock.mcp);
    });

    test('a group or Cloud: any online daemon that fits is enough', () {
      List<MoveTarget> of(Map<String, dynamic> d2, Map<String, dynamic> d3, [Map<String, dynamic>? agent]) => targets(
          agent ?? movable(),
          [daemon('d1'), daemon('d2', d2), daemon('d3', d3), daemon('c1', {'cloud': true, 'status': 'offline'})],
          groups: [builders, {'setId': 'g2', 'name': 'Empty', 'memberDaemonIds': <String>[]}]);
      final full = {'load': {'agents': 1}, 'maxAgents': 1};
      final some = of(full, {});
      expect([for (final t in some) (t.kind, t.id)], [
        (MoveKind.cloud, ''),
        (MoveKind.group, 'g1'),
        (MoveKind.group, 'g2'),
        (MoveKind.daemon, 'd1'),
        (MoveKind.daemon, 'd3'),
        (MoveKind.daemon, 'd2'),
      ]);
      expect([for (final t in some) t.block],
          [MoveBlock.noneOnline, null, MoveBlock.emptyGroup, null, null, MoveBlock.full]);
      expect(of(full, full)[1].block, MoveBlock.full);
      expect(of({'status': 'offline'}, {'status': 'offline'}).firstWhere((t) => t.id == 'g1').block, MoveBlock.noneOnline);
      // Memory kept on the daemon can't go to a group, but can be left behind for another daemon.
      final own = of({}, {}, agentJson({'memory': null}));
      expect(own.firstWhere((t) => t.id == 'g1').block, MoveBlock.memory);
      expect(own.firstWhere((t) => t.id == 'd2').block, isNull);
    });

    test('Cloud only when it is visible or the agent is there', () {
      expect(targets(movable(), [daemon('d1')]).map((t) => t.kind), [MoveKind.daemon]);
      final there = movable({'placementKind': 'set', 'setId': 'x', 'daemonId': null});
      expect(targets(there, [daemon('d1')]).first.kind, MoveKind.cloud);
      expect(placeOf(Agent.fromJson(there), const []), 'cloud');
      expect(placeOf(Agent.fromJson(there), const [DaemonGroup(id: 'x', name: 'X')]), 'group:x');
      expect(placeOf(Agent.fromJson(movable({'daemonId': null})), const []), isNull);
    });

    test('where it is now must be online and new enough', () {
      MoveBlock? leave(Map<String, dynamic> d1, [Map<String, dynamic>? agent]) =>
          leaveBlock(Agent.fromJson(agent ?? movable()), DaemonFacts.listFromJson([daemon('d1', d1)], null));
      expect(leave({}), isNull);
      expect(leave({'status': 'offline'}), MoveBlock.offline);
      expect(leave({'capabilities': {'features': ['x']}}), MoveBlock.outdated);
      expect(leave({}, movable({'daemonId': 'not-visible'})), isNull);
      expect(leave({'status': 'offline'}, movable({'placementKind': 'set', 'setId': 'g'})), isNull);
    });
  });

  test('every refusal the server is known to give has words of its own', () {
    String text(int status, String m, [String? code]) =>
        agentMoveError(l, ApiException(status, code, m), from: 'A', to: 'B').$1;
    final known = {
      text(402, 'x', 'ORG_SUSPENDED'): l.moveErrFunding,
      text(503, 'x', 'ORG_STANDING_UNAVAILABLE'): l.moveErrFundingUnknown,
      text(404, 'daemon not found'): l.moveErrGone,
      text(404, 'member set not found'): l.moveErrGone,
      text(409, 'source daemon is not ready'): l.moveLeaveOffline('A'),
      text(409, 'source daemon does not support agent moves'): l.moveLeaveOutdated('A'),
      text(409, 'this agent keeps its memory on the daemon it runs on; switch its memory home'):
          l.moveErrTarget('B', l.moveBlockMemory),
      text(409, 'target daemon is not ready'): l.moveErrTarget('B', 'offline'),
      text(409, 'no daemon in the target member set is ready'):
          l.moveErrTarget('B', 'no daemon is online there right now'),
      text(409, 'target daemon is at agent capacity'): l.moveErrTarget('B', 'runs as many agents as it can'),
      text(409, 'target daemon does not support agent moves'): l.moveErrTarget('B', 'needs an update first'),
      text(409, 'target daemon does not support model m for runtime r'): l.moveErrTarget('B', l.moveErrModelGone),
      text(409, 'target daemon does not support runtime r'): l.moveErrTarget('B', l.moveErrRuntimeGone),
      text(409, 'target daemon cannot attach MCP server s'): l.moveErrTarget('B', l.moveErrMcpGone),
      text(409, 'agent is already being modified or moved; refresh and retry'): l.moveErrBusy,
    };
    known.forEach((got, want) => expect(got, want));
    final (other, console) = agentMoveError(l, ApiException(409, null, 'something new'), from: 'A', to: 'B');
    expect((other, console), (l.moveErrOther, true));
  });

  Future<FakeAgentApi> open(WidgetTester tester, [FakeAgentApi? api]) async {
    tester.view
      ..physicalSize = const Size(1125, 3600)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final a = api ?? FakeAgentApi(agent: movable());
    if (api == null) {
      a
        ..daemons = [daemon('d1', {'name': 'mac-mini'}), daemon('d2', {'name': 'studio'}), daemon('d3', {'name': 'old', 'status': 'offline'})]
        ..groupRows = [builders];
    }
    final app = FakeAgentApp(a);
    await app.withLists();
    addTearDown(() => app.orgData?.dispose());
    await tester.pumpWidget(wrapAgentApp(app, AgentDetailScreen(agent: agentOf(a))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.fieldDaemon));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMoveSheet), findsOneWidget);
    return a;
  }

  Finder row(String name) => find.widgetWithText(ChoiceRow, name);
  Finder button(String label) => find.descendant(of: find.byType(AgentMoveSheet), matching: find.widgetWithText(FilledButton, label));
  bool canMove(WidgetTester t) => t.widget<FilledButton>(button(l.moveAction)).onPressed != null;
  Finder answer(String label) => find.text(label).last;

  /// Chooses [name] and confirms.
  Future<void> move(WidgetTester tester, String name) async {
    await tester.tap(row(name));
    await tester.pumpAndSettle();
    await tester.tap(button(l.moveAction));
    await tester.pumpAndSettle();
    await tester.tap(answer(l.moveAction));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('${platform.name}: moving names both places, says what is lost, and shows the new one', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final api = await open(tester);
        expect(canMove(tester), isFalse);
        expect(tester.widget<ChoiceRow>(row('old')).choice.enabled, isFalse);
        expect(find.text(l.moveBlockOffline), findsOneWidget);
        await tester.tap(row('studio'));
        await tester.pumpAndSettle();
        await tester.tap(button(l.moveAction));
        await tester.pumpAndSettle();
        expect(find.text(l.moveConfirmTitle('Deploy bot', 'studio')), findsOneWidget);
        expect(find.text(l.moveConfirmBodyMemory('mac-mini', 'studio')), findsOneWidget);
        await tester.tap(answer(l.cancel));
        await tester.pumpAndSettle();
        expect(api.moves, isEmpty);
        await move(tester, 'studio');
        await tester.pumpAndSettle();
        expect(api.moves, [
          {'placementKind': 'daemon', 'daemonId': 'd2'}
        ]);
        expect(find.byType(AgentMoveSheet), findsNothing);
        expect(find.text('studio'), findsOneWidget);
        expect(find.text(l.moveDone), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('to a group; memory on the daemon is said to stay behind', (tester) async {
    final api = await open(tester);
    await move(tester, 'Builders');
    await tester.pumpAndSettle();
    expect(api.moves.single, {'placementKind': 'set', 'setId': 'g1'});
    expect(find.text('Builders'), findsOneWidget);
    api.agentRow = agentJson({'memory': null});
    await tester.tap(find.text(l.fieldDaemon));
    await tester.pumpAndSettle();
    expect(find.text(l.moveBlockMemory), findsOneWidget);
    await tester.tap(row('studio'));
    await tester.pumpAndSettle();
    await tester.tap(button(l.moveAction));
    await tester.pumpAndSettle();
    expect(find.text(l.moveConfirmBody('mac-mini', 'studio')), findsOneWidget);
  });

  testWidgets('the current daemon is offline: explained, nothing to press, no force', (tester) async {
    final api = await open(
        tester,
        FakeAgentApi(agent: movable())
          ..daemons = [daemon('d1', {'name': 'mac-mini', 'status': 'offline'}), daemon('d2', {'name': 'studio'})]
          ..groupRows = null);
    expect(find.text(l.moveLeaveOffline('mac-mini')), findsOneWidget);
    await tester.tap(row('studio'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(canMove(tester), isFalse);
    expect(find.textContaining('orce'), findsNothing);
    expect(api.moves, isEmpty);
  });

  testWidgets('402 and 503: nothing moved, and why', (tester) async {
    final api = await open(tester);
    api.moveError = ApiException(402, 'ORG_SUSPENDED', 'suspended');
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(find.text(l.moveErrFunding), findsOneWidget);
    expect(find.text(l.openInConsole), findsOneWidget);
    api.moveError = ApiException(503, 'ORG_STANDING_UNAVAILABLE', 'unknown');
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(find.text(l.moveErrFundingUnknown), findsOneWidget);
    // The server tried and put it back.
    api.moveError = ApiException(503, null, 'target daemon bootstrap failed');
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(find.text(l.moveErrFailed('mac-mini')), findsOneWidget);
    // It tried and could not put it back.
    api.movesAnyway = true;
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(find.text(l.moveErrHalf('studio')), findsOneWidget);
    expect(api.moves, hasLength(4));
  });

  testWidgets('no answer, but it moved: seen by reading the agent, not by sending again', (tester) async {
    final api = await open(tester);
    api
      ..moveError = NetworkException()
      ..movesAnyway = true;
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(api.moves, hasLength(1));
    expect(find.byType(AgentMoveSheet), findsNothing);
    expect(find.text('studio'), findsOneWidget);
  });

  testWidgets('no answer and still in the old place: only looking again is offered, also after reopening',
      (tester) async {
    final api = await open(tester);
    api.moveError = NetworkException();
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(find.text(l.moveUnsure('mac-mini')), findsOneWidget);
    expect(button(l.moveAction), findsNothing);
    await tester.tap(button(l.moveCheck));
    await tester.pumpAndSettle();
    expect(find.text(l.moveUnsure('mac-mini')), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.fieldDaemon));
    await tester.pumpAndSettle();
    expect(button(l.moveCheck), findsOneWidget);
    api.change({'daemonId': 'd2', 'daemonName': 'studio'});
    await tester.tap(button(l.moveCheck));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMoveSheet), findsNothing);
    expect(find.text('studio'), findsOneWidget);
    expect(api.moves, hasLength(1));
  });

  testWidgets('closed while it moves and opened again: no second move', (tester) async {
    final api = await open(tester);
    final gate = api.moveGate = Completer<void>();
    await move(tester, 'studio');
    expect(find.text(l.moveMoving), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(l.fieldDaemon));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.moveMoving), findsOneWidget);
    expect(tester.widget<FilledButton>(find.descendant(of: find.byType(AgentMoveSheet), matching: find.byType(FilledButton))).onPressed, isNull);
    gate.complete();
    await tester.pumpAndSettle();
    expect(api.moves, hasLength(1));
    expect(find.byType(AgentMoveSheet), findsNothing);
    expect(find.byType(AgentDetailScreen), findsOneWidget);
  });

  testWidgets('someone moved it since the list was read: nothing is sent', (tester) async {
    final api = await open(tester);
    api.change({'daemonId': 'd3', 'daemonName': 'old'});
    await move(tester, 'studio');
    await tester.pumpAndSettle();
    expect(api.moves, isEmpty);
    expect(find.text(l.moveErrElsewhere), findsOneWidget);
  });

  testWidgets('the page names a group or Cloud, which no single daemon stands for', (tester) async {
    Future<void> shows(Map<String, dynamic> place, String name, {List<Map<String, dynamic>>? groups}) async {
      final api = FakeAgentApi(agent: movable({'daemonId': null, 'daemonName': null, ...place}))..groupRows = groups;
      await tester.pumpWidget(
          wrapAgentApp(FakeAgentApp(api), AgentDetailScreen(key: ValueKey(name), agent: agentOf(api))));
      await tester.pumpAndSettle();
      final field = find.ancestor(of: find.text(l.fieldDaemon), matching: find.byType(Wrap));
      expect(find.descendant(of: field, matching: find.text(name)), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }

    await shows({'placementKind': 'pool'}, l.moveCloud);
    await shows({'placementKind': 'set', 'setId': 'cloud'}, l.moveCloud, groups: [builders]);
    await shows({'placementKind': 'set', 'setId': 'g1'}, 'Builders', groups: [builders]);
  });

  testWidgets('an unplaced agent can\'t be moved here', (tester) async {
    final api = FakeAgentApi(agent: movable({'daemonId': null, 'daemonName': 'none'}));
    await tester.pumpWidget(wrapAgentApp(FakeAgentApp(api), AgentDetailScreen(agent: agentOf(api))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.fieldDaemon));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMoveSheet), findsNothing);
  });

  test('long after an unanswered move, an agent in its old place was not moved', () async {
    var now = DateTime(2026, 12, 30, 9);
    final api = FakeAgentApi(agent: movable())..moveError = NetworkException();
    final move = AgentMove(AgentEditor(api, 'org', 'a1'), now: () => now);
    const to = MoveTarget(kind: MoveKind.daemon, id: 'd2', name: 'studio');
    await move.start(agentOf(api), to, const []);
    expect(move.state, MoveState.unsure);
    await move.start(agentOf(api), to, const []); // not while it is unsure
    expect(api.moves, hasLength(1));
    api.readError = NetworkException();
    await move.check();
    expect((move.state, move.unread), (MoveState.unsure, true));
    api.readError = null;
    now = now.add(const Duration(minutes: 6));
    await move.check();
    expect(move.state, MoveState.failed);
    expect(move.error, isA<MoveFailed>());
  });

  group('a 503', () {
    const to = MoveTarget(kind: MoveKind.daemon, id: 'd2', name: 'studio');
    Future<(FakeAgentApi, AgentMove)> start(String? message, {bool moves = false, bool unreadable = false}) async {
      final api = FakeAgentApi(agent: movable())
        ..moveError = ApiException(503, null, message)
        ..movesAnyway = moves;
      final from = agentOf(api);
      final move = AgentMove(AgentEditor(api, 'org', 'a1'));
      // The read before the move works, the one after it may not.
      if (unreadable) {
        api.moveGate = Completer<void>();
        final done = move.start(from, to, const []);
        await pumpEventQueue();
        api.readError = NetworkException();
        api.moveGate!.complete();
        await done;
      } else {
        await move.start(from, to, const []);
      }
      return (api, move);
    }

    test('of a gateway leaves the move open, with or without a message', () async {
      for (final m in [null, 'Service Unavailable', 'no healthy upstream', 'no healthy target available']) {
        final (api, move) = await start(m);
        expect(move.state, MoveState.unsure, reason: m);
        await move.start(agentOf(api), to, const []);
        expect(api.moves, hasLength(1));
      }
    });

    test('of the server is remembered when the agent can\'t be read at first', () async {
      for (final (moves, error) in [(true, isA<MovedHalf>()), (false, isA<MoveFailed>())]) {
        final (api, move) = await start('target daemon bootstrap failed', moves: moves, unreadable: true);
        expect((move.state, move.unread), (MoveState.unsure, true));
        api.readError = null;
        await move.check();
        expect(move.state, MoveState.failed);
        expect(move.error, error);
      }
    });
  });
}
