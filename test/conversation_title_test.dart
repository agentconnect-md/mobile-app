import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/features/sessions/sessions_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A multi-agent webchat conversation has one title, its primary participant's, which the control plane sends as
/// `conversations[].title` (agentconnect #4727) and the web list and push show. The app's rows show it too, and an
/// older control plane that sends none keeps the newest titled member's.

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

Map<String, Object?> _member(String id, String agent, String title, String at) => {
      'sessionId': id,
      'agentId': agent,
      'agentName': agent,
      'title': title,
      'lastActivityAt': at,
      'sessionKey': {'platform': 'webchat', 'channel': 'conv-$id'},
    };

/// A conversation of two members, the reviewer's the newest; [title] as the server sends it ([_absent]: not at all).
Map<String, Object?> _room(String key, Object? title) => {
      'key': key,
      'platform': 'webchat',
      if (!identical(title, _absent)) 'title': title,
      'sessions': [
        _member('$key-p', 'builder', 'Ship the release', '2026-12-07T10:00:00Z'),
        _member('$key-m', 'reviewer', 'Reviewing $key', '2026-12-07T11:00:00Z'),
      ],
      'memberSessionIds': ['$key-p', '$key-m'],
    };

const _absent = Object();

/// The grouped list as the server sends it: one conversation per kind of answer.
class _Api extends ApiClient {
  _Api(this.rooms) : super('https://example.test/v1', _Tokens());
  final List<Map<String, Object?>> rooms;

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    if (path == '/orgs/org/sessions') return {'conversations': rooms};
    if (method == 'GET' && path.endsWith('/agents')) return [];
    return null;
  }
}

class _App extends AppState {
  _App(this.client) {
    current = const Account(
      id: 'account',
      apiBase: 'https://example.test/v1',
      orgId: 'org',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
    orgData = OrgData(client, 'org', null, userId: 'me');
  }
  @override
  final _Api client;
}

Widget _wrap(AppState app, Widget child) => AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test("the server's conversation title wins; null or absent leaves the newest titled member's", () {
    final p = ConversationPage.fromJson({
      'conversations': [_room('a', 'Ship the release'), _room('b', null), _room('c', _absent), _room('d', '  ')],
    });
    expect(p.conversations.map((c) => c.title),
        ['Ship the release', 'Reviewing b', 'Reviewing c', 'Reviewing d']);
    expect(p.conversations.first.serverTitle, 'Ship the release');
  });

  for (final where in ['Home', 'Sessions']) {
    testWidgets('$where: a multi-agent row shows the conversation title, not the newest member\'s', (tester) async {
      tester.view.physicalSize = const Size(375, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = _App(_Api([_room('a', 'Plan the launch'), _room('c', _absent)]));
      await app.orgData!.refresh();
      await tester.pumpWidget(_wrap(app, where == 'Home' ? HomeScreen(onTab: (_) {}) : const SessionsScreen()));
      await tester.pumpAndSettle();
      // Home opens on My chats; the fake gives the same list for it and for All.
      expect(find.text('Plan the launch'), findsOneWidget);
      expect(find.text('Reviewing a'), findsNothing);
      expect(find.text('Reviewing c'), findsOneWidget, reason: 'an older control plane: the newest member, as before');
    });
  }
}
