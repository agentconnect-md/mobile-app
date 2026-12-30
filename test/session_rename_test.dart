import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/approvals.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/approvals_controller.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/share_links.dart' show ConsoleLink;
import 'package:agentconnect/features/desktop/desktop_nav.dart';
import 'package:agentconnect/features/desktop/desktop_shell.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/features/sessions/open_link.dart';
import 'package:agentconnect/features/sessions/session_header_bar.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/features/sessions/sessions_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renaming a session (agentconnect #4886), against a fake with the control plane's rules: a rename is kept apart
/// from the automatic title, a conversation of several sessions is named by its representative's.

const _conv = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';

class _Tokens implements TokenProvider {
  _Tokens(this.canWrite);
  @override
  final bool canWrite;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Session {
  _Session(this.id, this.agent, this.title, {this.canRename = true, this.minutes = 0});
  final String id, agent, title;
  final bool? canRename;

  /// Newest activity last; the lists put the newest first.
  final int minutes;
  String? manual;
  String get shown => manual ?? title;
}

/// One conversation of [rows] (the first started first) on [platform].
class _Api extends ApiClient {
  _Api(this.rows, {this.platform = 'webchat', bool canWrite = true})
      : super('https://example.test/v1', _Tokens(canWrite));
  final List<_Session> rows;
  final String platform;
  final saved = <(String, Object?)>[];
  Object? refusal;
  Completer<void>? hold;
  Completer<void>? holdLists;
  int lookups = 0;

  String get _channel => platform == 'webchat' ? _conv : 'C1';
  String get _thread => platform == 'webchat' ? 'webchat:$_conv' : '1765.1';

  Map<String, Object?> _row(_Session s) => {
        'sessionId': s.id,
        'agentId': s.agent,
        'agentName': s.agent,
        'title': s.shown,
        'lastActivityAt': DateTime.utc(2026, 12, 20, 10, s.minutes).toIso8601String(),
        'sessionKey': {'platform': platform, 'channel': _channel, 'thread': _thread},
      };

  Map<String, Object?> _list() {
    final first = rows.first;
    final several = rows.length > 1;
    return {
      'conversations': [
        {
          'key': 'k',
          'platform': platform,
          'sessions': [for (final s in rows.reversed) _row(s)],
          'memberSessionIds': [for (final s in rows.reversed) s.id],
          if (several && platform == 'webchat')
            'title': first.shown
          else if (several && first.manual != null)
            'title': first.manual,
        },
      ],
    };
  }

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/orgs/org/sessions') {
      if (query?['conversationKey'] case final key?) {
        lookups++;
        expect(key, encodeConversationKey(platform: platform, tenantScope: 'T1', channel: _channel, thread: _thread));
        return {
          'conversations': [
            {
              'key': key,
              'platform': platform,
              'sessions': [for (final s in rows) _row(s)],
              'memberSessionIds': [for (final s in rows) s.id],
              'representativeSessionId': rows.first.id,
            },
          ],
        };
      }
      if (query?['view'] == 'flat') return {'sessions': <Object?>[]};
      final answer = _list();
      await holdLists?.future;
      return answer;
    }
    for (final s in rows) {
      if (path == '/orgs/org/sessions/${s.id}') {
        return {
          'id': s.id,
          'agentId': s.agent,
          'agentName': s.agent,
          'title': s.shown,
          'platform': platform,
          'channel': _channel,
          'thread': _thread,
          'tenantScope': 'T1',
          'canRename': ?s.canRename,
          if (platform == 'webchat' && rows.length > 1)
            'participants': [
              for (final m in rows) {'agentId': m.agent, 'name': m.agent, 'primary': m == rows.first},
            ],
        };
      }
      if (method == 'PUT' && path == '/orgs/org/sessions/${s.id}/title') {
        await hold?.future;
        if (refusal case final e?) throw e;
        final title = (body! as Map)['title'] as String;
        saved.add((s.id, title));
        s.manual = title.isEmpty ? null : title;
        return {'id': s.id, 'title': s.shown, 'manual': s.manual != null};
      }
    }
    if (path.endsWith('/messages')) return {'messages': <Object?>[]};
    if (path.endsWith('/agents')) return <Object?>[];
    return <String, Object?>{};
  }
}

/// One approval waiting in s1, whose read can be held.
class _ApprovalApi extends ApiClient {
  _ApprovalApi() : super('https://example.test/v1', _Tokens(true));
  Completer<void>? hold;

  @override
  Future<List<SessionRow>> awaitingSessions(String org) async =>
      [SessionRow(sessionId: 's1', agentId: 'a', agentName: 'builder', platform: 'webchat', title: 'Automatic title')];

  @override
  Future<List<Approval>> sessionApprovals(String org, String sessionId) async {
    await hold?.future;
    return [
      Approval.fromJson({'id': 'r1', 'agentId': 'a', 'sessionId': sessionId, 'command': 'ls', 'status': 'pending'}),
    ];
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
  @override
  bool get canWrite => client.tokens.canWrite;
}

Widget _wrap(AppState app, Widget child, {Brightness brightness = Brightness.light, double text = 1}) => AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: child!),
        home: child,
      ),
    );

void _on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body,
    {Size size = const Size(375, 800)}) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    try {
      await body(tester);
      // Nothing may outlive the page (the refresh timers).
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

Conversation _open(_Api api) => Conversation.fromJson((api._list()['conversations']! as List).first);

Finder get _field => find.byWidgetPredicate((w) =>
    w is EditableText && w.focusNode.hasFocus);

Future<void> _pickRename(WidgetTester tester) async {
  await tester.tap(find.byTooltip('More'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Rename'));
  await tester.pumpAndSettle();
  expect(find.text('Rename session'), findsOneWidget);
}

Future<void> _save(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pump();
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('conversation keys are encoded as the server encodes them', () {
    expect(encodeConversationKey(platform: 'webchat', channel: _conv, thread: 'webchat:$_conv'), _conv);
    // Buffer.from(['slack','T1','C1','1765.1'].join('\0')).toString('base64url')
    expect(encodeConversationKey(tenantScope: 'T1', channel: 'C1', thread: '1765.1'), 'c2xhY2sAVDEAQzEAMTc2NS4x');
    expect(encodeConversationKey(platform: 'webchat', channel: _conv, thread: 'append:x'), isNot(_conv));
    expect(encodeConversationKey(platform: 'hook', channel: '', thread: 't'), isNull);
    expect(encodeConversationKey(platform: 'hook', channel: 'c'), isNull);
  });

  test('a row keeps everything but its title', () {
    final row = SessionRow.fromJson({
      'sessionId': 's', 'agentId': 'a', 'agentName': 'n', 'title': 'Old', 'status': 'idle', 'threadUrl': 'u',
      'sessionKey': {'platform': 'slack', 'channel': 'C'}, 'channelName': '#c', 'unread': true, 'coordinator': true,
      'canContinue': true, 'pullRequestLinked': true, 'activityState': 'thinking', 'tenantScope': 'T',
    }).withTitle('New');
    expect(row.title, 'New');
    expect([row.sessionId, row.agentId, row.agentName, row.platform, row.channelId, row.channelName, row.threadUrl,
        row.status, row.activityState, row.tenantScope],
        ['s', 'a', 'n', 'slack', 'C', '#c', 'u', 'idle', 'thinking', 'T']);
    expect([row.unread, row.coordinator, row.canContinue, row.pullRequestLinked], everyElement(isTrue));
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    _on('${platform.name}: rename from More; the header, Sessions and Home follow without a refresh', platform,
        (tester) async {
      final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
      final app = _App(api);
      await app.orgData!.refresh();
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_wrap(
          app,
          Column(children: [
            const Expanded(child: SessionsScreen()),
            Expanded(child: HomeScreen(onTab: (_) {})),
            Expanded(child: Navigator(key: nav, onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => SessionScreen(conversation: _open(api))))),
          ])));
      await tester.pumpAndSettle();
      expect(find.text('Automatic title', skipOffstage: false), findsNWidgets(3));
      expect(api.lookups, 0, reason: 'the list says it is a conversation of one');

      await _pickRename(tester);
      expect(find.byType(CupertinoAlertDialog), platform == TargetPlatform.iOS ? findsOneWidget : findsNothing);
      expect(find.byType(AlertDialog), platform == TargetPlatform.iOS ? findsNothing : findsOneWidget);
      expect(find.text('Leave it empty to go back to the automatic title.'), findsOneWidget);
      await _save(tester, '  Release checklist ');
      expect(api.saved, [('s1', 'Release checklist')]);
      expect(find.text('Rename session'), findsNothing);
      expect(find.text('Release checklist', skipOffstage: false), findsNWidgets(3));
      expect(find.text('Automatic title', skipOffstage: false), findsNothing);

      // The server's word after a refresh.
      await app.orgData!.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Release checklist', skipOffstage: false), findsNWidgets(3));

      // Emptied: the automatic title everywhere.
      await _pickRename(tester);
      await tester.enterText(_field, '');
      await tester.pump();
      expect(find.text('Automatic title'), findsWidgets, reason: 'the empty box says what it means');
      await _save(tester, '');
      expect(api.saved.last, ('s1', ''));
      expect(find.text('Automatic title', skipOffstage: false), findsNWidgets(3));
    }, size: const Size(390, 2400));
  }

  _on('a list requested before the rename was saved does not bring the old title back', TargetPlatform.iOS,
      (tester) async {
    final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
    final app = _App(api);
    await app.orgData!.refresh();
    await tester.pumpWidget(_wrap(app, SessionScreen(conversation: _open(api))));
    await tester.pumpAndSettle();
    api.holdLists = Completer<void>();
    final late = app.orgData!.refresh();
    await tester.pump();
    await _pickRename(tester);
    await _save(tester, 'Mine');
    api.holdLists!.complete();
    await late;
    expect(app.orgData!.recent!.single.title, 'Mine');
    expect(app.orgData!.myChats!.single.title, 'Mine');
    expect(app.orgData!.homePage!.conversations.single.title, 'Mine');
    // Renamed elsewhere since: a later list is newer than the rename made here.
    api.holdLists = null;
    api.rows.single.manual = 'From the console';
    await app.orgData!.refresh();
    expect(app.orgData!.recent!.single.title, 'From the console');
    await tester.pumpAndSettle();
  });

  test('an approval refresh under way when the rename was saved keeps the new title', () async {
    final api = _ApprovalApi();
    final approvals = ApprovalsController(api, 'org', null);
    addTearDown(approvals.dispose);
    await approvals.refresh();
    expect(approvals.approvals.single.conversationTitle, 'Automatic title');
    api.hold = Completer<void>();
    final late = approvals.refresh(silent: true);
    await pumpEventQueue();
    approvals.renamed('s1', 'Mine');
    expect(approvals.approvals.single.conversationTitle, 'Mine');
    api.hold!.complete();
    await late;
    expect(approvals.approvals.single.conversationTitle, 'Mine');
  });

  for (final platform in ['webchat', 'slack']) {
    _on('$platform, several agents: the conversation is renamed, whoever is in focus or spoke last', TargetPlatform.iOS,
        (tester) async {
      final api = _Api([
        _Session('s1', 'builder', 'Ship it'),
        _Session('s2', 'reviewer', 'Reviewing', minutes: 9),
      ], platform: platform);
      final app = _App(api);
      await app.orgData!.refresh();
      final conv = _open(api);
      await tester.pumpWidget(_wrap(app, SessionScreen(conversation: conv, focusSessionId: 's2')));
      await tester.pumpAndSettle();
      expect(find.text(platform == 'webchat' ? 'Ship it' : 'Reviewing'), findsOneWidget);
      await _pickRename(tester);
      await _save(tester, 'Release room');
      expect(api.saved, [('s1', 'Release room')]);
      expect(find.text('Release room'), findsOneWidget);
      String? row() => app.orgData!.homePage!.conversations.single.title;
      expect(row(), 'Release room');
      await app.orgData!.refresh();
      expect(row(), 'Release room');
      // Cleared: what the server's list says too.
      await _pickRename(tester);
      await _save(tester, '');
      final here = row();
      await app.orgData!.refresh();
      expect(row(), here);
      expect(here, platform == 'webchat' ? 'Ship it' : 'Reviewing');
    });

    _on('$platform: a link to one agent of several shows and renames the conversation', TargetPlatform.iOS, (tester) async {
      final api = _Api([
        _Session('s1', 'builder', 'Ship it')..manual = 'Release room',
        _Session('s2', 'reviewer', 'Reviewing', minutes: 9),
      ], platform: platform);
      final app = _App(api);
      await app.orgData!.refresh();
      await tester.pumpWidget(_wrap(app, linkedSession(const ConsoleLink(slug: '-', sessionId: 's2'))));
      await tester.pumpAndSettle();
      expect(find.text('Release room'), findsOneWidget);
      await _pickRename(tester);
      await _save(tester, 'Launch');
      expect(api.saved, [('s1', 'Launch')]);
      expect(find.text('Launch'), findsOneWidget);
      expect(app.orgData!.recent!.single.title, 'Launch');
    });
  }

  _on("several agents: not offered when the conversation's own session may not be renamed", TargetPlatform.iOS,
      (tester) async {
    final api = _Api([
      _Session('s1', 'builder', 'Ship it', canRename: false),
      _Session('s2', 'reviewer', 'Reviewing', minutes: 9),
    ], platform: 'slack');
    await tester.pumpWidget(_wrap(_App(api), SessionScreen(conversation: _open(api))));
    await tester.pumpAndSettle();
    expect(find.byTooltip('More'), findsNothing);
    expect(find.byTooltip('Details'), findsOneWidget);
  });

  for (final (why, canRename, canWrite) in [
    ('an older server', null, true),
    ('a caller who may not send', false, true),
    ('a sign-in without write access', true, false),
  ]) {
    _on('no Rename for $why', TargetPlatform.iOS, (tester) async {
      final api = _Api([_Session('s1', 'builder', 'Automatic title', canRename: canRename)], canWrite: canWrite);
      await tester.pumpWidget(_wrap(_App(api), SessionScreen(conversation: _open(api))));
      await tester.pumpAndSettle();
      expect(find.byTooltip('More'), findsNothing);
      expect(find.byTooltip('Details'), findsOneWidget);
      expect(api.lookups, 0);
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    _on('${platform.name}: a refusal is shown in the dialog with the text kept, and can be tried again', platform,
        (tester) async {
      final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
      await tester.pumpWidget(_wrap(_App(api), SessionScreen(conversation: _open(api))));
      await tester.pumpAndSettle();
      await _pickRename(tester);
      for (final (error, text) in [
        (ApiException(403, null, 'not allowed to rename this session'), "You can't rename this session."),
        (ApiException(403, null, 'this token is limited to read-only access'),
            'View only. Answering requests and sending messages need write access. Sign in again and allow it.'),
        (ApiException(404), 'This session is no longer available.'),
        (NetworkException(), "Can't reach AgentConnect. Check your connection and try again."),
        (ApiException(500), "Couldn't save the new name. Try again."),
      ]) {
        api.refusal = error;
        await _save(tester, 'New name');
        expect(find.text(text), findsOneWidget);
        expect(tester.widget<EditableText>(_field).controller.text, 'New name');
      }
      api.refusal = null;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Rename session'), findsNothing);
      expect(find.text('New name'), findsOneWidget);
    });
  }

  _on('200 characters after trimming; one more is refused before it is sent', TargetPlatform.iOS, (tester) async {
    final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
    await tester.pumpWidget(_wrap(_App(api), SessionScreen(conversation: _open(api))));
    await tester.pumpAndSettle();
    await _pickRename(tester);
    // 101 emoji are 202 of the server's units.
    for (final (text, n) in [('x' * 201, 201), ('😀' * 101, 202)]) {
      await _save(tester, text);
      expect(find.text('Use at most 200 characters (now $n).'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(api.saved, isEmpty);
    }
    await _save(tester, ' ${'x' * 200} ');
    expect(api.saved, [('s1', 'x' * 200)]);
  });

  _on('one save at a time; unchanged text saves nothing; Cancel while saving still takes the answer', TargetPlatform.iOS,
      (tester) async {
    final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
    final app = _App(api);
    await app.orgData!.refresh();
    await tester.pumpWidget(_wrap(app, SessionScreen(conversation: _open(api))));
    await tester.pumpAndSettle();
    await _pickRename(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Rename session'), findsNothing);
    expect(api.saved, isEmpty);

    api.hold = Completer<void>();
    await _pickRename(tester);
    await tester.enterText(_field, 'Slow');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Save'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 1));
    api.hold!.complete();
    await tester.pumpAndSettle();
    expect(api.saved, [('s1', 'Slow')]);
    expect(find.text('Slow'), findsOneWidget);
    expect(find.byType(SessionScreen), findsOneWidget, reason: 'only the dialog was closed');
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      _on('${platform.name} ${brightness.name}: the dialog fits a narrow phone with large text', platform, (tester) async {
        final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
        await tester.pumpWidget(
            _wrap(_App(api), SessionScreen(conversation: _open(api)), brightness: brightness, text: 2));
        await tester.pumpAndSettle();
        await _pickRename(tester);
        api.refusal = NetworkException();
        await _save(tester, 'A longer name than the field can show in one go');
        expect(tester.takeException(), isNull);
      }, size: const Size(375, 667));
    }
  }

  for (final size in [const Size(760, 520), const Size(1500, 900)]) {
    _on('macOS ${size.width.toInt()}: the pencil beside the title; the list in the side panel follows',
        TargetPlatform.macOS, (tester) async {
      final api = _Api([_Session('s1', 'builder', 'Automatic title')]);
      final app = _App(api);
      await app.orgData!.refresh();
      await tester.pumpWidget(_wrap(app, const DesktopShell()));
      await tester.pump(const Duration(seconds: 1));
      final nav = DesktopNav.current!;
      nav.showConversation(_open(api));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.descendant(of: find.byType(SessionHeaderBar), matching: find.byTooltip('Rename')), findsOneWidget);
      await tester.tap(find.byTooltip('Rename'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(_field, 'Release checklist');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AlertDialog), findsNothing);
      if (!nav.panel.shown) nav.panel.toggle();
      await tester.pump(const Duration(seconds: 1));
      expect(
          find.descendant(of: find.byType(SessionHeaderBar), matching: find.text('Release checklist')), findsOneWidget);
      expect(find.descendant(of: find.byType(SessionsScreen), matching: find.text('Release checklist')), findsOneWidget);
      expect(find.text('Automatic title', skipOffstage: false), findsNothing);
      expect(tester.takeException(), isNull);
    }, size: size);
  }
}
