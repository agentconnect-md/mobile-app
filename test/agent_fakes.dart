import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';

// Fakes for editing an agent: its routes answered from memory, and an app signed in to `org`.

class _FakeTokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// The parts of an AgentDto the app reads.
Map<String, dynamic> agentJson([Map<String, dynamic> more = const {}]) => {
      'id': 'a1',
      'name': 'deploy-bot',
      'displayName': 'Deploy bot',
      'description': 'Ships the releases.',
      'status': 'active',
      'ahpWebchat': true,
      'runtime': 'claude-acp',
      'model': 'claude-sonnet',
      'placementKind': 'daemon',
      'daemonId': 'd1',
      'daemonName': 'mac-mini',
      'placementReady': true,
      'canEdit': true,
      'lastModifiedAt': '2026-12-30T08:00:00.000Z',
      ...more,
    };

/// A daemon with two runtimes, as `GET /daemons/{id}` answers.
Map<String, dynamic> daemonJson([Map<String, dynamic> more = const {}]) => {
      'daemonId': 'd1',
      'name': 'mac-mini',
      'status': 'ready',
      'health': 'ok',
      'cloud': false,
      'memberSetId': null,
      'capabilities': {
        'features': ['agent-move-v1']
      },
      'runtimeProfiles': [claudeProfile, codexProfile],
      ...more,
    };

const claudeProfile = {
  'runtime': 'claude-acp',
  'models': ['claude-opus', 'claude-sonnet', 'claude-haiku'],
  'authRequired': false,
  'mcpCapabilities': {'http': true, 'sse': true},
  'modelCatalog': {
    'defaultModel': 'claude-sonnet',
    'defaultPermissionMode': 'default',
    'permissionModes': [
      {'value': 'default', 'name': 'Manual'},
      {'value': 'auto', 'name': 'Auto', 'description': 'A classifier decides.'},
      {'value': 'bypassPermissions', 'name': 'Bypass permissions'},
    ],
    'models': [
      {
        'id': 'claude-opus',
        'description': 'The most capable.',
        'efforts': [
          {'value': 'low', 'name': 'Low'},
          {'value': 'high', 'name': 'High'},
          {'value': 'max', 'name': 'Max'},
        ],
        'defaultEffort': 'high',
        'fastMode': true,
      },
      {
        'id': 'claude-sonnet',
        'efforts': [
          {'value': 'low', 'name': 'Low'},
          {'value': 'medium', 'name': 'Medium'},
        ],
        'defaultEffort': 'medium',
      },
      {'id': 'claude-haiku', 'efforts': <Object>[]},
    ],
  },
};

const codexProfile = {
  'runtime': 'codex-acp',
  'models': ['gpt-codex'],
  'authRequired': true,
  'mcpCapabilities': {'http': false, 'sse': false},
  'modelCatalog': {
    'defaultModel': 'gpt-codex',
    'permissionModes': [
      {'value': 'read-only', 'name': 'Read-only'},
      {'value': 'agent', 'name': 'Auto review'},
      {'value': 'agent-full-access', 'name': 'Full access'},
    ],
    'models': [
      {'id': 'gpt-codex', 'efforts': <Object>[]}
    ],
  },
};

/// One agent and its edits, with the server's own check for a change made meanwhile.
class FakeAgentApi extends ApiClient {
  FakeAgentApi({Map<String, dynamic>? agent, this.older = false})
      : agentRow = agent ?? agentJson(),
        super('https://example.test/v1', _FakeTokens());

  Map<String, dynamic> agentRow;

  /// A server from before `expectedLastModifiedAt`: its strict body refuses the field.
  final bool older;

  /// Thrown by the next writes, instead of saving.
  Object? writeError;

  /// Thrown by reads of the agent.
  Object? readError;

  /// Holds the answer of the next read of the agent until completed.
  Completer<void>? readGate;

  /// Holds the next write until completed.
  Completer<void>? writeGate;

  /// Runs before a write is looked at: what someone else does meanwhile.
  void Function()? beforeWrite;

  /// The organization's MCP servers, the tools they list, and this agent's restrictions; null: an older server.
  List<Map<String, dynamic>> mcpProviderRows = [];
  Map<String, Object?>? mcpToolRows = {};
  List<Map<String, dynamic>>? mcpPolicyRows = [];

  /// Holds the next reads of the MCP servers until completed.
  Completer<void>? providersGate;

  /// `GET /member-sets`; null: a server without groups.
  List<Map<String, dynamic>>? groupRows = [];

  /// Thrown by a move; with [movesAnyway] after it happened, as when only the answer is lost.
  Object? moveError;
  bool movesAnyway = false;
  Completer<void>? moveGate;
  List<Object?> get moves => [for (final c in calls) if (c.$1 == 'PUT') c.$3];

  /// What `GET /daemons` and `GET /daemons/{id}` answer.
  List<Map<String, dynamic>> daemons = [daemonJson()];
  Object? daemonError;

  final calls = <(String, String, Object?)>[];
  List<Object?> get patches => [for (final c in calls) if (c.$1 == 'PATCH') c.$3];
  int get reads => calls.where((c) => c.$1 == 'GET' && c.$2 == '/orgs/org/agents/a1').length;

  int _minute = 0;

  /// Changes the agent as another person would.
  void change(Map<String, dynamic> fields) => agentRow = {
        ...agentRow,
        ...fields,
        'lastModifiedAt': '2026-12-30T09:${(_minute++).toString().padLeft(2, '0')}:00.000Z',
      };

  void _place(Map<String, dynamic> to) => change({
        'placementKind': to['placementKind'] == 'daemon' ? 'daemon' : 'set',
        'daemonId': to['daemonId'],
        'setId': to['placementKind'] == 'pool' ? 'cloud-set' : to['setId'],
        'daemonName': [for (final d in daemons) if (d['daemonId'] == to['daemonId']) d['name']].firstOrNull,
      });

  @override
  Future<dynamic> requestSlow(String method, String path, {Object? body}) => request(method, path, body: body);

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    calls.add((method, path, body));
    if (path == '/orgs') {
      return [
        {'id': 'org', 'name': 'Acme', 'slug': 'acme'}
      ];
    }
    if (path == '/orgs/org/agents/a1') {
      if (method == 'GET') {
        final row = agentRow;
        final gate = readGate;
        readGate = null;
        await gate?.future;
        return readError != null ? throw readError! : row;
      }
      await writeGate?.future;
      final before = beforeWrite;
      beforeWrite = null;
      before?.call();
      if (writeError != null) throw writeError!;
      final changes = {...body! as Map<String, dynamic>};
      if (changes.containsKey('expectedLastModifiedAt')) {
        if (older) {
          throw ApiException(400, null, 'request does not match schema', {
            'issues': [
              {'instancePath': '', 'message': 'Unrecognized key: "expectedLastModifiedAt"'}
            ]
          });
        }
        if (changes.remove('expectedLastModifiedAt') != agentRow['lastModifiedAt']) {
          throw ApiException(409, 'AGENT_CHANGED', 'agent changed');
        }
      }
      change(changes);
      return agentRow;
    }
    if (path == '/orgs/org/mcp-providers') {
      await providersGate?.future;
      return mcpProviderRows;
    }
    if (path == '/orgs/org/agents/a1/daemon') {
      await moveGate?.future;
      if (moveError == null || movesAnyway) _place(body! as Map<String, dynamic>);
      return moveError != null ? throw moveError! : agentRow;
    }
    if (path == '/orgs/org/member-sets') return groupRows ?? (throw ApiException(404, null, 'Route not found'));
    if (path.startsWith('/orgs/org/mcp-providers/')) {
      return mcpToolRows == null ? throw ApiException(404, null, 'not found') : mcpToolRows![path.split('/')[4]];
    }
    if (path == '/orgs/org/agents/a1/mcp-tool-policies') {
      return mcpPolicyRows == null ? throw ApiException(404, null, 'not found') : {'policies': mcpPolicyRows};
    }
    if (path == '/orgs/org/agents') return [agentRow];
    if (path == '/orgs/org/daemons') return daemons;
    for (final d in daemons) {
      if (path == '/orgs/org/daemons/${d['daemonId']}') return daemonError != null ? throw daemonError! : d;
    }
    return path.endsWith('/capabilities') ? const [] : const <String, dynamic>{};
  }
}

class FakeAgentApp extends AppState {
  FakeAgentApp(this.client, {this.canWrite = true, String? consoleOrigin = 'https://console.example.test'}) {
    current = Account(
      id: 'account',
      apiBase: 'https://example.test/v1',
      orgId: 'org',
      orgName: 'Acme',
      userId: 'me',
      userName: 'Me',
      auth: const AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
      consoleOrigin: consoleOrigin,
    );
  }

  /// With the lists the shell would have read.
  Future<void> withLists() async {
    orgData = OrgData(client, 'org', null);
    await orgData!.refresh();
  }
  @override
  final FakeAgentApi client;
  @override
  final bool canWrite;
}

Widget wrapAgentApp(AppState app, Widget child, {Brightness brightness = Brightness.light}) => AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );

Agent agentOf(FakeAgentApi api) => Agent.fromJson(api.agentRow);
