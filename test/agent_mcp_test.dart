import 'dart:async';

import 'package:agentconnect/core/api/agent_mcp.dart';
import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/features/agents/agent_console.dart';
import 'package:agentconnect/features/agents/agent_detail_screen.dart';
import 'package:agentconnect/features/agents/agent_mcp_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agent_fakes.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  Map<String, dynamic> provider(String id, [Map<String, dynamic> more = const {}]) =>
      {'id': 'id-$id', 'name': id, 'kind': 'direct', ...more};

  /// Uses github, and one this member can't see; linear, sentry and the daemon's own files are off.
  FakeAgentApi withServers() => FakeAgentApi(agent: agentJson({'mcpServers': ['github', 'secret']}))
    ..daemons = [
      daemonJson({
        'mcpServers': [
          {'name': 'files', 'transport': 'stdio'}
        ]
      })
    ]
    ..mcpProviderRows = [
      provider('github', {'kind': 'open_connector', 'connectorStatus': 'connected'}),
      provider('linear', {'kind': 'open_connector', 'connectorStatus': 'reauth_required'}),
      provider('sentry', {'oauth': {'status': 'pending'}}),
    ]
    ..mcpToolRows = {
      'id-github': {
        'fetchedAt': '2026-12-30T07:00:00.000Z',
        'failure': null,
        'tools': [
          {'name': 'get_issue', 'description': 'Reads an issue.', 'group': 'readOnly'},
          {'name': 'merge', 'group': 'write'},
          {'name': 'comment', 'group': 'write'},
          {'name': 'new_tool'},
        ],
      },
    }
    ..mcpPolicyRows = [
      {
        'providerId': 'id-github',
        'allowTools': ['get_issue', 'gone_tool'],
        'approvalTools': ['comment'],
        'askTools': <String>[],
      }
    ];

  Future<FakeAgentApi> open(WidgetTester tester, [FakeAgentApi? api]) async {
    tester.view
      ..physicalSize = const Size(1125, 3600)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final a = api ?? withServers();
    final app = FakeAgentApp(a);
    await app.withLists();
    addTearDown(() => app.orgData?.dispose());
    await tester.pumpWidget(wrapAgentApp(app, AgentDetailScreen(agent: agentOf(a))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.mcpTitle));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMcpScreen), findsOneWidget);
    return a;
  }

  Finder toggle(String name) =>
      find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name && w.child is Switch);
  Switch switchOf(WidgetTester t, String name) => (t.widget<Semantics>(toggle(name)).child! as Switch);
  Future<void> flip(WidgetTester tester, String name) async {
    await tester.tap(toggle(name));
    await tester.pumpAndSettle();
  }

  test('rows: in use first, then what the runtime can take', () {
    const seen = [McpProvider(id: '1', name: 'zeta'), McpProvider(id: '2', name: 'alpha')];
    List<(String, McpGap?)> rows(bool Function(String) takes, [List<String> saved = const ['zeta', 'secret']]) => [
          for (final r in mcpRows(
              saved: saved, providers: seen, daemonServers: const {'files': 'stdio', 'web': 'sse'}, takes: takes))
            (r.name, r.gap)
        ];
    expect(rows((_) => true), [
      ('secret', McpGap.hidden),
      ('zeta', null),
      ('alpha', null),
      ('files', null),
      ('web', null),
    ]);
    expect(rows((t) => t == 'stdio'), [('secret', McpGap.hidden), ('zeta', McpGap.transport), ('files', null)]);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('${platform.name}: turning one on saves at once and keeps the name I can\'t see', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final api = await open(tester);
        expect(find.text(l.mcpFooter), findsOneWidget);
        expect(switchOf(tester, 'github').value, isTrue);
        expect(switchOf(tester, 'linear').value, isFalse);
        await flip(tester, 'linear');
        expect(api.agentRow['mcpServers'], ['github', 'secret', 'linear']);
        expect((api.patches.single! as Map).keys, unorderedEquals(['mcpServers', 'expectedLastModifiedAt']));
        expect(switchOf(tester, 'linear').value, isTrue);
        await flip(tester, 'github');
        expect(api.agentRow['mcpServers'], ['secret', 'linear']);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('each server says what it is and what it needs', (tester) async {
    await open(tester);
    expect(find.text(l.mcpHidden), findsOneWidget);
    expect(find.text(l.mcpSignInExpired), findsOneWidget);
    expect(find.text(l.mcpSignInPending), findsOneWidget);
    expect(find.text(l.mcpConnector), findsOneWidget);
    expect(find.text(l.mcpOnDaemon), findsOneWidget);
    // One that is hidden can be turned off, and then not on again.
    await flip(tester, 'secret');
    expect(switchOf(tester, 'secret').value, isFalse);
    expect(switchOf(tester, 'secret').onChanged, isNull);
  });

  testWidgets('a change made meanwhile: the one name is changed again, once', (tester) async {
    final api = await open(tester);
    api.beforeWrite = () => api.change({'mcpServers': ['github', 'secret', 'files']});
    await flip(tester, 'linear');
    expect(api.patches, hasLength(2));
    expect(api.agentRow['mcpServers'], ['github', 'secret', 'files', 'linear']);
    expect(switchOf(tester, 'files').value, isTrue);
    expect(find.text(l.agentErrChanged), findsNothing);
  });

  testWidgets('a second conflict is not tried again', (tester) async {
    final api = await open(tester);
    api.writeError = ApiException(409, 'AGENT_CHANGED', 'agent changed');
    await flip(tester, 'linear');
    expect(api.patches, hasLength(2));
    expect(switchOf(tester, 'linear').value, isFalse);
    expect(find.text(l.mcpErrChanged), findsOneWidget);
  });

  testWidgets('a failed save puts the switch back and says why', (tester) async {
    final api = await open(tester);
    api.writeError = NetworkException();
    final answer = api.writeGate = Completer<void>();
    await tester.tap(toggle('linear'));
    await tester.pump();
    expect(switchOf(tester, 'linear').value, isTrue);
    expect(switchOf(tester, 'github').onChanged, isNull); // one at a time
    answer.complete();
    await tester.pumpAndSettle();
    expect(switchOf(tester, 'linear').value, isFalse);
    expect(switchOf(tester, 'github').onChanged, isNotNull);
    expect(find.text(l.errNetwork), findsOneWidget);
    api.writeError = ApiException(403, null, 'you do not have access to MCP provider "linear"');
    await flip(tester, 'linear');
    expect(find.text(l.mcpErrNoAccess), findsOneWidget);
  });

  testWidgets('a refresh that began before a save does not put the switch back', (tester) async {
    final api = await open(tester);
    final providers = api.providersGate = Completer<void>();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await flip(tester, 'linear');
    expect(switchOf(tester, 'linear').value, isTrue);
    providers.complete();
    await tester.pumpAndSettle();
    expect(switchOf(tester, 'linear').value, isTrue);
  });

  testWidgets('restrictions are read, and changed in the console', (tester) async {
    final api = await open(tester);
    expect(find.text('2 allowed · 1 needs approval · the rest blocked'), findsOneWidget);
    expect(find.text(l.mcpFullAccess), findsNWidgets(2));
    await tester.tap(find.text('github'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMcpToolsScreen), findsOneWidget);
    for (final t in [l.mcpGroupRead, l.mcpGroupWrite, l.mcpGroupOther, l.mcpGroupUnlisted]) {
      expect(find.textContaining(RegExp(RegExp.escape(t), caseSensitive: false)), findsOneWidget, reason: t);
    }
    expect(find.text(l.mcpAllow), findsNWidgets(2));
    expect(find.text(l.mcpApproval), findsOneWidget);
    expect(find.text(l.mcpBlocked), findsNWidgets(2));
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(ConsoleToolsButton), findsOneWidget);
    expect(api.patches, isEmpty);
    // Changed in the console and back.
    api.mcpPolicyRows = [];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(l.mcpFullAccessBody), findsOneWidget);
    expect(find.text(l.mcpBlocked), findsNothing);
  });

  testWidgets('a server without restrictions: only the switches', (tester) async {
    await open(tester, withServers()..mcpPolicyRows = null);
    expect(toggle('github'), findsOneWidget);
    expect(find.text(l.mcpFullAccess), findsNothing);
    await tester.tap(find.text('github'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentMcpToolsScreen), findsNothing);
  });

  testWidgets('an agent page from a server without MCP has no such row', (tester) async {
    final api = FakeAgentApi();
    await tester.pumpWidget(wrapAgentApp(FakeAgentApp(api), AgentDetailScreen(agent: agentOf(api))));
    await tester.pumpAndSettle();
    expect(find.text(l.mcpTitle), findsNothing);
    expect(find.byType(AgentConsoleCard, skipOffstage: false), findsOneWidget);
  });
}
