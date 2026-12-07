import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/read_state.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/tab_bar.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// `/sessions`: My chats when asked with the member's filter, else the org's recent conversations.
class _Api extends ApiClient {
  _Api({this.accessIssues}) : super('https://example.test/v1', _Tokens());

  /// When set, the org's recent list hides conversations it could not check, for these causes.
  final List<Map<String, String>>? accessIssues;

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    if (path != '/orgs/org/sessions') return method == 'GET' && path.endsWith('/agents') ? [] : null;
    final mine = query?['triggeredBy'] == 'me' && query?['platform'] == 'webchat';
    final rows = mine
        ? [('Old question', false), ('Deploy plan', true), ('Lunch order', false)]
        : [('Slack thread', false), ('Review bot run', true), ('Hook', false)];
    return {
      if (!mine && accessIssues != null) ...{'accessSyncDegraded': true, 'accessIssues': accessIssues},
      'conversations': [
        for (final (title, unread) in rows)
          {
            'key': title,
            'platform': 'webchat',
            'sessions': [
              {
                'sessionId': title,
                'agentId': 'a',
                'agentName': 'bot',
                'title': title,
                'sessionKey': {'platform': 'webchat'},
                'unread': unread,
              },
            ],
          },
      ],
    };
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
    reads = ReadState(send: (ids) async => sent.add(ids));
    orgData = OrgData(client, 'org', null, userId: 'me', reads: reads);
  }

  final sent = <List<String>>[];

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

  testWidgets('Home opens on My chats, unread first with a dot; All is remembered', (tester) async {
    tester.view.physicalSize = const Size(375, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final app = _App(_Api());
    await app.orgData!.refresh();
    await tester.pumpWidget(_wrap(app, HomeScreen(onTab: (_) {})));
    await tester.pumpAndSettle();

    expect(find.text('My chats'), findsOneWidget);
    // The unread chat floats above the newer read ones and carries the dot.
    final titles = ['Deploy plan', 'Old question', 'Lunch order'];
    final ys = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(find.bySemanticsLabel(RegExp(r'\bUnread\b')), findsOneWidget);
    expect(find.text('Slack thread'), findsNothing);

    await tester.tap(find.descendant(of: find.byType(Segmented<RecentScope>), matching: find.text('All')));
    await tester.pumpAndSettle();
    expect(app.recentScope, RecentScope.all);
    expect(find.text('Review bot run'), findsOneWidget);
    expect(find.text('Deploy plan'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('home.recentScope'), 'all');

    // Read here: the dot goes at once, before any list is read again.
    app.reads!.markRead(['Review bot run']);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'\bUnread\b')), findsNothing);
    semantics.dispose();
  });

  testWidgets('All says why some conversations are hidden; My chats, which has no access checks, does not',
      (tester) async {
    tester.view.physicalSize = const Size(375, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _App(_Api(accessIssues: [
      {'provider': 'msteams', 'reason': 'authorization'},
    ]));
    await app.orgData!.refresh();
    await tester.pumpWidget(_wrap(app, HomeScreen(onTab: (_) {})));
    await tester.pumpAndSettle();
    final notice = find.textContaining('link your Microsoft account');
    expect(notice, findsNothing);

    await tester.tap(find.descendant(of: find.byType(Segmented<RecentScope>), matching: find.text('All')));
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    expect(find.textContaining('Try again'), findsNothing);
  });

  testWidgets('the Sessions tab counts unread chats of mine', (tester) async {
    Widget bar(int n) => _wrap(
        _App(_Api()), Scaffold(bottomNavigationBar: AppTabBar(index: 0, onSelected: (_) {}, unreadChats: n)));
    await tester.pumpWidget(bar(2));
    expect(find.text('2'), findsOneWidget);
    await tester.pumpWidget(bar(0));
    expect(find.text('0'), findsNothing);
  });
}
