import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/frames.dart';
import 'package:agentconnect/core/webchat/task_reply.dart';
import 'package:agentconnect/features/artifacts/artifact_card.dart';
import 'package:agentconnect/features/chat/attachment_views.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/live_turn.dart';
import 'package:agentconnect/features/chat/message_markdown.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/features/sessions/task_results.dart';
import 'package:agentconnect/features/sessions/task_widgets.dart';
import 'package:agentconnect/features/sessions/thread_screen.dart';
import 'package:agentconnect/features/sessions/thread_widgets.dart';
import 'package:agentconnect/features/sessions/transcript.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show id;

const _facts = {
  'taskId': 'internal-key',
  'sessionId': 'task',
  'title': 'Original',
  'messageId': 'first',
  'inReplyTo': 'request',
};
const _summary = {
  'rootId': 'root',
  'replies': 1,
  'task': {'sessionId': 'task', 'title': 'Reviewed task', 'state': 'failed'},
};
const _image = {'name': 'preview.png', 'mimeType': 'image/png', 'data': '!'};
Map<String, Object> _row(int seq, {String message = 'first', String text = 'Same', bool internal = false}) => {
  'sender': 'agent',
  'seq': seq,
  'kind': 'text',
  'text': text,
  'postId': 'p',
  'thread': 'root',
  'eventTimeUs': seq * 1000,
  'body': jsonEncode({
    'taskReply': {..._facts, 'messageId': message},
    'threadPost': true,
    if (internal) 'sessionMessage': {'kind': 'report'},
  }),
};

String _post({
  String message = 'first',
  String session = 'task',
  String agent = 'agent',
  String conversation = 'room',
  int at = 3,
  bool internal = false,
}) => jsonEncode({
  'type': 'post',
  'post': {
    'postId': 'p',
    'conversationId': conversation,
    'at': at,
    'author': {'kind': 'agent', 'agentId': agent},
    'thread': 'root',
    'text': 'Same',
    'attachments': [_image],
    if (internal) 'sessionMessage': {'kind': 'report'},
    'taskReply': {..._facts, 'sessionId': session, 'messageId': message},
  },
});

CoordinatorResults _results() => CoordinatorResults(
  threads: [ThreadSummary.fromJson(_summary)],
  tasks: const [AgentTask(sessionId: 'other', title: 'Other', state: 'open')],
  openThread: (_) {},
  openTask: (_) {},
);

List<TranscriptItem> _items(List<Map<String, Object>> rows) =>
    buildTranscript(rows.map(ApiMessage.fromJson), {'agent'});

class _Api extends FakeArtifactApi {
  _Api({this.roots = true});
  final bool roots;
  bool fallback = false;
  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async {
    if (path == '/orgs/org/sessions/parent/messages') {
      if (!roots && query?['view'] == 'roots') {
        fallback = true;
        throw ApiException(409);
      }
      return {
        'messages': [_row(2, internal: true), _row(3, text: '**Published**')],
        if (roots) 'threads': [_summary],
      };
    }
    if (path == '/orgs/org/sessions/parent/threads/root/messages' || path == '/orgs/org/sessions/task/messages') {
      return {
        'messages': [
          {'sender': 'agent', 'seq': 1, 'text': 'Work'},
          _row(2),
        ],
        'summary': _summary,
      };
    }
    if (path.endsWith('/webchat/token')) throw ApiException(403);
    // The artifact fake matches routes independently of the query.
    return super.request(method, path, body: body);
  }
}

Widget _page(_Api api, SessionPanel? panel) {
  const screen = SessionScreen(
    conversation: Conversation(
      key: 'parent',
      platform: 'webchat',
      sessions: [
        SessionRow(
          sessionId: 'parent',
          agentId: 'agent',
          agentName: 'Agent',
          platform: 'webchat',
          coordinator: true,
          channelId: 'room',
        ),
      ],
    ),
  );
  return wrapArtifactApp(
    FakeArtifactApp(api),
    panel == null
        ? screen
        : SessionPanelScope(
            panel: panel,
            child: Row(
              children: [
                const Expanded(child: screen),
                Expanded(
                  child: Navigator(
                    key: panel.tasksKey,
                    onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const SizedBox()),
                  ),
                ),
              ],
            ),
          ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the same facts on agent posts and text rows, never user claims or malformed bodies', () {
    final post = decodeFrame(_post()) as PostFrame;
    expect(post.at, 3);
    expect(post.timeUs, 3000);
    expect(post.taskReply!.inReplyTo, 'request');
    expect(post.taskReply!.taskId, 'internal-key');
    expect(post.images.single.name, 'preview.png');
    final saved = _items([_row(3)]).single;
    expect(saved.timeUs, 3000);
    expect(saved.taskReply!.messageId, post.taskReply!.messageId);
    for (final key in ['taskId', 'messageId', 'inReplyTo']) {
      for (final value in [null, ' ', 1]) {
        final row = {
          ..._row(1),
          'body': jsonEncode({
            'taskReply': {..._facts, key: value},
          }),
        };
        expect(_items([row]).single.taskReply, isNull);
      }
    }
    expect(
      _items([
        {..._row(1), 'sender': 'u'},
      ]).single.taskReply,
      isNull,
    );
    expect(
      _items([
        {..._row(1), 'kind': 'tool'},
      ]).single.taskReply,
      isNull,
    );
    final legacy = _items([
      {..._row(1), 'body': '{"taskReply":'},
    ]);
    expect((entriesFromTranscript(legacy, results: _results()).single as AgentEntry).text, 'Same');
    expect((decodeFrame(_post().replaceFirst('"kind":"agent"', '"kind":"user"')) as PostFrame).taskReply, isNull);
    expect(entriesFromTranscript([saved]).whereType<AgentEntry>().single.result, isNull);
    expect(threadedEntries([saved], {}, (_) {}, slack: true).single, isA<InThreadEntry>());
  });

  test('history can lack a target, hidden tasks cannot be opened or named, live needs a known outward id', () {
    final unlinked = TaskReply.fromEnvelope({
      'taskReply': {..._facts, 'sessionId': ''},
    })!;
    expect(_results().knows(unlinked), isFalse);
    expect(_results().resolve(unlinked).title, 'Original');
    expect(_results().resolve(unlinked).onOpen, isNull);
    final reply = TaskReply.fromEnvelope({'taskReply': _facts})!;
    final hidden = CoordinatorResults(
      threads: [
        ThreadSummary.fromJson({..._summary, 'readable': false}),
      ],
      tasks: const [AgentTask(title: 'Secret', state: 'open', sessionId: 'task')],
      openThread: (_) {},
      openTask: (_) {},
    ).resolve(reply);
    expect(hidden.title, isNull);
    expect(hidden.onOpen, isNull);
    expect(hidden.readable, isFalse);
    final redacted = CoordinatorResults(
      threads: const [ThreadSummary(rootId: 'root', readable: false)],
      tasks: const [],
      openThread: (_) {},
      openTask: (_) {},
    ).resolve(reply, root: 'root');
    expect(redacted.title, isNull);
    expect(redacted.onOpen, isNull);
  });

  test('one card per result across pages, preserving identical texts, shared request and post ids', () {
    final rows = _items([_row(1, internal: true), _row(2), _row(3), _row(4, message: 'next')]);
    final seen = <String>{};
    final first = mergeTaskResults(threadedEntries(rows.take(2).toList(), {}, (_) {}, results: _results()), seen);
    final recent = mergeTaskResults(entriesFromTranscript(rows.skip(2).toList(), results: _results()), seen);
    expect(first, hasLength(1));
    expect(recent, hasLength(1));
    expect(seen, {'first', 'next'});
    final live = [LiveItem(LiveKind.agent, 'Same')];
    expect(storedBesideLive(recent, 2, live), recent);
    expect(liveTurnStored(recent, live, waited: true), isFalse);
    expect(liveTurnStored([...recent, const AgentEntry('Same')], live, waited: false), isTrue);
  });

  test('delivery keeps undated neighbors and places results before later work and the unread divider', () {
    final rows = _items([
      {'seq': 1, 'sender': 'u', 'text': 'First'},
      {..._row(2), 'eventTimeUs': 2000, 'ts': '2026-01-01T00:00:00Z'},
      {'seq': 3, 'sender': 'u', 'text': 'Next'},
      {'seq': 4, 'sender': 'agent', 'kind': 'tool', 'text': 'Work', 'ts': '1970-01-01T00:00:00.004Z'},
    ]);
    final entries = entriesFromTranscript(rows, results: _results());
    expect(entries[1].timeUs, 2000);
    expect(entries.last.timeUs, 4000);
    expect(mergeTaskResults(entries, {}), entries);
    const divider = NewDividerEntry(timeUs: 4000);
    expect(mergeTaskResults([entries.first, divider, entries.last, entries[1]], {}), [
      entries.first,
      entries[1],
      divider,
      entries.last,
    ]);
  });

  test('thread and task continuations keep ordinary work without the published copy', () {
    for (final any in [true, false]) {
      final chat = ChatController(
        client: _Api(),
        orgId: 'org',
        agentId: 'agent',
        thread: 'root',
        anyThread: any,
        hideTaskPosts: true,
      )..debugConnect((_) {});
      addTearDown(chat.dispose);
      chat.debugFrame(_post());
      expect(chat.items, isEmpty);
      chat.debugFrame(_post().replaceFirst('taskReply', 'unrelated'));
      expect(chat.items.single.text, 'Same');
    }
  });

  testWidgets('live delivery survives newer inputs, replay, refresh and a switch of session', (tester) async {
    final app = FakeArtifactApp(_Api());
    Future<void> render(List<Entry> header, {String session = 'parent'}) async {
      await tester.pumpWidget(
        wrapArtifactApp(
          app,
          Scaffold(
            body: ChatView(
              key: ValueKey(session),
              agentId: 'agent',
              agentName: 'Agent',
              agent: null,
              sessionId: session,
              conversationId: 'room',
              results: _results(),
              header: header,
              attachOnOpen: true,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    const first = UserEntry('First', 'Me', timeUs: 1000);
    const next = UserEntry('Next', 'Me', timeUs: 5000);
    await render([first]);
    final chat = tester.widget<EntryView>(find.byType(EntryView).first).chat!;
    chat.debugConnect((_) {});
    chat.debugFrame(_post(session: 'unknown', message: 'unknown'));
    chat.debugFrame(_post(agent: 'peer', message: 'peer'));
    chat.debugFrame(_post(conversation: 'elsewhere', message: 'wrong-room'));
    chat.debugFrame(_post(internal: true, message: 'report'));
    chat.debugFrame(_post(session: 'other', message: 'second', at: 4));
    chat.debugFrame(_post());
    chat.debugConnect((_) {});
    chat.debugFrame(_post());
    expect(chat.items, isEmpty);
    await render([first, next]);
    expect(find.byType(TaskResultCard), findsNWidgets(2));
    expect(find.byType(ImageCard), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('Reviewed task')).dy, lessThan(tester.getTopLeft(find.text('Other')).dy));
    expect(tester.getTopLeft(find.text('Other')).dy, lessThan(tester.getTopLeft(find.text('Next')).dy));
    final saved = entriesFromTranscript(_items([_row(3, text: 'Saved')]), results: _results());
    await render([first, ...saved, next]);
    chat.debugFrame(_post());
    await tester.pump();
    expect(find.byType(TaskResultCard), findsNWidgets(2));
    expect(find.byType(ImageCard), findsOneWidget);
    expect(tester.widgetList<MessageMarkdown>(find.byType(MessageMarkdown)).map((w) => w.text), ['First', 'Saved', 'Same', 'Next']);
    await render([first], session: 'elsewhere');
    expect(find.byType(TaskResultCard), findsNothing);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    for (final roots in [true, false]) {
      testWidgets('$platform opens the ${roots ? "root" : "409 fallback task"} without a duplicate', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          final panel = platform == TargetPlatform.macOS ? SessionPanel() : null;
          if (panel != null) addTearDown(panel.dispose);
          final api = _Api(roots: roots);
          await tester.pumpWidget(_page(api, panel));
          await tester.pumpAndSettle();
          expect(api.fallback, !roots);
          expect(find.byType(TaskResultCard), findsOneWidget);
          final title = find.text(roots ? 'Reviewed task' : 'Original');
          expect(tester.getTopLeft(find.byType(MessageMarkdown)).dy, lessThan(tester.getTopLeft(title).dy));
          await tester.tap(title);
          await tester.pumpAndSettle();
          if (panel != null) expect(panel.tasksKey.currentState!.canPop(), isTrue);
          if (roots) {
            expect(tester.widget<ThreadScreen>(find.byType(ThreadScreen)).rootId, 'root');
          } else {
            expect(tester.widget<TaskThread>(find.byType(TaskThread)).task.sessionId, 'task');
          }
          final work = find.descendant(
            of: find.byType(roots ? ThreadScreen : TaskThread),
            matching: find.byType(MessageMarkdown),
          );
          expect(tester.widget<MessageMarkdown>(work).text, 'Work');
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  testWidgets('375 pt and large type retain Markdown, files and an artifact in both themes', (tester) async {
    final app = FakeArtifactApp(_Api());
    final entries = entriesFromTranscript(
      _items([_row(3, text: '**Published**\n[artifact: $id r3 "Preview"]\n[attached: notes.pdf (application/pdf)]')]),
      results: _results(),
    );
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            theme: buildTheme(brightness),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(size: const Size(375, 812), textScaler: TextScaler.linear(2)),
                child: SizedBox(
                  width: 343,
                  child: SingleChildScrollView(
                    child: EntryView(entry: entries.single, agent: null, sessionId: 'parent'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TaskResultCard), findsOneWidget);
      expect(tester.widget<MessageMarkdown>(find.byType(MessageMarkdown)).text, '**Published**');
      expect(find.byType(FileCard), findsOneWidget);
      expect(find.byType(ArtifactCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
