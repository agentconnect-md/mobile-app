import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/runtime_models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/draft_store.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/webchat/attach_tray.dart';
import 'package:agentconnect/core/webchat/attachments.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/run_settings.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The message box: text kept until it is sent, the "/" commands, and the copy button of an answer.

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

const _base = 'https://api.example.test/v1';

class _Api extends ApiClient {
  _Api() : super(_base, _Tokens());
  @override
  Future<WebchatGrant> newChatGrant(String org, String agentId) async =>
      const WebchatGrant(credential: 't', relayUrl: 'https://relay.example.test', conversationId: 'fresh');
  @override
  Future<List<RuntimeCommand>> runtimeCommands(String org, String agentId) async => const [];
  @override
  Future<FileTransferConfig?> fileTransfer() async => null;
  @override
  Future<RuntimeOffer> runtimeOffer(String org, String daemonId, String? runtime) async => RuntimeOffer.fromProfile({
        'runtime': 'claude-acp',
        'models': ['opus', 'haiku'],
        'modelCatalog': {
          'models': [
            {
              'id': 'opus',
              'name': 'Opus 5.6',
              'efforts': [
                {'value': 'low'},
                {'value': 'high'}
              ],
              'defaultEffort': 'high',
              'fastMode': true,
            },
            {'id': 'haiku', 'name': 'Haiku 5.5', 'efforts': <Object?>[], 'fastMode': false},
          ],
          'permissionModes': [
            {'value': 'default'},
            {'value': 'plan'}
          ],
          'defaultPermissionMode': 'default',
        },
      });
}

Account _account(String user, {String org = 'o'}) => Account(
      id: '$user-$org',
      apiBase: _base,
      orgId: org,
      orgName: 'Org',
      userId: user,
      userName: 'Me',
      auth: const AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );

Agent _agent({String? chatActions}) => Agent(
    id: 'a', name: 'alpha', displayName: 'Alpha', runtime: 'claude-acp', daemonId: 'd', chatActions: chatActions);

class _App extends AppState {
  _App({String user = 'u', String org = 'o', List<String> daemon = const [newSessionFeature]})
      : super(secrets: MemoryStore()) {
    orgData = OrgData(client, org, null)
      ..agents = [_agent()]
      ..machines = [Machine.fromJson({
          'daemonId': 'd',
          'capabilities': {'features': daemon},
        })];
    current = _account(user, org: org);
    accounts = [current!];
  }
  @override
  final _Api client = _Api();
}

ChatView _view({
  String? sessionId = 's',
  String? conversationId = 'conv',
  String? thread,
  List<Entry> header = const [],
  String? draft,
  String? first,
  List<String> roster = const [],
  Key? key,
  Agent? agent,
}) =>
    ChatView(
      key: key ?? ValueKey((sessionId, conversationId, thread, first, draft, roster.length)),
      agent: agent ?? _agent(),
      agentId: 'a',
      agentName: 'Alpha',
      sessionId: sessionId,
      conversationId: conversationId,
      thread: thread,
      draft: draft,
      firstMessage: first,
      roster: roster,
      header: header,
      attachPolicy: AttachPolicy.imagesAndFiles,
      runDefaults: RunDefaults(model: 'opus', agent: agent ?? _agent()),
    );

Widget _page(AppState app, Widget view) => AppScope(
    state: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: view),
    ),
  );

Future<void> _open(WidgetTester tester, AppState app, Widget view) async {
  await tester.pumpWidget(_page(app, view));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

String _box(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DraftStore.instance.debugRestart();
  });

  group('unsent text', () {
    testWidgets('comes back with its conversation, also after the app was closed', (tester) async {
      final app = _App();
      await _open(tester, app, _view());
      await tester.enterText(find.byType(TextField), 'half a thought\nand more');
      await _close(tester);
      DraftStore.instance.debugRestart();
      await _open(tester, app, _view());
      expect(_box(tester), 'half a thought\nand more');

      // Not in another conversation, a thread of this one, or a new chat.
      await _open(tester, app, _view(conversationId: 'other'));
      expect(_box(tester), isEmpty);
      await _open(tester, app, _view(thread: 'root'));
      expect(_box(tester), isEmpty);
      await _open(tester, app, _view(sessionId: null, conversationId: null));
      expect(_box(tester), isEmpty);
    });

    testWidgets('belongs to one person and organization, and goes with their sign-out', (tester) async {
      final app = _App();
      await _open(tester, app, _view());
      await tester.enterText(find.byType(TextField), 'mine');
      await _close(tester);
      await _open(tester, _App(user: 'someone'), _view());
      expect(_box(tester), isEmpty);
      await tester.enterText(find.byType(TextField), 'theirs');
      await _close(tester);
      await _open(tester, _App(org: 'p'), _view());
      expect(_box(tester), isEmpty);
      await _close(tester);

      await DraftStore.instance.forget(DraftStore.ownerOf(app.current!));
      final saved = (await SharedPreferences.getInstance()).getString('composer.drafts')!;
      expect(saved, isNot(contains('mine')));
      await _open(tester, _App(user: 'someone'), _view());
      expect(_box(tester), 'theirs');
    });

    testWidgets('a page still open while its account signs out saves nothing', (tester) async {
      final app = _App();
      await _open(tester, app, _view());
      await tester.enterText(find.byType(TextField), 'secret');
      app.accounts = [];
      await DraftStore.instance.forget(DraftStore.ownerOf(app.current!));
      await tester.enterText(find.byType(TextField), 'secret, longer');
      await _close(tester);
      DraftStore.instance.debugRestart();
      expect((await SharedPreferences.getInstance()).getString('composer.drafts'), isNull);
    });

    testWidgets('sending or clearing it forgets it; a page that opens with text keeps that text', (tester) async {
      final app = _App();
      await _open(tester, app, _view());
      await tester.enterText(find.byType(TextField), 'send me');
      await tester.pump();
      await tester.tap(find.byType(SendOrStopButton));
      await tester.pump();
      expect(_box(tester), isEmpty);
      await _close(tester);
      await _open(tester, app, _view());
      expect(_box(tester), isEmpty);

      await tester.enterText(find.byType(TextField), 'kept');
      await _open(tester, app, _view(conversationId: 'conv', sessionId: 's2', draft: 'Edit this artifact'));
      expect(_box(tester), 'Edit this artifact');
      await _close(tester);
      await _open(tester, app, _view());
      expect(_box(tester), 'kept', reason: 'text nobody typed replaces nothing');
      await _close(tester);
    });

    testWidgets('typed for one agent does not come up in a new room with more', (tester) async {
      final app = _App();
      ChatView fresh([List<String> roster = const []]) => _view(sessionId: null, conversationId: null, roster: roster);
      await _open(tester, app, fresh());
      await tester.enterText(find.byType(TextField), 'for Alpha only');
      await _open(tester, app, fresh(['a', 'b']));
      expect(_box(tester), isEmpty);
      await tester.enterText(find.byType(TextField), 'for both');
      await _open(tester, app, fresh(['b', 'a', 'c']));
      expect(_box(tester), isEmpty);
      await _open(tester, app, fresh(['a']));
      expect(_box(tester), 'for Alpha only');
      await _open(tester, app, fresh(['b', 'a']));
      expect(_box(tester), 'for both');
      await _close(tester);
    });

    testWidgets('changing who a new chat is with loses neither draft nor files, and mixes up none', (tester) async {
      final app = _App();
      const open = ValueKey('open chat');
      final store = DraftStore.instance;
      final owner = DraftStore.ownerOf(app.current!);
      ChatView fresh(List<String> roster, [Key? key]) =>
          _view(sessionId: null, conversationId: null, roster: roster, key: key);
      AttachTray file(String name) => AttachTray(client: app.client, orgId: 'o', agentId: 'a', uploads: false)
        ..add([(name, Uint8List.fromList(utf8.encode('hi')), 'image/png')]);
      Finder field() => find.byType(TextField);

      // Taken out of a room before the first message: what waits for Alpha alone comes up.
      store
        ..write(owner, 'n:a', 'for Alpha')
        ..write(owner, 'n:a,b', 'for both');
      await _open(tester, app, fresh(['a', 'b'], open));
      expect(_box(tester), 'for both');
      await _open(tester, app, fresh(['a'], open));
      expect(_box(tester), 'for Alpha');
      await tester.enterText(field(), 'for Alpha, private');
      await _close(tester);
      expect(store.read(owner, 'n:a'), 'for Alpha, private');
      expect(store.read(owner, 'n:a,b'), 'for both');

      // Added while writing: the text stays in view, and is kept for the ones it was begun for.
      await _open(tester, app, fresh(['a'], open));
      await _open(tester, app, fresh(['a', 'b'], open));
      expect(_box(tester), 'for Alpha, private');
      await _close(tester);
      expect(store.read(owner, 'n:a'), 'for Alpha, private');
      expect(store.read(owner, 'n:a,b'), 'for both');

      // An empty room of two, down to one with only a file waiting.
      store
        ..write(owner, 'n:a', '')
        ..write(owner, 'n:a,b', '');
      store.stash(owner, 'n:a', file('photo.png'));
      expect(store.has(owner, 'n:a'), isTrue);
      await _open(tester, app, fresh(['a', 'b'], open));
      expect(store.has(owner, 'n:a'), isTrue);
      // Not settled: the picture's progress wheel turns while it is read.
      await tester.pumpWidget(_page(app, fresh(['a'], open)));
      await tester.pump();
      expect(store.has(owner, 'n:a'), isFalse, reason: 'the picture is on the page now');
      await tester.enterText(field(), 'secret');
      await _close(tester);
      expect(store.has(owner, 'n:a,b'), isFalse);
      expect(store.read(owner, 'n:a'), 'secret');
      final back = store.unstash(owner, 'n:a')!;
      expect(back.items.single.name, 'photo.png');
      back.dispose();

      // Nothing waits for the new set: the draft goes along.
      await _open(tester, app, fresh(['a'], open));
      await _open(tester, app, fresh(['a', 'c'], open));
      await _close(tester);
      expect(store.read(owner, 'n:a'), isNull);
      expect(store.read(owner, 'n:a,c'), 'secret');
    });

    testWidgets('a chat started from Home leaves what was typed for a new one', (tester) async {
      final app = _App();
      addTearDown(() => ChatController.debugSocket = null);
      ChatController.debugSocket = (chat, _) {
        chat.debugConnect((_) {});
        chat.debugFrame(jsonEncode({'type': 'ready', 'conversationId': 'fresh', 'participants': <Object?>[]}));
      };
      await _open(tester, app, _view(sessionId: null, conversationId: null));
      await tester.enterText(find.byType(TextField), 'later');
      await tester.pumpWidget(const SizedBox());
      await _open(tester, app, _view(sessionId: null, conversationId: null, draft: 'Edit this artifact'));
      expect(_box(tester), 'Edit this artifact');
      await tester.enterText(find.byType(TextField), 'Edit this artifact, please');
      await _close(tester);

      await tester.pumpWidget(_page(app, _view(sessionId: null, conversationId: null, first: 'Hello')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Hello'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'and then');
      await tester.pump();
      await _close(tester);
      await _open(tester, app, _view(sessionId: null, conversationId: null));
      expect(_box(tester), 'later');
      await _open(tester, app, _view(sessionId: null, conversationId: 'fresh'));
      expect(_box(tester), 'and then');
      await _close(tester);
    });

    testWidgets('a new chat that never got through leaves its text for the next one', (tester) async {
      final app = _App();
      await _open(tester, app, _view(sessionId: null, conversationId: null, draft: 'Edit this artifact'));
      await _close(tester);
      await _open(tester, app, _view(sessionId: null, conversationId: null));
      expect(_box(tester), isEmpty, reason: 'nobody typed it');
      await _open(tester, app, _view(sessionId: null, conversationId: null, draft: 'Edit this artifact'));
      await tester.enterText(find.byType(TextField), 'Edit it like this');
      await _close(tester);
      await _open(tester, app, _view(sessionId: null, conversationId: null));
      expect(_box(tester), 'Edit it like this');
      await _close(tester);
    });

    test('only the newest boxes are remembered', () async {
      final store = DraftStore.instance;
      await store.load();
      for (var i = 0; i <= DraftStore.maxDrafts; i++) {
        store.write('me', 'c:$i', 'text $i');
      }
      expect(store.read('me', 'c:0'), isNull);
      expect(store.read('me', 'c:${DraftStore.maxDrafts}'), isNotNull);
      await store.flush();
    });

    test('attachments stay while the app runs', () async {
      AttachTray tray() => AttachTray(client: _Api(), orgId: 'o', agentId: 'a', uploads: true);
      final store = DraftStore.instance;
      final first = tray()..add([('notes.txt', Uint8List.fromList(utf8.encode('hi')), 'text/plain')]);
      store.stash('me', 'c:1', first);
      expect(store.unstash('someone', 'c:1'), isNull);
      final again = tray()..adopt(store.unstash('me', 'c:1')!);
      expect(again.items.single.name, 'notes.txt');
      expect(store.unstash('me', 'c:1'), isNull);
      store.stash('me', 'c:1', again);
      await store.forget('me');
      expect(store.unstash('me', 'c:1'), isNull);
    });
  });

  group('commands', () {
    // The list shows about four rows; the rest are below.
    Future<List<String>> words(WidgetTester tester) async {
      List<String> shown() => [
            for (final t in tester.widgetList<Text>(find.byType(Text)))
              if (t.data case final d? when d.startsWith('/')) d
          ];
      final top = shown();
      if (top.isEmpty) return top;
      await tester.drag(find.text(top.first), const Offset(0, -200));
      await tester.pumpAndSettle();
      return {...top, ...shown()}.toList();
    }

    testWidgets('are there before the session reports anything', (tester) async {
      final app = _App();
      await _open(tester, app, _view());
      await tester.enterText(find.byType(TextField), '/');
      await tester.pumpAndSettle();
      expect(await words(tester), ['/new', '/model', '/effort', '/permission', '/fast']);
      await tester.enterText(find.byType(TextField), '/effort ');
      await tester.pump();
      expect(find.text('Low'), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('are only the ones that would work', (tester) async {
      Future<List<String>> offered(AppState app, ChatView view) async {
        await _close(tester);
        await _open(tester, app, view);
        await tester.enterText(find.byType(TextField), '/');
        await tester.pumpAndSettle();
        final out = await words(tester);
        await tester.enterText(find.byType(TextField), '');
        return out;
      }

      const settings = ['/model', '/effort', '/permission', '/fast'];
      // A daemon that can't start over, a chat that hasn't begun, a thread.
      expect(await offered(_App(daemon: const []), _view()), settings);
      expect(await offered(_App(), _view(sessionId: null, conversationId: null)), settings);
      expect(await offered(_App(), _view(thread: 'root')), settings);
      // People in this agent's chats may not change its settings.
      expect(await offered(_App(), _view(agent: _agent(chatActions: 'approve'))), ['/new']);
      expect(await offered(_App(), _view(agent: _agent(chatActions: 'settings'))), ['/new', ...settings]);
      await _close(tester);
    });

    testWidgets('/new starts over and says what happened', (tester) async {
      final app = _App();
      final sent = <String>[];
      await _open(tester, app, _view(header: const [UserEntry('Hi', 'Me')]));
      await tester.enterText(find.byType(TextField), '/ne');
      await tester.pumpAndSettle();
      await tester.tap(find.text('/new'));
      await tester.pump();
      final chat = tester.widget<EntryView>(find.byType(EntryView).first).chat!..debugConnect(sent.add);
      expect(_box(tester), isEmpty);
      chat.debugFrame(jsonEncode({'type': 'new_session', 'ack': {'accepted': true, 'reason': 'cleared'}}));
      await tester.pumpAndSettle();
      expect(find.text('🆕 Cleared. This conversation continues with a fresh context.'), findsOneWidget);

      // Typed in full it runs too, and is never sent as a message.
      await tester.enterText(find.byType(TextField), '/clear');
      await tester.pump();
      await tester.tap(find.byType(SendOrStopButton));
      await tester.pump();
      expect(sent.map((s) => jsonDecode(s)['type']), ['new_session']);
      chat.debugFrame(jsonEncode({'type': 'new_session', 'ack': {'accepted': false, 'reason': 'busy'}}));
      await tester.pumpAndSettle();
      expect(find.text('A turn is still running — stop it first, then /new.'), findsOneWidget);
      await _close(tester);
      await tester.pump(const Duration(seconds: 20));
    });

    test('a start over nobody answers fails; a refusal keeps its words', () async {
      final sent = <String>[];
      final chat = ChatController(client: _Api(), orgId: 'o', agentId: 'a')..debugConnect(sent.add);
      final silent = await chat.newSession(timeout: const Duration(milliseconds: 10));
      expect(silent, (ok: false, reason: 'unavailable'));
      final refused = chat.newSession();
      chat.debugFrame(jsonEncode({'type': 'new_session', 'ack': {'accepted': false, 'reason': 'Only the owner may.'}}));
      expect(await refused, (ok: false, reason: 'Only the owner may.'));
      chat.dispose();
    });
  });

  group('copying an answer', () {
    test('takes all of one turn, leaving out what is still being written', () {
      const a1 = AgentEntry('First'), a2 = AgentEntry('Second'), a3 = AgentEntry('Third');
      const rows = [UserEntry('Q', 'Me'), a1, ToolEntry(title: 't', status: 'completed'), a2, UserEntry('Q2', 'Me'), a3];
      expect(answerCopies(rows), {a2: 'First\n\nSecond', a3: 'Third'});
      expect(answerCopies(rows, streaming: true), {a2: 'First\n\nSecond'});
      // A room: each agent's own words.
      const b = AgentEntry('Mine', agentId: 'b'), c = AgentEntry('Yours', agentId: 'c');
      expect(answerCopies(const [b, c]), {b: 'Mine', c: 'Yours'});
    });

    testWidgets('has a button under it, big enough to hit', (tester) async {
      String? clip;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String;
        return null;
      });
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
        debugDefaultTargetPlatformOverride = platform;
        clip = null;
        await _open(tester, _App(), _view(header: const [
          UserEntry('Q', 'Me'),
          AgentEntry('One **bold** line'),
          AgentEntry('- a\n- b'),
        ]));
        final button = find.byTooltip('Copy message');
        expect(button, findsOneWidget);
        final size = tester.getSize(button);
        if (platform != TargetPlatform.macOS) expect(size.shortestSide, greaterThanOrEqualTo(44));
        await tester.tap(button);
        await tester.pump();
        expect(clip, 'One **bold** line\n\n- a\n- b');
        expect(find.text('Copied'), findsOneWidget);
        await _close(tester);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
