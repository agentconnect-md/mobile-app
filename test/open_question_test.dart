// A question that waits for its answer can be answered in the app, however the app came to show it: from the live
// stream or from its saved transcript row.
//
// [_card] is real server output: claude-agent-acp 0.110.0 `askUserQuestionsToCreateRequest` (two questions), then the
// daemon's `elicitForm(…, WEBCHAT_ELICIT_SURFACE)` and `elicitRowBody(elicitCardPayload(…))` at agentconnect 463da58c1.
// [_Api] takes an answer as the daemon does (`handleElicitChoice`): only on the conversation the question was asked in,
// and says nothing about any other.

import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/elicit_card.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/features/sessions/task_widgets.dart';
import 'package:agentconnect/features/sessions/thread_screen.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';

const _text = 'Please answer the following questions.';
const _card =
    '{"requestId":"00000000-0000-4000-8000-000000000001","message":"Please answer the following questions.","options":[],"fields":[{"propName":"question_0","label":"Environment","kind":"enum","description":"Which environment should I deploy to?","options":[{"value":"Staging","label":"Staging"},{"value":"Production","label":"Production"}]},{"propName":"question_0_custom","label":"Other","kind":"text","description":"Type your own answer, or add a note to the option you chose above (optional).","customAnswerFor":"question_0","options":[],"text":{"maxLength":4096}},{"propName":"question_1","label":"Checks","kind":"multi-enum","description":"Which checks should run first?","options":[{"value":"Lint","label":"Lint"},{"value":"Unit tests","label":"Unit tests"}],"multi":{}},{"propName":"question_1_custom","label":"Other","kind":"text","description":"Type your own answer to add to your selection above (optional).","customAnswerFor":"question_1","options":[],"text":{"maxLength":4096}}]}';
const _turn = '77777777-7777-4777-8777-777777777777';

const _user = {'seq': 1, 'sender': 'u', 'kind': 'text', 'text': 'Deploy it'};
const _said = {'seq': 2, 'sender': 'agent', 'kind': 'text', 'text': 'Looking at the release'};

/// The `elicit` row while the question waits: no `outcome` (daemon `writeElicitRow`).
const _open = {'seq': 3, 'sender': 'agent', 'kind': 'elicit', 'text': _text, 'body': _card};

Map<String, Object> _settled(String outcome, [String? label]) => {
      ..._open,
      'body': jsonEncode({...jsonDecode(_card) as Map<String, dynamic>, 'outcome': outcome, 'answerLabel': ?label}),
    };

class _Api extends FakeArtifactApi {
  _Api() {
    ChatController.debugSocket = (chat, grant) => _connect(chat, sent, onSent: (f) => _receive(grant.conversationId, f));
    addTearDown(() => ChatController.debugSocket = null);
  }

  List<Map<String, Object>> rows = const [_user, _said, _open];

  /// The conversation the question was asked in: an answer on any other is ignored.
  String askedIn = 'c';

  /// What the session's detail says; null fails the read.
  Map<String, Object?>? detail = {'platform': 'webchat', 'status': 'prompting', 'activityState': 'idle'};

  /// Conversations the person may not write in.
  Set<String> refused = {};

  /// Answers in the order they arrived: the conversation and the value.
  final sent = <Map<String, dynamic>>[];
  final answers = <List<Object?>>[];

  void _receive(String conversation, Map<String, dynamic> frame) {
    if (frame['type'] != 'elicitation_choice') return;
    expect(frame['requestId'], '00000000-0000-4000-8000-000000000001');
    expect(frame['agentId'], 'agent');
    answers.add([conversation, frame['value']]);
    if (conversation == askedIn && rows.last == _open) rows = [_user, _said, _settled('accepted', 'Staging')];
  }

  Object _grant(String conversation) {
    if (refused.contains(conversation)) throw ApiException(403);
    return {'token': 't', 'relayUrl': 'https://relay.example.test', 'conversationId': conversation};
  }

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/orgs/org/sessions/s/messages' || path == '/orgs/org/sessions/task/messages') {
      return {'messages': rows};
    }
    if (path == '/orgs/org/sessions/s/threads/root/messages') {
      return {'messages': rows, 'summary': _thread};
    }
    if (path == '/orgs/org/sessions/s' || path == '/orgs/org/sessions/task') {
      final task = path.endsWith('task');
      final d = detail;
      if (d == null) throw ApiException(500);
      return {
        'sessionId': task ? 'task' : 's',
        'agentId': 'agent',
        'sessionKey': {'platform': d['platform'], 'channel': 'c', 'thread': task ? 'subsession:1' : null},
        ...d,
        if (task) 'subsession': true,
      };
    }
    if (path == '/orgs/org/webchat/conversations/token') return _grant((body! as Map)['conversationId'] as String);
    if (path == '/orgs/org/sessions/task/webchat/token') return _grant('continuation');
    if (path == '/orgs/org/sessions/s/webchat/token') return _grant('continuation');
    if (path.endsWith('/token')) throw ApiException(403);
    return super.request(method, path, query: query, body: body);
  }
}

const _thread = {
  'rootId': 'root',
  'replies': 1,
  'running': true,
  'task': {'sessionId': 'task', 'title': 'Deploy', 'state': 'open'},
};

SessionRow _row({String? status, String? activity, bool coordinator = false}) => SessionRow(
    sessionId: 's',
    agentId: 'agent',
    agentName: 'Agent',
    platform: 'webchat',
    channelId: 'c',
    status: status,
    activityState: activity,
    coordinator: coordinator,
    lastActivityAt: DateTime.now().subtract(const Duration(minutes: 10)));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _openSession(WidgetTester tester, _Api api, SessionRow row) async {
  _tall(tester);
  await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(api),
      SessionScreen(conversation: Conversation(key: 's', platform: 'webchat', sessions: [row]))));
  await _settle(tester);
}

/// Picks Staging and sends the form.
Future<void> _answer(WidgetTester tester) async {
  await tester.tap(find.text('Staging'));
  await tester.pump();
  await tester.tap(find.text('Submit answers'));
  await tester.pump();
  await tester.pump();
}

const _staging = {'question_0': 'Staging'};

/// Long enough for the answer to be confirmed on every connection it is tried on.
Future<void> _confirm(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void _expectReadOnly(String state) {
  expect(find.text('Which environment should I deploy to?'), findsOneWidget);
  expect(find.text('Staging'), findsOneWidget);
  expect(find.text('Unit tests'), findsOneWidget);
  expect(find.text(state), findsOneWidget);
  expect(find.text('Submit answers'), findsNothing);
  expect(find.text('Dismiss'), findsNothing);
}

ChatController? _chatOf(WidgetTester tester) => tester.widget<EntryView>(find.byType(EntryView).first).chat;

/// The relay's frames on a fresh connection of [chat]; what the app writes goes to [sent].
void _connect(ChatController chat, List<Map<String, dynamic>> sent, {void Function(Map<String, dynamic>)? onSent}) {
  chat.debugConnect((s) {
    final frame = jsonDecode(s) as Map<String, dynamic>;
    sent.add(frame);
    onSent?.call(frame);
  });
  chat.debugFrame(jsonEncode({
    'type': 'ready',
    'conversationId': 'c',
    'participants': [
      {'agentId': 'agent', 'name': 'Agent'}
    ],
    'features': ['webchat-thread-scope-v1'],
  }));
}

void _ack(ChatController chat, String type, {String? reason, int? generation}) => chat.debugFrame(jsonEncode({
      'type': type,
      'ack': {
        'accepted': reason == null,
        'turnId': _turn,
        'agentId': 'agent',
        'reason': ?reason,
        'generation': ?generation,
      }
    }));

void _output(ChatController chat, int index, Map<String, Object?> event) => chat.debugFrame(jsonEncode({
      'type': 'output',
      'output': {'conversationId': 'c', 'turnId': _turn, 'agentId': 'agent', 'index': index, 'event': event}
    }));

void _expectAnswerable() {
  expect(find.byType(ElicitCardView), findsOneWidget);
  expect(find.text(_text), findsOneWidget);
  expect(find.text('Not answered'), findsNothing, reason: 'the question still waits');
  expect(find.text('Which environment should I deploy to?'), findsOneWidget);
  expect(find.text('Staging'), findsOneWidget);
  expect(find.text('Unit tests'), findsOneWidget);
  expect(find.text('Submit answers'), findsOneWidget);
}

/// Opens the conversation mid-turn and lets the daemon replay the turn: the card is live.
Future<ChatController> _attached(WidgetTester tester, _Api api) async {
  api.rows = const [_user];
  await _openSession(tester, api, _row(status: 'prompting', activity: 'idle'));
  final chat = _chatOf(tester)!;
  expect(api.sent.single['type'], 'attach');
  _ack(chat, 'attached', generation: 0);
  expect(api.sent.last['type'], 'resume');
  _ack(chat, 'resumed');
  _output(chat, 0, {'kind': 'message', 'text': 'Looking at the release'});
  _output(chat, 1, {'kind': 'elicitation', ...jsonDecode(_card) as Map<String, dynamic>});
  await _settle(tester);
  api.rows = const [_user, _said, _open];
  return chat;
}

Future<void> _openThread(WidgetTester tester, _Api api) async {
  _tall(tester);
  await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(api),
      ThreadScreen(
          session: _row(status: 'prompting', coordinator: true),
          rootId: 'root',
          agentIds: const {'agent'},
          summary: ThreadSummary.fromJson(_thread))));
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('an open question can be answered', () {
    testWidgets('when the daemon replays its turn from the start', (tester) async {
      final api = _Api();
      await _attached(tester, api);
      _expectAnswerable();
    });

    testWidgets('when its turn is too long to replay (`stream_gap`)', (tester) async {
      final api = _Api();
      await _openSession(tester, api, _row(status: 'prompting', activity: 'idle'));
      final chat = _chatOf(tester)!;
      // Daemon `probeWebchatStream` once more than 256 events (or 1 MiB) were streamed.
      _ack(chat, 'attached', reason: 'stream_gap');
      await _settle(tester);
      _expectAnswerable();
      await _answer(tester);
      expect(api.answers, [['c', _staging]]);
      await _confirm(tester);
      expect(find.text('Staging'), findsOneWidget);
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets('when the list the conversation opened from predates the turn', (tester) async {
      final api = _Api();
      await _openSession(tester, api, _row(status: 'idle', activity: 'idle'));
      expect(_chatOf(tester), isNull, reason: 'nothing connects before the answer');
      _expectAnswerable();
      await _answer(tester);
      expect(api.answers, [['c', _staging]]);
      await _confirm(tester);
      expect(find.text('Submit answers'), findsNothing);
      expect(find.textContaining("hasn't taken"), findsNothing);
      expect(api.answers.length, 1);
    });

    testWidgets("in a coordinator task's thread, on the coordinator's conversation", (tester) async {
      final api = _Api();
      await _openThread(tester, api);
      _expectAnswerable();
      await _answer(tester);
      await _confirm(tester);
      expect(api.answers, [['c', _staging]], reason: "the task's own continuation is not opened");
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets("in a task's thread whose details can't be read", (tester) async {
      final api = _Api()..detail = null;
      await _openThread(tester, api);
      await _answer(tester);
      await _confirm(tester);
      expect(api.answers, [['c', _staging]]);
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets("in a task's thread after a reply in the app started the turn", (tester) async {
      final api = _Api()..askedIn = 'continuation';
      await _openThread(tester, api);
      _expectAnswerable();
      await _answer(tester);
      expect(find.text('Sent. Waiting for the agent…'), findsOneWidget);
      await _confirm(tester);
      expect(api.answers, [['c', _staging], ['continuation', _staging]]);
      expect(find.text('Submit answers'), findsNothing);
      expect(find.textContaining("hasn't taken"), findsNothing);
    });

    testWidgets("in a task's sheet", (tester) async {
      final api = _Api();
      _tall(tester);
      await tester.pumpWidget(wrapArtifactApp(
          FakeArtifactApp(api),
          Material(
              child: TaskThread(
                  task: AgentTask.fromJson(const {'sessionId': 'task', 'title': 'Deploy'}),
                  agent: null,
                  agentId: 'agent',
                  agentName: 'Agent'))));
      await _settle(tester);
      _expectAnswerable();
      await _answer(tester);
      await _confirm(tester);
      expect(api.answers, [['c', _staging]]);
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets("in a task opened from the workspace's list, whose details can't be read", (tester) async {
      final api = _Api()..detail = null;
      _tall(tester);
      await tester.pumpWidget(wrapArtifactApp(
          FakeArtifactApp(api),
          Scaffold(
              body: WorkspaceTasks(
                  ws: const WorkspaceRef(agentId: 'agent', agentName: 'Agent', sessionId: 's', conversationId: 'c'),
                  tasks: [AgentTask.fromJson(const {'sessionId': 'task', 'title': 'Deploy'})]))));
      await _settle(tester);
      await tester.tap(find.text('Deploy'));
      await _settle(tester);
      await _settle(tester);
      await _answer(tester);
      await _confirm(tester);
      expect(api.answers, [['c', _staging]]);
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets('when its live card is lost to another device, keeping what was entered', (tester) async {
      final api = _Api();
      final chat = await _attached(tester, api);
      _expectAnswerable();
      await tester.tap(find.text('Production'));
      await tester.pump();
      // Back in front after a minute; the web console resumed the same stream meanwhile, at a higher generation.
      final sent = <Map<String, dynamic>>[];
      chat.debugReopen = () async => _connect(chat, sent);
      chat.foreground(const Duration(minutes: 1));
      await tester.pump();
      expect(sent.single['type'], 'resume');
      _ack(chat, 'resumed', reason: 'stream_stale');
      await _settle(tester);
      await tester.pump(const Duration(seconds: 4));
      await _settle(tester);
      _expectAnswerable();
      expect(find.text('1/2 answered'), findsOneWidget);
      await tester.tap(find.text('Submit answers'));
      await tester.pump();
      expect(sent.last['value'], {'question_0': 'Production'});
      await _confirm(tester);
    });

    testWidgets('while a later live turn is on screen', (tester) async {
      final api = _Api()..rows = const [_user];
      await _openSession(tester, api, _row(status: 'prompting', activity: 'idle'));
      final chat = _chatOf(tester)!;
      _ack(chat, 'attached', reason: 'stream_gap');
      chat.send('And hurry');
      _output(chat, 0, {'kind': 'message', 'text': 'On it'});
      await _settle(tester);
      api.rows = const [_user, _said, _open];
      tester.widget<ChatView>(find.byType(ChatView)).onTurnDone!();
      await _settle(tester);
      expect(find.text('On it'), findsOneWidget);
      _expectAnswerable();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets("when the session's state can't be read", (tester) async {
      await _openSession(tester, _Api()..detail = null, _row(status: 'idle', activity: 'idle'));
      _expectAnswerable();
    });
  });

  group('an answer', () {
    testWidgets('the daemon ignored never looks accepted', (tester) async {
      final api = _Api()..askedIn = 'elsewhere';
      await _openThread(tester, api);
      await _answer(tester);
      await _confirm(tester);
      expect(api.answers.length, 2);
      _expectAnswerable();
      expect(find.textContaining("The agent hasn't taken your answer"), findsOneWidget);
    });

    testWidgets('is not sent without a connection, and the card says so', (tester) async {
      final api = _Api();
      await _openSession(tester, api, _row(status: 'idle', activity: 'idle'));
      ChatController.debugSocket = (chat, _) => throw const FormatException('no network');
      await _answer(tester);
      await _settle(tester);
      expect(api.answers, isEmpty);
      _expectAnswerable();
      expect(find.textContaining('nothing was sent'), findsOneWidget);
      expect(find.text('1/2 answered'), findsOneWidget, reason: 'what was entered stays');
    });

    testWidgets("from someone who can't write here leaves the question to read", (tester) async {
      final api = _Api()..refused = {'c'};
      await _openSession(tester, api, _row(status: 'idle', activity: 'idle'));
      await _answer(tester);
      await _settle(tester);
      _expectReadOnly('Waiting for an answer from someone who can write in this conversation.');
    });

    testWidgets('given elsewhere settles the saved card', (tester) async {
      final api = _Api();
      await _openSession(tester, api, _row(status: 'prompting', activity: 'idle'));
      _ack(_chatOf(tester)!, 'attached', reason: 'stream_gap');
      await _settle(tester);
      _expectAnswerable();
      api.rows = [_user, _said, _settled('accepted', 'Production')];
      tester.widget<ChatView>(find.byType(ChatView)).onTurnDone!();
      await _settle(tester);
      expect(find.text('Production'), findsOneWidget);
      expect(find.text('Submit answers'), findsNothing);
    });

    testWidgets("given elsewhere settles a live card its stream didn't tell", (tester) async {
      final api = _Api();
      await _attached(tester, api);
      _expectAnswerable();
      api.rows = [_user, _said, _settled('dismissed')];
      tester.widget<ChatView>(find.byType(ChatView)).onTurnDone!();
      await _settle(tester);
      _expectReadOnly('Dismissed');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('can be sent again without harm', (tester) async {
      final api = _Api();
      await _openSession(tester, api, _row(status: 'idle', activity: 'idle'));
      await _answer(tester);
      await tester.tap(find.text('Answer again'));
      await tester.pump();
      await _answer(tester);
      expect(api.answers.length, 2);
      await _confirm(tester);
      expect(find.text('Submit answers'), findsNothing);
      expect(find.text('Staging'), findsOneWidget);
    });
  });

  group("a question that can't be answered here shows what was asked", () {
    testWidgets('once its session is no longer running', (tester) async {
      await _openSession(tester, _Api()..detail = {'platform': 'webchat', 'status': 'idle', 'activityState': 'idle'},
          _row(status: 'prompting', activity: 'idle'));
      _ack(_chatOf(tester)!, 'attached', reason: 'stream_not_found');
      await _settle(tester);
      _expectReadOnly('Not answered. The agent is no longer waiting for an answer.');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('and says it is answered in Slack when it was asked there', (tester) async {
      final api = _Api()..detail = {'platform': 'slack', 'status': 'prompting', 'activityState': 'idle'};
      await _openSession(tester, api, _row(status: 'prompting', activity: 'idle'));
      _expectReadOnly('Waiting for an answer in Slack. It can only be answered there.');
    });

    testWidgets('when it was cancelled', (tester) async {
      await _openSession(tester, _Api()..rows = [_user, _said, _settled('cancelled')], _row(status: 'idle'));
      _expectReadOnly('Cancelled');
    });
  });
}
