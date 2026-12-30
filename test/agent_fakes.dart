import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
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

  /// Holds the next write until completed.
  Completer<void>? writeGate;

  /// Runs before a write is looked at: what someone else does meanwhile.
  void Function()? beforeWrite;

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

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    calls.add((method, path, body));
    if (path == '/orgs') {
      return [
        {'id': 'org', 'name': 'Acme', 'slug': 'acme'}
      ];
    }
    if (path == '/orgs/org/agents/a1') {
      if (method == 'GET') return readError != null ? throw readError! : agentRow;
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
    if (path == '/orgs/org/agents') return [agentRow];
    return path.endsWith('/daemons') || path.endsWith('/capabilities') ? const [] : const <String, dynamic>{};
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
