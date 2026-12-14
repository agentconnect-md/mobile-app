import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/coordinator.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/roster_edit.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/mentions.dart';
import 'package:agentconnect/features/chat/new_chat_screen.dart';
import 'package:agentconnect/features/home/home_screen.dart' show SendButton;
import 'package:agentconnect/features/sessions/participants_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _base = 'https://api.example.test/v1';
const _conv = '7d1e0c55-1b2a-4c3d-9e8f-0a1b2c3d4e5f';
const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';
const _c = '0b6f3a52-9d2e-4c1b-8f7a-5e4d3c2b1a09';
const _d = '9c8b7a65-4321-4fed-8cba-0123456789ab';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// No network: adds and removals answer from [roster], or wait on [hold], or are refused with [refuse].
class _Api extends ApiClient {
  _Api() : super(_base, _Tokens());
  final calls = <String>[];
  List<String> roster = [_a];
  Completer<void>? hold;
  String? refuse;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path.endsWith('/token')) throw ApiException(503);
    return null;
  }

  @override
  Future<List<RosterEntry>> addConversationAgent(String org, String conversationId, String agentId) async {
    calls.add('add $agentId');
    await hold?.future;
    if (refuse case final m?) throw ApiException(409, null, m);
    roster = [...roster, agentId];
    return [for (final (i, id) in roster.indexed) RosterEntry(id, primary: i == 0)];
  }

  @override
  Future<List<RosterEntry>> removeConversationAgent(String org, String conversationId, String agentId) async {
    calls.add('remove $agentId');
    roster = [for (final id in roster) if (id != agentId) id];
    return [for (final (i, id) in roster.indexed) RosterEntry(id, primary: i == 0)];
  }
}

Agent _agent(String id, String name, String daemon) => Agent.fromJson(
    {'id': id, 'name': name, 'status': 'active', 'ahpWebchat': true, 'daemonId': daemon, 'placementKind': 'daemon'});

Machine _daemon(String id, {bool multi = true, String status = 'ready'}) => Machine(
    id: id,
    name: id,
    status: status,
    health: 'ok',
    cloud: false,
    features: {if (multi) webchatMultiAgentFeature});

final _agents = [
  _agent(_a, 'alpha', 'd-new'),
  _agent(_b, 'beta', 'd-new'),
  _agent(_c, 'gamma', 'd-old'),
  _agent(_d, 'delta', 'd-down'),
];

class _App extends AppState {
  _App(this.client) : super(secrets: MemoryStore()) {
    current = const Account(
      id: 'account',
      apiBase: _base,
      orgId: 'o',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
    orgData = OrgData(client, 'o', null, userId: 'me')
      ..agents = _agents
      ..machines = [_daemon('d-new'), _daemon('d-old', multi: false), _daemon('d-down', status: 'offline')]
      ..recent = const []
      ..myChats = const []
      ..homePage = const ConversationPage(conversations: []);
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

/// The new-chat page's subtitle: who the conversation is with.
String _who(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? '')
    .firstWhere((t) => t.contains(' · Web chat'), orElse: () => '');

/// A chat whose conversation exists, connected to nothing.
ChatController _created(_Api api) =>
    ChatController(client: api, orgId: 'o', agentId: _a, conversationId: _conv)..debugConnect((_) {});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('roster edit', () {
    test('before the conversation exists a change is only what the first send creates', () async {
      final api = _Api();
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a]);
      expect(await edit.add(_b, notice: 'n'), isTrue);
      expect(edit.ids, [_a, _b]);
      final chat = ChatController(client: api, orgId: 'o', agentId: _a);
      edit.attach(chat);
      expect(chat.newRoster, [_a, _b]);
      expect(await edit.remove(_b, notice: 'n'), isTrue);
      expect(chat.newRoster, [_a]);
      expect(await edit.remove(_a, notice: 'n'), isFalse, reason: 'the primary stays');
      expect(api.calls, isEmpty);
    });

    test('once it exists the server is asked, the chat takes the roster, and the transcript says so', () async {
      final api = _Api();
      final chat = _created(api);
      addTearDown(chat.dispose);
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a])..attach(chat);
      expect(await edit.add(_b, notice: 'Added beta'), isTrue);
      expect(api.calls, ['add $_b']);
      expect(edit.ids, [_a, _b]);
      expect(chat.roster.map((p) => p.agentId), [_a, _b]);
      expect(chat.items.last.text, 'Added beta');
      expect(await edit.remove(_b, notice: 'Removed beta'), isTrue);
      expect(api.calls.last, 'remove $_b');
      expect(chat.roster.map((p) => p.agentId), [_a]);
      expect(chat.multi, isFalse, reason: 'back to one agent: run settings return');
    });

    test('nothing changes while a reply is being written', () async {
      final api = _Api();
      final chat = _created(api)..send('hello');
      addTearDown(chat.dispose);
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a])..attach(chat);
      expect(edit.locked, isTrue);
      expect(await edit.add(_b, notice: 'n'), isFalse);
      expect(api.calls, isEmpty);
    });
  });

  group('new chat page', () {
    testWidgets('the sheet adds through a picker: members checked, blocked agents dimmed, a search box',
        (tester) async {
      final api = _Api();
      await tester.pumpWidget(_wrap(_App(api), NewChatScreen(agent: _agents[0])));
      expect(_who(tester), startsWith('alpha ·'));
      await tester.tap(find.byType(RoomFaces));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsNothing, reason: 'the primary is never removed');
      await tester.tap(find.byKey(const ValueKey('add-agent')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('agent-search')), findsOneWidget);
      expect(find.text('Up to 8 agents'), findsOneWidget);
      ListTile row(String id) => tester.widget<ListTile>(find.byKey(ValueKey('agent:$id')));
      expect(row(_a).onTap, isNull, reason: 'already in the conversation');
      expect(find.descendant(of: find.byKey(const ValueKey('agent:$_a')), matching: find.text('In conversation')),
          findsOneWidget);
      expect(row(_c).onTap, isNull);
      expect(find.text("Its daemon doesn't support multi-agent conversations"), findsOneWidget);
      expect(row(_d).onTap, isNull);
      expect(find.text('Offline'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('agent-search')), 'BET');
      await tester.pump();
      expect(find.byKey(const ValueKey('agent:$_c')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('agent:$_b')));
      await tester.pumpAndSettle();
      expect(_who(tester), startsWith('alpha, beta ·'));
      expect(api.calls, isEmpty, reason: 'not created yet: the first send creates it with both');
    });

    testWidgets('the faces in the header are named for VoiceOver, one agent or several', (tester) async {
      final semantics = tester.ensureSemantics();
      final api = _Api();
      await tester.pumpWidget(_wrap(_App(api), NewChatScreen(agent: _agents[0])));
      expect(find.bySemanticsLabel('Agent: alpha'), findsOneWidget);
      // The initials drawn for an agent without an icon are not read out on their own.
      expect(find.bySemanticsLabel(RegExp(r'^A$|\nA$')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(_App(api), NewChatScreen(agent: _agents[0], roster: _agents.sublist(0, 2))));
      expect(find.bySemanticsLabel('Agents: alpha, beta'), findsOneWidget);
      // A coordinator conversation's agents never change: the faces are not a button, still named.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(_App(api), NewChatScreen(agent: _agents[0], conversationId: _conv)));
      expect(find.byType(RoomFaces), findsNothing);
      expect(find.bySemanticsLabel('Agent: alpha'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('swiping an agent away asks first, then removes it', (tester) async {
      final api = _Api();
      await tester.pumpWidget(_wrap(_App(api), NewChatScreen(agent: _agents[0], roster: _agents.sublist(0, 2))));
      await tester.tap(find.byType(RoomFaces));
      await tester.pumpAndSettle();
      expect(find.byType(Dismissible), findsOneWidget, reason: 'only the agent that is not the primary');
      await tester.drag(find.byKey(const ValueKey('member:$_b')), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('Remove beta?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove beta?'), findsNothing);
      expect(_who(tester), startsWith('alpha ·'));
    });

    testWidgets('while a reply is written the sheet offers no change and says why', (tester) async {
      await tester.pumpWidget(_wrap(
        _App(_Api()),
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showParticipants(context,
                  agents: [RoomMember(agent: _agents[0], primary: true), RoomMember(agent: _agents[1])],
                  people: const [],
                  edit: RosterActions(onAdd: () {}, onRemove: (_) {}, lockedReason: 'Wait for the current reply to finish')),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Wait for the current reply to finish'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byKey(const ValueKey('add-agent'))).enabled, isFalse);
      expect(tester.widget<Dismissible>(find.byType(Dismissible)).direction, DismissDirection.none);
    });

    testWidgets('a reopened conversation offers no add or remove; its owner is told why', (tester) async {
      SessionRow row(String sid, String agent, String name) => SessionRow.fromJson({
            'sessionId': sid,
            'agentId': agent,
            'agentName': name,
            'sessionKey': {'platform': 'webchat', 'channel': 'c', 'thread': 'webchat:c'},
          });
      await tester.pumpWidget(_wrap(
        _App(_Api()),
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showParticipants(context,
                  agents: [
                    RoomMember(session: row('s-a', _a, 'alpha'), focused: true),
                    RoomMember(session: row('s-b', _b, 'beta')),
                  ],
                  people: const [],
                  addOnlyAtCreation: true),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Agents can only be added when creating a conversation'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-agent')), findsNothing);
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byTooltip('Remove beta'), findsNothing);
    });
  });

  group('@ list', () {
    Widget view(_App app, RosterEdit edit, MentionTextController text) => _wrap(
          app,
          Scaffold(
            body: ListenableBuilder(
              listenable: edit,
              builder: (context, _) => ChatView(
                  agent: _agents[0],
                  agentId: _a,
                  agentName: 'alpha',
                  roster: edit.ids,
                  rosterEdit: edit,
                  draftController: text),
            ),
          ),
        );

    Future<void> type(WidgetTester tester, MentionTextController text, String value) async {
      text.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
      await tester.pump();
    }

    testWidgets('a single-agent new chat lists agents to add, dims those that cannot join', (tester) async {
      final api = _Api();
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a]);
      final text = MentionTextController();
      await tester.pumpWidget(view(_App(api), edit, text));
      expect(find.byTooltip('Mention an agent'), findsOneWidget, reason: 'the @ button pulls someone in here');
      await type(tester, text, '@');
      expect(find.byType(MentionList), findsOneWidget);
      expect(find.text('In conversation'), findsOneWidget);
      expect(find.text('Add to conversation'), findsOneWidget, reason: 'beta only: gamma and delta cannot join');
      expect(find.text("Its daemon doesn't support multi-agent conversations"), findsOneWidget);
      await tester.tap(find.text('gamma'));
      await tester.pump();
      expect(text.text, '@', reason: 'a dimmed row is not picked');
      await type(tester, text, '@be');
      await tester.tap(find.text('beta'));
      await tester.pump();
      expect(text.text, '@beta ');
      expect(edit.ids, [_a, _b]);
      expect(api.calls, isEmpty);
    });

    testWidgets('adding waits before sending, and a refusal takes the mention back out and says why',
        (tester) async {
      final api = _Api()
        ..hold = Completer<void>()
        ..refuse = 'agent $_b is not on a daemon that supports multi-agent conversations';
      final chat = _created(api);
      addTearDown(chat.dispose);
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a])..attach(chat);
      final text = MentionTextController();
      await tester.pumpWidget(view(_App(api), edit, text));
      await type(tester, text, 'hi @be');
      await tester.tap(find.text('beta'));
      await tester.pump();
      expect(text.text, 'hi @beta ');
      expect(api.calls, ['add $_b']);
      expect(tester.widget<SendButton>(find.byType(SendButton)).enabled, isFalse, reason: 'adding: send waits');
      api.hold!.complete();
      await tester.pump();
      await tester.pump();
      expect(text.text, 'hi ');
      expect(find.text('agent beta is not on a daemon that supports multi-agent conversations'), findsOneWidget);
      expect(edit.ids, [_a]);
      expect(tester.widget<SendButton>(find.byType(SendButton)).enabled, isTrue);
    });

    testWidgets('a refusal keeps text the person edited meanwhile', (tester) async {
      final api = _Api()
        ..hold = Completer<void>()
        ..refuse = 'conversation is full';
      final chat = _created(api);
      addTearDown(chat.dispose);
      final edit = RosterEdit(client: api, orgId: 'o', roster: [_a])..attach(chat);
      final text = MentionTextController();
      await tester.pumpWidget(view(_App(api), edit, text));
      await type(tester, text, '@be');
      await tester.tap(find.text('beta'));
      await tester.pump();
      await type(tester, text, '@beta look');
      api.hold!.complete();
      await tester.pump();
      await tester.pump();
      expect(text.text, '@beta look');
      expect(find.text('conversation is full'), findsOneWidget);
    });
  });
}
