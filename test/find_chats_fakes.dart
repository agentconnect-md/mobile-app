import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/approvals_controller.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/read_state.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';

// An organization with 20 agents and 12 chats, two of its providers not checked.

const _base = 'https://api.example.test/v1';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class FindApi extends ApiClient {
  FindApi() : super(_base, _Tokens());

  Map<String, Object?> _chat(int i) => {
        'key': 'c$i',
        'platform': 'webchat',
        'sessions': [
          {
            'sessionId': 's$i',
            'agentId': 'a${i == 0 ? 3 : i == 1 ? 1 : 4 + i}',
            'agentName': 'agent',
            'title': 'Chat $i',
            'sessionKey': {'platform': 'webchat', 'channel': 'c$i'},
            'lastActivityAt': DateTime.utc(2026, 12, 30).subtract(Duration(hours: i)).toIso8601String(),
          }
        ],
      };

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    switch (path.replaceFirst('/orgs/o', '')) {
      case '/agents':
        return [
          for (var i = 0; i < 20; i++)
            {'id': 'a$i', 'name': 'agent-$i', 'displayName': 'Agent $i', 'status': 'active', 'ahpWebchat': true}
        ];
      case '/sessions':
        return {
          'conversations': [for (var i = 0; i < 12; i++) _chat(i)],
          'total': 214,
          'accessSyncDegraded': true,
          'accessIssues': [
            {'provider': 'gitlab', 'reason': 'authorization'},
            {'provider': 'slack', 'reason': 'unavailable'},
          ],
        };
      case '/daemons' || '/daemons/capabilities' || '/crons':
        return <Object?>[];
      case final p when p.endsWith('/messages'):
        final id = p.split('/')[2].substring(1);
        return {
          'messages': [
            {'seq': 1, 'sender': 'user', 'kind': 'text', 'text': 'Question'},
            {'seq': 2, 'sender': 'a', 'kind': 'text', 'text': 'Reply $id'},
          ]
        };
    }
    return <String, Object?>{};
  }
}

class FindApp extends AppState {
  FindApp() : super(secrets: MemoryStore()) {
    current = const Account(
      id: 'account',
      apiBase: _base,
      orgId: 'o',
      orgName: 'Org',
      userId: 'u',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
    reads = ReadState(send: (_) async {});
    orgData = OrgData(client, 'o', null, userId: 'u', reads: reads)..refresh();
    approvals = ApprovalsController(client, 'o', null);
    previews = PreviewCache(client, 'o');
  }

  @override
  final FindApi client = FindApi();

  Widget host(Widget page) => AppScope(
        state: this,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: page),
        ),
      );
}
