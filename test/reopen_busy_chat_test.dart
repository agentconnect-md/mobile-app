// Opening a conversation, or coming back to it, while its agent is writing.
//
// [_Daemon] keeps a turn's stream as the daemon does (agentconnect `packages/daemon/src/webchat/transport.ts`:
// `probeWebchatStream`, `resumeWebchatStream`): a resume counts only when numbered above the last one, whoever sent
// that, replays from the start or after an index, and is refused once the start is gone. The saved rows follow
// `docs/designs/webchat-transcript-refresh.md` §2: steps are saved as they happen, reply text when the turn ends,
// under the `postId` the stream named.

import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/streaming/live_updates.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';

const _agent = 'agent';
const _turn = '77777777-7777-4777-8777-777777777777';

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

class _Daemon {
  /// The running turn's output events, by index; null: nothing runs.
  List<Map<String, Object?>>? stream;
  String turn = _turn;

  /// The highest resume it has taken, from any device.
  int generation = 0;

  /// The first index it can still replay.
  int floor = 0;

  /// The relay has no link to it.
  bool unreachable = false;

  /// A daemon or relay that predates `attach`.
  bool old = false;

  final frames = <Map<String, dynamic>>[];
  ChatController? chat;

  /// Opens a connection for [c], as the relay does.
  void connect(ChatController c) {
    chat = c;
    c.debugConnect((s) {
      final f = jsonDecode(s) as Map<String, dynamic>;
      frames.add(f);
      // Answered after the app has finished with the frame it is handling, as on a socket.
      Future.microtask(() => _answer(f));
    });
    _send({
      'type': 'ready',
      'conversationId': 'c',
      'participants': [
        {'agentId': _agent, 'name': 'Agent'}
      ],
      'features': ['webchat-thread-scope-v1'],
    });
  }

  Iterable<Map<String, dynamic>> sent(String type) => frames.where((f) => f['type'] == type);

  void _send(Map<String, Object?> f) => chat!.debugFrame(jsonEncode(f));

  void _verdict(String type, {String? reason, int? generation, bool named = true}) => _send({
        'type': type,
        'ack': {
          'accepted': reason == null,
          'agentId': _agent,
          if (named) 'turnId': turn,
          'reason': ?reason,
          'generation': ?generation,
        }
      });

  void _answer(Map<String, dynamic> f) {
    switch (f['type']) {
      case 'attach' when old:
        _send({'type': 'error', 'message': 'unrecognized frame'});
      case 'attach' when unreachable:
        _verdict('attached', reason: 'no_agent', named: false);
      case 'attach' when stream == null:
        _verdict('attached', reason: 'stream_not_found', named: false);
      case 'attach' when floor > 0:
        _verdict('attached', reason: 'stream_gap');
      case 'attach':
        _verdict('attached', generation: generation);
      case 'resume' when unreachable:
        _send({'type': 'error', 'message': 'agent daemon offline'});
      case 'resume' when stream == null || f['turnId'] != turn:
        _verdict('resumed', reason: 'stream_not_found', named: false);
      case 'resume' when (f['generation'] as int) <= generation:
        _verdict('resumed', reason: 'stream_stale');
      case 'resume':
        generation = f['generation'] as int;
        final after = f['afterIndex'] as int;
        if (after < floor - 1) return _verdict('resumed', reason: 'stream_gap');
        for (var i = after + 1; i < stream!.length; i++) {
          _output(i);
        }
        _verdict('resumed');
      case null:
        turn = f['turnId'] as String;
        stream = [];
        generation = 0;
        _send({
          'type': 'ack',
          'ack': {'accepted': true, 'turnId': turn, 'agentId': _agent}
        });
    }
  }

  void _output(int i) => _send({
        'type': 'output',
        'output': {'conversationId': 'c', 'turnId': turn, 'agentId': _agent, 'index': i, 'event': stream![i]}
      });

  /// The agent goes on; [heard]: this app's connection carries the stream.
  void write(Map<String, Object?> event, {bool heard = true}) {
    stream!.add(event);
    if (heard) _output(stream!.length - 1);
  }

  void end({bool heard = true}) {
    final last = stream!.length - 1;
    stream = null;
    if (!heard) return;
    _send({
      'type': 'done',
      'done': {'conversationId': 'c', 'turnId': turn, 'agentId': _agent, 'stopReason': 'end_turn', 'lastIndex': last}
    });
  }
}

Map<String, Object?> _says(String text, String post) =>
    {'kind': 'message', 'text': text, 'segmentId': post, 'postId': post};
Map<String, Object?> _runs(String id, String title, [String status = 'completed']) =>
    {'kind': 'tool_call', 'toolCallId': id, 'title': title, 'status': status};

ChatController _chat(_Daemon d) => ChatController(
    client: ApiClient('https://api.example.test/v1', _NoTokens()), orgId: 'o', agentId: _agent, conversationId: 'c')
  ..debugReopen = (() async => d.connect(d.chat!));

List<String> _texts(ChatController c) => [
      for (final i in c.items)
        if (i.kind == LiveKind.agent) i.text
    ];

Future<void> _tick() => Future<void>.delayed(Duration.zero);

class _Api extends FakeArtifactApi {
  List<Map<String, Object?>> rows = const [];
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/orgs/org/sessions/s/messages') return {'messages': rows};
    if (path == '/orgs/org/sessions/s') {
      return {
        'sessionId': 's',
        'agentId': _agent,
        'sessionKey': {'platform': 'webchat', 'channel': 'c'},
      };
    }
    if (path == '/orgs/org/webchat/conversations/token') {
      return {'token': 't', 'relayUrl': 'https://relay.example.test', 'conversationId': 'c'};
    }
    return super.request(method, path, query: query, body: body);
  }
}

/// Live updates the test sends by hand.
class _Live extends LiveUpdates {
  _Live(ApiClient client) : super(client, 'org');
  void Function(LiveEvent)? _to;
  late final Stream<LiveEvent> _events = Stream<LiveEvent>.multi((c) => _to = c.add);
  @override
  Stream<LiveEvent> get events => _events;
  void send(LiveEvent e) => _to?.call(e);
}

class _App extends FakeArtifactApp {
  _App(super.client);
  @override
  late final _Live live = _Live(client);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<_App> _open(WidgetTester tester, _Api api, {String status = 'prompting', DateTime? active}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = _App(api);
  final row = SessionRow(
      sessionId: 's',
      agentId: _agent,
      agentName: 'Agent',
      platform: 'webchat',
      channelId: 'c',
      status: status,
      activityState: 'idle',
      lastActivityAt: active ?? DateTime.now().subtract(const Duration(minutes: 10)));
  await tester.pumpWidget(wrapArtifactApp(
      app, SessionScreen(conversation: Conversation(key: 's', platform: 'webchat', sessions: [row]))));
  await _settle(tester);
  return app;
}

/// The words on screen, top to bottom, of [expected] and nothing twice.
void _expectOrder(WidgetTester tester, List<String> expected) {
  double? above;
  for (final text in expected) {
    final f = find.textContaining(text, findRichText: true);
    expect(f, findsOneWidget, reason: text);
    final y = tester.getTopLeft(f).dy;
    if (above != null) expect(y, greaterThan(above), reason: '$text is below what came before it');
    above = y;
  }
}

Map<String, Object?> _user(int seq, String text) =>
    {'seq': seq, 'sender': 'u', 'kind': 'text', 'text': text, 'postId': 'u$seq'};
Map<String, Object?> _saved(int seq, String text, String post) =>
    {'seq': seq, 'sender': _agent, 'kind': 'text', 'text': text, 'postId': post};
Map<String, Object?> _step(int seq, String id, String title) => {
      'seq': seq,
      'sender': _agent,
      'kind': 'tool',
      'text': title,
      'toolCallId': id,
      'status': 'completed',
      'body': jsonEncode({'toolCallId': id, 'status': 'completed'}),
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('picking up a running reply', () {
    test('one that was picked up before goes on, and can be stopped', () async {
      // Opened a second time, or open on another device too: the daemon has taken three resumes.
      final d = _Daemon()
        ..stream = [_says('Hel', 'p')]
        ..generation = 3;
      final c = _chat(d)..attachOnReady = true;
      d.connect(c);
      await _tick();
      await _tick();
      expect(c.busy, isTrue);
      expect(c.note, isNull);
      expect(d.sent('resume').map((f) => f['generation']), [4], reason: 'asked for once, above the last');
      d.write(_says('lo', 'p'));
      expect(_texts(c), ['Hello']);
      d.end();
      expect((c.busy, c.note), (false, null));
      c.dispose();
    });

    test('coming back after another device resumed it: no warning, and the reply is whole', () async {
      final d = _Daemon();
      final c = _chat(d);
      d.connect(c);
      c.send('go');
      await _tick();
      d.write(_says('Hel', 'p'));
      // In the background for 25 seconds; the browser, open on the same chat, resumed the reply twice.
      d
        ..generation = 2
        ..write(_says('lo', 'p'), heard: false);
      c.foreground(const Duration(seconds: 25));
      for (var i = 0; i < 6; i++) {
        await _tick();
      }
      expect((c.busy, c.note), (true, null));
      expect(_texts(c), ['Hello']);
      d.write(_says('!', 'p'));
      d.end();
      expect((c.busy, c.note), (false, null));
      expect(_texts(c), ['Hello!']);
      c.dispose();
    });
  });

  group('a running reply that can\'t be streamed any more', () {
    testWidgets('still counts as running until the daemon says it is over', (tester) async {
      final d = _Daemon()
        ..stream = [_says('x', 'p')]
        ..floor = 1;
      final c = _chat(d)..attachOnReady = true;
      d.connect(c);
      await tester.pump();
      expect((c.busy, c.note), (true, null));
      await tester.pump(const Duration(seconds: 6));
      expect(d.sent('attach').length, 2, reason: 'asked again');
      expect(c.busy, isTrue);
      d.end(heard: false);
      await tester.pump(const Duration(seconds: 6));
      expect((c.busy, c.note), (false, null));
      final asked = d.sent('attach').length;
      await tester.pump(const Duration(seconds: 30));
      expect(d.sent('attach').length, asked, reason: 'nothing left to ask');
      c.dispose();
    });

    testWidgets('after an interruption, on a daemon that can\'t say: ends with the note', (tester) async {
      final d = _Daemon()..old = true;
      final c = _chat(d);
      d.connect(c);
      c.send('go');
      await tester.pump();
      d.write(_says('Hel', 'p'));
      d.generation = 2;
      c.foreground(const Duration(seconds: 25));
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(c.busy, isFalse);
      expect(c.note?.kind, ComposerNoteKind.turnLost);
      c.dispose();
    });

    testWidgets('the warning goes, and the reply is read, once the turn is known to be over', (tester) async {
      final d = _Daemon();
      final c = _chat(d);
      d.connect(c);
      c.send('go');
      await tester.pump();
      d.write(_says('Hel', 'p'));
      d.unreachable = true;
      c.foreground(const Duration(seconds: 25));
      await tester.pump();
      expect((c.busy, c.note?.kind), (false, ComposerNoteKind.turnLost));
      final over = c.turnsOver;
      d
        ..unreachable = false
        ..end(heard: false);
      await tester.pump(const Duration(seconds: 6));
      expect(c.note, isNull);
      expect(c.turnsOver, over + 1);
      c.dispose();
    });

    testWidgets('the warning goes when the agent can be reached again, and the reply goes on where it was',
        (tester) async {
      final d = _Daemon();
      final c = _chat(d);
      d.connect(c);
      c.send('go');
      await tester.pump();
      d.write(_says('Hel', 'p'));
      d.unreachable = true;
      c.foreground(const Duration(seconds: 25));
      await tester.pump();
      d
        ..unreachable = false
        ..write(_says('lo', 'p'), heard: false);
      await tester.pump(const Duration(seconds: 6));
      expect((c.busy, c.note), (true, null));
      expect(_texts(c), ['Hello']);
      c.dispose();
    });
  });

  group('the conversation', () {
    late _Daemon d;
    late _Api api;
    setUp(() {
      d = _Daemon();
      api = _Api();
      ChatController.debugSocket = (chat, _) => d.connect(chat);
      addTearDown(() => ChatController.debugSocket = null);
    });

    testWidgets('opened mid-reply shows each step once and Stop', (tester) async {
      d
        ..stream = [_runs('t1', 'first step'), _runs('t2', 'second step'), _says('Almost', 'p9')]
        ..generation = 1;
      api.rows = [_user(1, 'Older question'), _saved(2, 'Older answer', 'p1'), _user(3, 'Newest question'),
          _step(4, 't1', 'first step')];
      await _open(tester, api);
      _expectOrder(tester, ['Older question', 'Older answer', 'Newest question', 'Almost']);
      expect(find.textContaining('Ran 2 commands'), findsOneWidget);
      expect(find.byTooltip('Stop'), findsOneWidget);
      expect(find.textContaining('could not be resumed'), findsNothing);
      // The turn ends and its rows are read: they take over, once each.
      api.rows = [...api.rows, _step(5, 't2', 'second step'), _saved(6, 'Almost there', 'p9')];
      d
        ..write(_says(' there', 'p9'))
        ..end();
      await _settle(tester);
      _expectOrder(tester, ['Newest question', 'Almost there']);
      expect(find.textContaining('Ran 2 commands'), findsOneWidget);
      expect(find.byTooltip('Stop'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('keeps the newest answer last when an older turn still counts as running', (tester) async {
      // The daemon replays a turn whose answer is saved, with newer questions and answers after it.
      d.stream = [
        _runs('t1', 'count people'),
        _says('🔒 Permission requested.', 'n1'),
        {'kind': 'not_known_here'},
        _runs('t2', 'write the table'),
        _says('The density table', 'p1'),
      ];
      api.rows = [
        _user(1, 'Make a table'), _step(2, 't1', 'count people'), _step(3, 't2', 'write the table'),
        _saved(4, 'The density table', 'p1'),
        _user(5, 'And the newest question'), _saved(6, 'The newest answer', 'p2'),
      ];
      await _open(tester, api);
      _expectOrder(tester, ['Make a table', 'The density table', 'And the newest question', 'The newest answer']);
      expect(find.textContaining('Permission requested'), findsNothing);
      expect(find.byType(UnsupportedEntry), findsNothing);
      expect(find.textContaining('web console to view this'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('the same words said before are not taken for the reply being written', (tester) async {
      d.stream = [_says('PONG', 'p2')];
      api.rows = [_user(1, 'Say PONG'), _saved(2, 'PONG', 'p1'), _user(3, 'Again')];
      await _open(tester, api);
      expect(find.textContaining('PONG', findRichText: true), findsNWidgets(3));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('opened from an old list row while the agent is only starting up', (tester) async {
      d.stream = [];
      api.rows = [_user(1, 'Question'), _saved(2, 'Answer', 'p1'), _user(3, 'Next question')];
      await _open(tester, api, status: 'idle');
      expect(find.byTooltip('Stop'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('no connection to look with is no lost connection', (tester) async {
      ChatController.debugSocket = (_, _) => throw const FormatException('no network');
      api.rows = [_user(1, 'Question')];
      await _open(tester, api, status: 'idle');
      await tester.pump(const Duration(seconds: 5)); // Tried again meanwhile.
      expect(find.textContaining('Connection lost'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('an answered chat from an old list row asks nothing', (tester) async {
      api.rows = [_user(1, 'Question'), _saved(2, 'Answer', 'p1')];
      await _open(tester, api, status: 'idle');
      expect(d.frames, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opened from an old list row finds the running reply when the agent moves', (tester) async {
      d.stream = [_says('Working on it', 'p9')];
      api.rows = [_user(1, 'Question'), _saved(2, 'Answer', 'p1')];
      final app = await _open(tester, api, status: 'idle');
      expect(find.byTooltip('Stop'), findsNothing);
      app.live.send(const LiveEvent('session-activity', sessionId: 's'));
      await _settle(tester);
      await _settle(tester);
      expect(find.byTooltip('Stop'), findsOneWidget);
      expect(find.textContaining('Working on it', findRichText: true), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a reply started elsewhere later in the visit is picked up too', (tester) async {
      api.rows = [_user(1, 'Question')];
      final app = await _open(tester, api);
      expect(d.sent('attach'), hasLength(1));
      expect(find.byTooltip('Stop'), findsNothing);
      d.stream = [_says('From the browser', 'p9')];
      app.live.send(const LiveEvent('session-activity', sessionId: 's'));
      await _settle(tester);
      await _settle(tester);
      expect(find.byTooltip('Stop'), findsOneWidget);
      expect(find.textContaining('From the browser', findRichText: true), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
