import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/runtime_models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/features/chat/run_settings.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The model a conversation runs on, named as its runtime names it.

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api() : super('https://api.example.test/v1', _Tokens());
  int reads = 0;
  bool down = false;
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/orgs/org/sessions/s1') {
      return {
        'id': 's1', 'agentId': 'a1', 'agentName': 'a', 'title': 'A chat', 'platform': 'webchat', 'channel': 'c',
        'thread': 'webchat:c', 'model': 'claude-sonnet-5-6',
      };
    }
    if (path.endsWith('/messages')) return {'messages': <Object?>[]};
    if (path != '/orgs/org/daemons/d1') return <String, Object?>{};
    reads++;
    if (down) throw ApiException(503, 'offline');
    return {
      'runtimeProfiles': [
        {'runtime': 'codex', 'models': ['gpt-6']},
        {
          'runtime': 'claude-acp',
          'models': ['default', 'opus', 'sonnet[1m]', 'haiku'],
          'modelCatalog': {
            'models': [
              {'id': 'default', 'name': 'Default (recommended)'},
              {'id': 'opus', 'name': 'Opus 5.6'},
              {'id': 'sonnet[1m]', 'name': 'Sonnet 5.6'},
              {'id': 'haiku', 'name': 'Haiku 5.5'},
            ]
          },
        },
      ]
    };
  }
}

class _App extends AppState {
  _App(this.client) {
    current = const Account(
      id: 'account',
      apiBase: 'https://api.example.test/v1',
      orgId: 'org',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
    orgData = OrgData(client, 'org', null, userId: 'me')
      ..agents = [
        Agent.fromJson({'id': 'a1', 'name': 'a', 'daemonId': 'd1', 'runtime': 'claude-acp', 'model': 'opus'}),
      ];
  }
  @override
  final _Api client;
}

const _offered = [
  RuntimeModel('default', name: 'Default (recommended)'),
  RuntimeModel('opus', name: 'Opus 5.6'),
  RuntimeModel('sonnet', name: 'Sonnet 5.6'),
];

void main() {
  test('a reported id is matched to the model offered under it', () {
    expect(modelName('claude-sonnet-5-6', _offered), 'Sonnet 5.6');
    expect(modelName('opus', _offered), 'Opus 5.6');
    expect(modelName('claude-haiku-5-5', _offered), 'claude-haiku-5-5');
    expect(modelName('claude-sonnet-5-6', const []), 'claude-sonnet-5-6');
    expect(modelName('fable[1m]', const [RuntimeModel('fable[1m]')]), 'fable[1m]');
  });

  test('the choices mark the model that runs, also one that is not offered', () {
    final (ids, current) = modelChoices(null, _offered, 'claude-sonnet-5-6');
    expect(ids, ['default', 'opus', 'sonnet']);
    expect(current, 'sonnet');
    final (others, unlisted) = modelChoices(['opus'], _offered, 'claude-haiku-5-5');
    expect(others, ['claude-haiku-5-5', 'opus']);
    expect(unlisted, 'claude-haiku-5-5');
    expect(modelChoices(null, const [], 'opus'), (null, 'opus'));
  });

  test("the organization's data reads a runtime's models once, and again after a failure", () async {
    final api = _Api()..down = true;
    final data = OrgData(api, 'org', null);
    addTearDown(data.dispose);
    final agent = Agent.fromJson({'id': 'a1', 'name': 'a', 'daemonId': 'd1', 'runtime': 'claude-acp'});
    await data.loadModels(agent);
    expect(data.modelsOf(agent), isEmpty);
    api.down = false;
    await Future.wait([data.loadModels(agent), data.loadModels(agent)]);
    await data.loadModels(agent);
    expect(api.reads, 2);
    expect(modelName('claude-haiku-5-5', data.modelsOf(agent)), 'Haiku 5.5');
    expect(modelName('claude-sonnet-5-6', data.modelsOf(agent)), 'Sonnet 5.6');
  });

  testWidgets('the chip names the conversation\'s model before the first message', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: RunChips(
            chat: null, defaults: const RunDefaults(model: 'claude-sonnet-5-6'), models: _offered, onOpen: () {}),
      ),
    ));
    expect(find.text('Sonnet 5.6'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets("a conversation shows its own model, not the agent's (${platform.name})", (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      SharedPreferences.setMockInitialValues({});
      try {
        await tester.pumpWidget(AppScope(
          state: _App(_Api()),
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SessionScreen(
              conversation: Conversation.fromJson({
                'key': 'k',
                'platform': 'webchat',
                'sessions': [
                  {
                    'sessionId': 's1',
                    'agentId': 'a1',
                    'agentName': 'a',
                    'title': 'A chat',
                    'model': 'claude-sonnet-5-6',
                    'sessionKey': {'platform': 'webchat', 'channel': 'c', 'thread': 'webchat:c'},
                  }
                ],
              }),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text('Sonnet 5.6'), findsOneWidget);
        expect(find.textContaining('pus'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
