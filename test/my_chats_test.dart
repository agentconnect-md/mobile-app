import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/desktop/attention.dart';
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
  _Api({this.accessIssues, this.legacy = false}) : super('https://example.test/v1', _Tokens());

  final bool legacy;
  Completer<void>? holdMine;

  /// When set, the org's recent list hides conversations it could not check, for these causes.
  final List<Map<String, String>>? accessIssues;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path != '/orgs/org/sessions') return method == 'GET' && path.endsWith('/agents') ? [] : null;
    final shared = !legacy && query?['mine'] == 'true';
    if (shared) await holdMine?.future;
    final mine = (shared || query?['triggeredBy'] == 'me') && query?['platform'] == 'webchat';
    final conversations = legacy
        ? (query?['tasks'] == 'exclude' && query?['dreams'] == 'exclude')
        : uri(path, query).queryParameters['kind'] == 'conversation';
    final rows = mine
        ? [('Old question', false), if (shared) ('Deploy plan', true), ('Lunch order', false)]
        : [if (!conversations) ('Running task', false), ('Slack thread', false), ('Review bot run', true), ('Hook', false)];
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
                if (title == 'Running task') 'activityState': 'thinking',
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
    expect(find.text('Review bot run'), findsNothing);
    expect(app.orgData!.unreadMyChats, 0);
    expect(AttentionState.of(app.orgData, null).badge, 0);
    expect(app.orgData!.runningNow, 1);

    await tester.tap(find.descendant(of: find.byType(Segmented<RecentScope>), matching: find.text('All')));
    await tester.pumpAndSettle();
    expect(app.recentScope, RecentScope.all);
    expect(find.text('Review bot run'), findsOneWidget);
    expect(find.text('Deploy plan'), findsNothing);
    expect(find.text('Running task'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('home.recentScope'), 'all');

    // Read here: the dot goes at once, before any list is read again.
    app.reads!.markRead(['Review bot run']);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'\bUnread\b')), findsNothing);
    semantics.dispose();
  });

  test('older servers ignore mine and kind but still scope to owned conversations', () async {
    final data = _App(_Api(legacy: true)).orgData!;
    await data.refresh();
    expect(data.homePage!.conversations.map((c) => c.key), ['Old question', 'Lunch order']);
    data.setHomeScope(RecentScope.all);
    await data.refresh();
    expect(data.homePage!.conversations.map((c) => c.key), ['Slack thread', 'Review bot run', 'Hook']);
    expect(data.runningNow, 1);
    data.dispose();
  });

  test('a late My chats response cannot replace the All page', () async {
    final api = _Api()..holdMine = Completer<void>();
    final data = _App(api).orgData!;
    final first = data.refresh();
    data.setHomeScope(RecentScope.all);
    await data.refresh();
    final all = data.homePage!;
    api.holdMine!.complete();
    await first;
    expect(data.homePage, same(all));
    expect(data.homeMine, isFalse);
    data.dispose();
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
