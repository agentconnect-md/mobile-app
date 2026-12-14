import 'dart:async';
import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/legacy_task_calls.dart';
import 'package:agentconnect/core/webchat/task_call.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/coordinator_live_turn.dart';
import 'package:agentconnect/features/sessions/coordinator_actions.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/features/sessions/thread_widgets.dart';
import 'package:agentconnect/features/sessions/transcript.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _session = 'coordinator';
const _agent = 'agent';
const _id = 'call-1';
const _success = {'ok': true, 'taskId': 'internal-task-key'};
const _input = {
  'action': 'delegateTask',
  'messageId': 'msg-root',
  'title': 'Review the release',
  'message': 'Private background instructions',
};

String _body(
  String status, {
  Object? input = _input,
  Object? output = _success,
  String id = _id,
  bool cut = false,
}) => jsonEncode({
  'toolCallId': id,
  'status': status,
  'rawInput': input,
  'rawOutput': output,
  if (cut) 'truncated': true,
});

TranscriptItem _user(int seq, String id, {String? handed}) =>
    TranscriptItem(seq: seq, kind: ItemKind.user, postId: id, text: 'My exact prompt', handedTo: handed);

TranscriptItem _tool(int seq, String status, {String? sender = _agent, String? body, String? source}) =>
    TranscriptItem(
      seq: seq,
      kind: ItemKind.tool,
      sender: sender,
      text: 'sendMessage',
      toolCallId: _id,
      toolStatus: status,
      body: body ?? _body(status),
    )..source = source;

const _task = ThreadSummary(
  rootId: 'root',
  readable: true,
  replies: 1,
  lastReplyExcerpt: 'A result that belongs in the thread',
  task: ThreadTask(sessionId: 'child', title: 'Release review', state: 'open'),
);

CoordinatorActions _actions(
  List<TranscriptItem> items, {
  Map<String, ThreadSummary> threads = const {},
  List<AgentTask> tasks = const [],
  void Function(String)? openThread,
  void Function(AgentTask)? openTask,
}) => CoordinatorActions(
  sessionId: _session,
  agentId: _agent,
  threads: threads,
  items: items,
  tasks: tasks,
  openThread: openThread ?? (_) {},
  openTask: openTask ?? (_) {},
);

List<CoordinatorActionEntry> _cards(Iterable<Entry> entries) =>
    entries.whereType<CoordinatorActionEntry>().toList();

extension on CoordinatorActions {
  ({List<Entry> older, List<Entry> recent}) project(
    List<Entry> older,
    List<Entry> recent,
    Map<String, ({String? status, TaskCall? call})> evidence, {
    Map<Entry, LiveItem> liveSources = const {},
  }) {
    final place = projector(evidence, liveSources: liveSources);
    return (older: place(older), recent: place(recent));
  }
}

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _HistoryApi extends ApiClient {
  _HistoryApi() : super('https://example.test/v1', _Tokens());
  final requests = <String>[];

  static const root = {'seq': 1, 'kind': 'text', 'sender': 'me', 'postId': 'root', 'text': 'Original request'};
  static const summary = {
    'rootId': 'root',
    'replies': 1,
    'readable': true,
    'task': {'state': 'open', 'title': 'Release review', 'sessionId': 'child'},
  };

  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async {
    requests.add(path);
    return switch (path) {
      '/orgs/org/sessions/coordinator/messages' => {
        'messages': [
          root,
          {
            'seq': 2,
            'kind': 'text',
            'sender': 'me',
            'postId': 'next',
            'handedTo': 'root',
            'text': 'Follow-on request',
          },
          {
            'seq': 3,
            'kind': 'tool',
            'sender': _agent,
            'text': 'sendMessage(Private background instructions)',
            'toolCallId': 'mcp__agentconnect__sendMessage-1',
            'toolStatus': 'completed',
            'body': _body('completed', id: 'mcp__agentconnect__sendMessage-1'),
          },
          {
            'seq': 4,
            'kind': 'tool',
            'sender': _agent,
            'text': 'Read file',
            'toolCallId': 'read-file',
            'toolStatus': 'completed',
            'body': jsonEncode({'rawOutput': 'Ordinary tool output'}),
          },
        ],
        'threads': [summary],
      },
      '/orgs/org/sessions/coordinator/threads/root/messages' => {
        'summary': summary,
        'messages': [
          root,
          {'seq': 3, 'kind': 'text', 'sender': _agent, 'thread': 'root', 'text': 'Task work'},
        ],
      },
      _ => <String, Object?>{},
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
  }

  @override
  final _HistoryApi client;
}

void main() {
  test('exact tool aliases, qualified IDs and wrapped arguments identify creation', () {
    for (final title in [
      'sendMessage',
      'agentconnect: sendMessage',
      'agentconnect.sendMessage',
      'agentconnect/sendMessage',
      'agentconnect · sendMessage',
      'mcp__agentconnect__sendMessage',
      'mcp_agentconnect_sendMessage',
      'mcp.agentconnect.sendMessage',
      'sendMessage (agentconnect MCP Server)',
    ]) {
      final call = coordinatorTaskCall(
        title: title,
        id: _id,
        status: 'running',
        body: _body(
          'in_progress',
          input: {'server': 'agentconnect', 'tool': 'sendMessage', 'arguments': jsonEncode(_input)},
        ),
      );
      expect(call?.phase, TaskCallPhase.starting, reason: title);
      expect(call?.messageId, 'root');
      expect(call?.title, 'Review the release');
    }
    const qualified = 'runtime:mcp__agentconnect__sendMessage-42';
    final completed = coordinatorTaskCall(
      title: 'A runtime display string',
      id: qualified,
      status: 'completed',
      body: _body(
        'completed',
        id: qualified,
        output: {
          'content': [
            {'text': jsonEncode(_success)},
          ],
        },
      ),
    );
    expect(completed?.phase, TaskCallPhase.created);
  });

  test('a title, completed status, or matching-looking body alone cannot confirm creation', () {
    TaskCall? parse(String? body, {String title = 'sendMessage', String status = 'completed', bool cut = false}) =>
        coordinatorTaskCall(title: title, id: _id, status: status, body: body, truncated: cut);

    for (final title in [
      'other: sendMessage',
      'echo mcp.agentconnect.sendMessage',
      'sendMessage (other MCP Server)',
    ]) {
      expect(parse(_body('completed'), title: title), isNull);
    }
    for (final state in ['failed', 'cancelled', 'pending']) {
      expect(parse(_body(state), status: state), isNull);
    }
    for (final output in [
      null,
      {'ok': false, 'taskId': 't'},
      {'ok': true},
      {'ok': true, 'taskId': ''},
      {'ok': true, 'taskId': 123},
      {
        'isError': true,
        'content': [
          {'text': jsonEncode(_success)},
        ],
      },
    ]) {
      expect(parse(_body('completed', output: output)), isNull);
    }
    for (final input in [
      {..._input, 'messageId': 'root'},
      {..._input, 'messageId': 'msg-'},
      {..._input, 'action': 'messageTask'},
      {'server': 'impostor', 'tool': 'sendMessage', 'arguments': _input},
      {'server': 'agentconnect', 'tool': 'other', 'arguments': _input},
    ]) {
      expect(parse(_body('completed', input: input)), isNull);
    }
    expect(parse('{'), isNull);
    expect(parse(_body('completed', cut: true)), isNull);
    expect(parse(_body('completed'), cut: true), isNull);
    expect(parse(_body('completed', id: 'different')), isNull);
    expect(parse(_body('running')), isNull);
  });

  test('creation stays with its source across older history and late task details', () {
    final root = _user(1, 'root');
    final unrelated = _user(2, 'other');
    final running = _tool(3, 'in_progress');
    final created = _tool(3, 'completed');
    final opened = <String>[];

    List<Entry> project(TranscriptItem tool, {Map<String, ThreadSummary> threads = const {}}) {
      final config = _actions([root, unrelated, tool], threads: threads, openThread: opened.add);
      final out = config.project(
        threadedEntries([root], threads, opened.add),
        threadedEntries([unrelated, tool], threads, opened.add),
        const {},
      );
      expect(out.older.first, isA<UserEntry>());
      expect(out.older[1], isA<CoordinatorActionEntry>());
      expect(_cards(out.recent), isEmpty);
      expect(config.redactsTool(out.recent.whereType<ToolEntry>().single), isTrue);
      return out.older;
    }

    final start = _cards(project(running)).single.action;
    expect(start.kind, CoordinatorActionKind.starting);
    expect(start.onOpen, isNull);
    final confirmed = _cards(project(created)).single.action;
    expect(confirmed.kind, CoordinatorActionKind.created);
    expect(confirmed.onOpen, isNull, reason: 'The internal task key is not a session or thread ID');
    final linked = project(created, threads: {'root': _task});
    expect(_cards(linked).single.action.title, 'Release review');
    expect(linked.whereType<ThreadFooterEntry>().single.repliesOnly, isTrue);
    _cards(linked).single.action.onOpen!();
    expect(opened, ['root']);
  });

  test('known handoffs dedupe by source across pages, and ordinary threads keep their link', () {
    final root = _user(1, 'root');
    final hand1 = _user(2, 'first', handed: 'root');
    final hand2 = _user(3, 'second', handed: 'root');
    final ordinary = _user(4, 'ordinary', handed: 'ordinary-thread');
    final threads = {'root': _task, 'ordinary-thread': const ThreadSummary(rootId: 'ordinary-thread')};
    final opened = <String>[];
    final c = _actions([root, hand1, hand2, ordinary], threads: threads, openThread: opened.add);
    final out = c.project(
      threadedEntries([root, hand1], threads, opened.add),
      threadedEntries([hand1, hand2, ordinary], threads, opened.add),
      const {},
    );
    final entries = [...out.older, ...out.recent];
    expect(entries.whereType<UserEntry>().map((e) => e.postId), ['root', 'first', 'second', 'ordinary']);
    final cards = _cards(entries);
    expect(cards.map((e) => e.action.kind), [
      CoordinatorActionKind.created,
      CoordinatorActionKind.handed,
      CoordinatorActionKind.handed,
    ]);
    for (final card in cards) {
      card.action.onOpen!();
    }
    expect(opened, ['root', 'root', 'root']);
    expect(entries.whereType<HandedEntry>().single.sourceRoot, 'ordinary');
  });

  test('unreadable tasks only confirm the action and keep protected titles and links hidden', () {
    final user = _user(1, 'forward', handed: 'root');
    const hidden = ThreadSummary(
      rootId: 'root',
      readable: false,
      task: ThreadTask(state: 'failed', title: 'Secret'),
    );
    final config = _actions([user], threads: const {'root': hidden});
    final entries = config.project([], threadedEntries([user], config.threads, (_) {}), const {}).recent;
    final card = _cards(entries).single.action;
    expect(card.kind, CoordinatorActionKind.handed);
    expect(card.state?.state, 'failed');
    expect(card.title, isNull);
    expect(card.onOpen, isNull);
    expect(entries.whereType<HandedEntry>(), isEmpty);
  });

  test('flat history anchors only confirmed delegated tasks and keeps follow-up rows', () {
    final root = _user(1, 'root');
    const delegated = AgentTask(sessionId: 'task', openedForMessageId: 'root', title: 'Task', state: 'done');
    const reminder = AgentTask(
      kind: 'follow-up',
      sessionId: 'reminder',
      openedForMessageId: 'root',
      title: 'Reminder',
      state: 'open',
    );
    final opened = <AgentTask>[];
    final config = _actions([root], tasks: [reminder, delegated], openTask: opened.add);
    final entries = config.project([], [
      ...entriesFromTranscript([root]),
      const TaskEntry(reminder, null),
      const TaskEntry(delegated, null),
    ], const {}).recent;
    expect(entries.whereType<TaskEntry>().single.task, reminder);
    final card = _cards(entries).single.action;
    expect(card.title, 'Task');
    card.onOpen!();
    expect(opened, [delegated]);
  });

  test('foreign, failed and uncorrelated calls cannot make an action card', () {
    final root = _user(1, 'root');
    for (final tool in [
      _tool(2, 'completed', sender: 'another'),
      _tool(2, 'completed', source: 'another-session'),
      _tool(2, 'failed'),
      _tool(2, 'completed', body: _body('completed', input: {..._input, 'messageId': 'msg-unknown'})),
    ]) {
      final rows = [root, tool];
      expect(_cards(_actions(rows).project([], entriesFromTranscript(rows), const {}).recent), isEmpty);
    }
  });

  test('an acknowledged live root matches its card by post ID even with identical prompts', () {
    final sent = <Map<String, dynamic>>[];
    final chat = ChatController(
      client: ApiClient('https://example.test/v1', _Tokens()),
      orgId: 'org',
      agentId: _agent,
      sessionId: _session,
      conversationId: 'c',
    )..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));
    addTearDown(chat.dispose);
    chat.debugFrame('{"type":"ready","conversationId":"c"}');
    chat.send('My exact prompt');
    final turn = sent.last['turnId'];
    chat.debugFrame(
      jsonEncode({
        'type': 'ack',
        'ack': {'accepted': true, 'turnId': turn, 'postId': 'root'},
      }),
    );

    void tool(int index, String id, String session, {String? agent, String? thread}) {
      chat.debugFrame(
        jsonEncode({
          'type': 'output',
          'output': {
            'turnId': turn,
            'index': index,
            'agentId': ?agent,
            'thread': ?thread,
            'status': {'sessionId': session},
            'event': {'kind': 'tool_call', 'toolCallId': id, 'title': 'sendMessage', 'status': 'in_progress'},
          },
        }),
      );
    }

    tool(0, _id, _session);
    tool(1, 'wrong-session', 'child');
    tool(2, 'wrong-agent', _session, agent: 'another-agent');
    tool(3, 'thread-tool', _session, thread: 'task-root');
    final config = _actions([]);
    expect(config.liveTools(chat.items, activeTurnId: chat.activeTurnId).map((t) => t.id), [_id]);
    final saved = entriesFromTranscript([_user(1, 'other'), _user(2, 'root')]);
    final alongside = storedBesideCoordinatorTurn(saved, 0, chat.items);
    final live = entriesFromLive(chat.items, 'Me');
    final sources = {for (final (index, item) in chat.items.indexed) live[index]: item};
    final result = config
        .project(
          [],
          [...alongside, ...live],
          const {_id: (status: 'running', call: TaskCall('root', 'Release', TaskCallPhase.starting))},
          liveSources: sources,
        )
        .recent;
    expect(result.whereType<UserEntry>().map((e) => e.postId ?? sources[e]?.postId), ['other', 'root']);
    expect(result[2], isA<CoordinatorActionEntry>());
    expect(coordinatorTurnStored([saved.first], chat.items, waited: true), isFalse);
    expect(
      coordinatorTurnStored([const UserEntry('Rewritten prompt', 'Me', postId: 'root')], chat.items, waited: true),
      isTrue,
    );
    chat.debugFrame(
      jsonEncode({
        'type': 'done',
        'done': {'turnId': turn},
      }),
    );
    chat.send('Start another turn');
    expect(config.liveTools(chat.items, activeTurnId: chat.activeTurnId).single.status, isNull);
  });

  test('legacy late reads serialize per call status and keep success through reconnect and settlement', () async {
    final pending = <Completer<ToolBodyChunk>>[];
    final reads = <(String, int)>[];
    var changes = 0;
    final cache = LegacyTaskCalls(_session, (id, offset) {
      reads.add((id, offset));
      final reply = Completer<ToolBodyChunk>();
      pending.add(reply);
      return reply.future;
    }, () => changes++);
    addTearDown(cache.dispose);
    void observe(String? status, {bool ready = true, bool working = true}) => cache.observe(
      tools: [if (status != null) (id: _id, title: 'sendMessage', status: status)],
      working: working,
      ready: ready,
    );
    observe('in_progress');
    observe('running');
    expect(reads, [(_id, 0)]);
    observe('completed', working: false);
    pending.first.complete(ToolBodyChunk(_body('in_progress'), null));
    await Future<void>.delayed(Duration.zero);
    expect(reads, [(_id, 0), (_id, 0)]);
    expect(cache.evidence[_id]?.call, isNull);

    final complete = _body('completed');
    pending.last.complete(ToolBodyChunk(complete.substring(0, 10), 10, sessionId: _session, toolCallId: _id));
    await Future<void>.delayed(Duration.zero);
    expect(reads.last, (_id, 10));
    pending.last.complete(ToolBodyChunk(complete.substring(10), null, sessionId: _session, toolCallId: _id));
    await Future<void>.delayed(Duration.zero);
    expect(cache.evidence[_id]?.call?.phase, TaskCallPhase.created);
    observe(null, ready: false, working: false);
    observe('running');
    expect(cache.evidence[_id]?.call?.phase, TaskCallPhase.created);
    expect(reads.length, 3);
    expect(changes, 1);
  });

  test('unavailable or foreign body falls back safely and a disposed session discards late success', () async {
    final pending = <Completer<ToolBodyChunk>>[];
    final cache = LegacyTaskCalls(_session, (_, _) {
      final reply = Completer<ToolBodyChunk>();
      pending.add(reply);
      return reply.future;
    }, () => fail('A foreign or disposed result must not publish'));
    void observe(bool ready) => cache.observe(
      tools: const [(id: _id, title: 'sendMessage', status: 'completed')],
      working: false,
      ready: ready,
    );
    observe(true);
    pending.first.complete(ToolBodyChunk(_body('completed'), null, sessionId: 'foreign'));
    await Future<void>.delayed(Duration.zero);
    observe(true);
    expect(pending, hasLength(1));
    expect(cache.evidence[_id]?.call, isNull);
    observe(false);
    observe(true);
    expect(pending, hasLength(2));
    cache.dispose();
    pending.last.complete(ToolBodyChunk(_body('completed'), null, sessionId: _session));
    await Future<void>.delayed(Duration.zero);
    expect(cache.evidence[_id]?.call, isNull);
  });

  test(
    'the same card stays in place while completion details load, then disappears on a failed creation',
    () async {
      final pending = <Completer<ToolBodyChunk>>[];
      var changes = 0;
      final cache = LegacyTaskCalls(_session, (_, _) {
        final reply = Completer<ToolBodyChunk>();
        pending.add(reply);
        return reply.future;
      }, () => changes++);
      addTearDown(cache.dispose);
      void observe(String status) => cache.observe(
        tools: [(id: _id, title: 'sendMessage', status: status)],
        working: status == 'running',
        ready: true,
      );
      observe('running');
      pending.first.complete(ToolBodyChunk(_body('running'), null));
      await Future<void>.delayed(Duration.zero);
      expect(cache.evidence[_id]?.call?.phase, TaskCallPhase.starting);
      observe('completed');
      expect(cache.evidence[_id]?.call?.phase, TaskCallPhase.starting);
      pending.last.complete(ToolBodyChunk(_body('completed', output: {'ok': false}), null));
      await Future<void>.delayed(Duration.zero);
      expect(cache.evidence[_id]?.call, isNull);
      expect(changes, 2);
    },
  );

  test('a short completed history preview preserves a verified live creation', () {
    final rows = [
      _user(1, 'root'),
      TranscriptItem(
        seq: 2,
        kind: ItemKind.tool,
        sender: _agent,
        text: 'sendMessage',
        toolCallId: _id,
        toolStatus: 'completed',
        truncated: true,
      ),
    ];
    final result = _actions(rows).project([], entriesFromTranscript(rows), const {
      _id: (status: 'completed', call: TaskCall('root', 'Release', TaskCallPhase.created)),
    });
    expect(_cards(result.recent).single.action.kind, CoordinatorActionKind.created);
  });

  testWidgets('the Web coordinator page opens the receiving thread from its handoff card', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _HistoryApi();
    await tester.pumpWidget(
      AppScope(
        state: _App(api),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SessionScreen(
            conversation: Conversation(
              key: _session,
              platform: 'webchat',
              sessions: [
                SessionRow(
                  sessionId: _session,
                  agentId: _agent,
                  agentName: 'Agent',
                  platform: 'webchat',
                  coordinator: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Original request'), findsOneWidget);
    expect(find.text('Follow-on request'), findsOneWidget);
    expect(find.text('Started a new task'), findsOneWidget);
    await tester.tap(find.text('Ran 2 commands'));
    await tester.pumpAndSettle();
    expect(find.text('sendMessage'), findsOneWidget);
    expect(find.text('Ordinary tool output'), findsOneWidget);
    expect(find.textContaining('Private background instructions'), findsNothing);
    expect(find.textContaining('internal-task-key'), findsNothing);
    await tester.tap(find.text('Sent to task'));
    await tester.pumpAndSettle();
    expect(api.requests.where((p) => p.contains('/threads/')), [
      '/orgs/org/sessions/coordinator/threads/root/messages',
    ]);
    expect(find.text('Task work'), findsOneWidget);
  });

  for (final (platform, size, brightness) in [
    (TargetPlatform.iOS, const Size(375, 667), Brightness.light),
    (TargetPlatform.iOS, const Size(375, 667), Brightness.dark),
    (TargetPlatform.macOS, const Size(340, 520), Brightness.dark),
    (TargetPlatform.macOS, const Size(820, 630), Brightness.light),
  ]) {
    testWidgets('action card fits at ${size.width}pt on ${platform.name} in ${brightness.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.textScaleFactorTestValue = 2.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var opened = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: EntryView(
                agent: null,
                entry: CoordinatorActionEntry(
                  CoordinatorAction(
                    CoordinatorActionKind.handed,
                    title: 'A long task title for a release whose build has lots of requirements',
                    state: const ThreadTask(state: 'open'),
                    onOpen: () => opened = true,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Sent to task'), findsOneWidget);
        expect(find.text('Running'), findsOneWidget);
        expect(tester.getSize(find.byType(CoordinatorActionCard)).height, lessThan(size.height - 40));
        await tester.tap(find.text('Sent to task'));
        expect(opened, isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
