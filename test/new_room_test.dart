import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/coordinator.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/webchat/attach_tray.dart';
import 'package:agentconnect/core/webchat/attachments.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/agent_picker.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/new_chat_screen.dart';
import 'package:agentconnect/features/chat/new_room.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// Records each webchat mint; a multi-agent creation is refused with the server's 409 while [refuse] is set.
class _Api extends ApiClient {
  _Api() : super('https://api.example.test/v1', _Tokens());
  final mints = <(String, Map<String, Object?>)>[];
  bool refuse = true;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path.endsWith('/token')) {
      mints.add((path, Map<String, Object?>.from(body as Map)));
      if (refuse) {
        throw ApiException(409, null, 'agent $_b is not on a daemon that supports multi-agent conversations');
      }
      throw ApiException(503);
    }
    if (method == 'GET' && path.endsWith('/agents')) return [];
    return null;
  }
}

Agent _agent(String id, String name, String daemon, {String status = 'active'}) => Agent.fromJson(
    {'id': id, 'name': name, 'status': status, 'ahpWebchat': true, 'daemonId': daemon, 'placementKind': 'daemon'});

Machine _daemon(String id, {bool multi = true, String status = 'ready'}) => Machine(
    id: id,
    name: id,
    status: status,
    health: 'ok',
    cloud: false,
    features: {if (multi) webchatMultiAgentFeature, sessionModeAutoFeature});

final _agents = [
  _agent(_a, 'alpha', 'd-new'),
  _agent(_b, 'beta', 'd-new'),
  _agent(_c, 'gamma', 'd-old'),
  _agent(_d, 'delta', 'd-down'),
];
final _machines = [_daemon('d-new'), _daemon('d-old', multi: false), _daemon('d-down', status: 'offline')];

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
      ..agents = _agents
      ..machines = _machines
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an agent joins a multi-agent conversation when it and its daemon are online and the daemon supports it', () {
    expect(roomBlock(_agents[0], _machines), isNull);
    expect(roomBlock(_agents[2], _machines), RoomBlock.unsupported);
    expect(roomBlock(_agents[3], _machines), RoomBlock.offline);
    expect(roomBlock(_agent(_a, 'alpha', 'd-new', status: 'paused'), _machines), RoomBlock.offline);
    expect(roomBlock(_agents[2], null), isNull, reason: 'unknown machines leave it to the server');
    expect(rosterBlocks([_agents[2]], _machines), isEmpty, reason: 'one agent needs no multi-agent support');
    expect(rosterBlocks(_agents, _machines), {_c: RoomBlock.unsupported, _d: RoomBlock.offline});
  });

  testWidgets("the server's refusal names the agent by its name", (tester) async {
    await tester.pumpWidget(_wrap(_App(_Api()), Builder(builder: (context) {
      final l = AppLocalizations.of(context);
      return Column(children: [
        Text(roomRefusalText(l, 'agent $_b is not on a daemon that supports multi-agent conversations',
            (id) => id == _b ? 'beta' : null)),
        Text(roomRefusalText(l, null, null)),
      ]);
    })));
    expect(find.text('agent beta is not on a daemon that supports multi-agent conversations'), findsOneWidget);
    expect(find.text("Couldn't start a conversation with these agents. Nothing was sent."), findsOneWidget);
  });

  test('a new chat with several agents creates the conversation with all of them, never through an agent', () async {
    final api = _Api();
    final chat = ChatController(client: api, orgId: 'org', agentId: _a, newRoster: [_a, _b]);
    final connecting = chat.connect();
    chat.send('hello both');
    await connecting;
    final (path, body) = api.mints.single;
    expect(path, '/orgs/org/webchat/conversations/token');
    expect(body, {
      'agentIds': [_a, _b],
      'protocol': 'legacy',
    });
    // 409: nothing was sent, the reason is kept, the text goes back to the box once.
    expect(chat.conn, ChatConn.failed);
    expect(chat.note?.kind, ComposerNoteKind.roomRefused);
    expect(chat.roomRefusal, contains(_b));
    expect(chat.items, isEmpty);
    expect(chat.busy, isFalse);
    expect(chat.takeUnsent()?.text, 'hello both');
    expect(chat.takeUnsent(), isNull);

    // The next message asks again.
    chat.send('again');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(api.mints.length, 2);
    expect(api.mints.last.$2['agentIds'], [_a, _b]);
    chat.dispose();
  });

  test("a refused creation gives back the message's attachments, and the tray takes them back ready", () async {
    final api = _Api();
    const image = ImageAttachment(name: 'shot.png', mimeType: 'image/png', data: 'iVBORw0KGgo=');
    const file = UploadedFile(uploadId: 'u-1', name: 'notes.txt', mimeType: 'text/plain', size: 12, sha256: 'x');
    final chat = ChatController(client: api, orgId: 'org', agentId: _a, newRoster: [_a, _b]);
    final connecting = chat.connect();
    chat.send('', images: [image], files: [file]);
    await connecting;
    final back = chat.takeUnsent()!;
    expect(back.text, isEmpty);
    expect(back.images.single.name, 'shot.png');
    expect(back.files.single.uploadId, 'u-1');
    chat.dispose();

    final tray = AttachTray(client: api, orgId: 'org', agentId: _a, uploads: true);
    tray.restore(back.images, back.files);
    expect(tray.ready, isTrue);
    expect(tray.items.map((p) => p.name), ['shot.png', 'notes.txt']);
    final (images, files) = tray.take();
    expect(images.single.data, image.data);
    expect(files.single.uploadId, 'u-1');
    tray.dispose();
  });

  test('a new chat with one agent keeps the per-agent mint', () async {
    final api = _Api()..refuse = false;
    final chat = ChatController(client: api, orgId: 'org', agentId: _a, newRoster: [_a]);
    await chat.connect();
    chat.dispose();
    expect(api.mints.single.$1, '/orgs/org/agents/$_a/webchat/token');
    expect(api.mints.single.$2, {'protocol': 'legacy'});
  });

  testWidgets('Home: "+" adds agents as chips, dims those that cannot join, and sends to all of them',
      (tester) async {
    tester.view.physicalSize = const Size(375, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _Api();
    final app = _App(api);
    await tester.pumpWidget(_wrap(app, HomeScreen(onTab: (_) {})));
    await tester.pump();
    expect(find.text('Ask alpha anything…'), findsOneWidget);

    await tester.tap(find.byTooltip('Add an agent'));
    await tester.pumpAndSettle();
    // Members are checked, agents that can't join say why and can't be picked.
    final sheet = find.byType(BottomSheet);
    expect(find.descendant(of: sheet, matching: find.text('In conversation')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('Offline')), findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text("Its daemon doesn't support multi-agent conversations")),
        findsOneWidget);
    expect(find.text('Up to 8 agents'), findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.text('gamma')));
    await tester.pumpAndSettle();
    expect(find.text('Up to 8 agents'), findsOneWidget, reason: 'a dimmed agent is not picked');
    await tester.tap(find.descendant(of: sheet, matching: find.text('beta')));
    await tester.pumpAndSettle();

    expect(find.text('Ask 2 agents anything…'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove alpha'), findsOneWidget);
    expect(find.bySemanticsLabel('Remove beta'), findsOneWidget);

    // Removing the first chip makes the next the primary; adding again restores two.
    await tester.tap(find.bySemanticsLabel('Remove alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Ask beta anything…'), findsOneWidget);
    await tester.tap(find.byTooltip('Add an agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('alpha')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'hello both');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();

    final screen = tester.widget<NewChatScreen>(find.byType(NewChatScreen));
    expect([for (final a in screen.roster) a.id], [_b, _a]);
    final view = tester.widget<ChatView>(find.byType(ChatView));
    expect(view.roster, [_b, _a]);
    expect(view.byAuthor, isTrue);
    expect(api.mints.single.$1, '/orgs/org/webchat/conversations/token', reason: 'not the coordinator');
    expect(api.mints.single.$2['agentIds'], [_b, _a]);
    // Refused: the reason shows with the agent's name, and the message is back in the box, unsent.
    expect(find.text('agent beta is not on a daemon that supports multi-agent conversations'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'hello both'), findsOneWidget);
  });

  testWidgets('a chip whose agent cannot join holds the send back and says why', (tester) async {
    tester.view.physicalSize = const Size(375, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = _App(_Api());
    app.orgData!.machines = null;
    await tester.pumpWidget(_wrap(app, HomeScreen(onTab: (_) {})));
    await tester.pump();
    await tester.tap(find.byTooltip('Add an agent'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('beta')));
    await tester.pumpAndSettle();
    // The daemons load while composing: theirs lacks multi-agent support.
    app.orgData!.machines = [_daemon('d-new', multi: false)];
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pumpAndSettle();
    expect(find.text("alpha's daemon doesn't support conversations with several agents yet."), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Send'));
    await tester.pumpAndSettle();
    expect(find.byType(NewChatScreen), findsNothing);
  });

  testWidgets('New Chat: a row starts with one agent; "+" gathers several to start with', (tester) async {
    final app = _App(_Api());
    List<Agent>? picked;
    await tester.pumpWidget(_wrap(
        app,
        Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: () async => picked = await pickAgents(context), child: const Text('open')),
          ),
        )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('beta'));
    await tester.pumpAndSettle();
    expect([for (final a in picked!) a.id], [_b]);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final add = find.byTooltip('Add an agent');
    await tester.tap(add.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('alpha'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Start chat with 2 agents'), findsOneWidget);
    // Gathering: an agent on a daemon without support can't join.
    expect(find.text("Its daemon doesn't support multi-agent conversations"), findsOneWidget);
    await tester.tap(find.text('Start chat with 2 agents'));
    await tester.pumpAndSettle();
    expect([for (final a in picked!) a.id], [_b, _a]);
  });
}
