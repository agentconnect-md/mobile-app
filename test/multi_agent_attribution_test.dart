import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/run_settings.dart';
import 'package:agentconnect/features/sessions/thread_widgets.dart';
import 'package:agentconnect/features/sessions/transcript.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';
const _agents = {_a: Agent(id: _a, name: 'agent-a', displayName: 'Agent A'), _b: Agent(id: _b, name: 'agent-b')};

Widget _host(Widget child) => AppScope(
      state: AppState(secrets: MemoryStore()),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  test("a transcript row's sender is its author", () {
    // Rows as a member session's transcript returns them on a test deployment: every agent's reply, by agent id.
    final items = buildTranscript([
      ApiMessage.fromJson({'seq': 1, 'kind': 'text', 'sender': 'user-1', 'senderName': 'Ann', 'text': 'hi all'}),
      ApiMessage.fromJson({'seq': 2, 'kind': 'text', 'sender': _a, 'text': 'I am A'}),
      ApiMessage.fromJson({'seq': 3, 'kind': 'text', 'sender': _b, 'text': 'I am B'}),
    ], {_a, _b});
    final entries = entriesFromTranscript(items);
    expect(entries[1], isA<AgentEntry>().having((e) => e.agentId, 'agentId', _a));
    expect(entries[2], isA<AgentEntry>().having((e) => e.agentId, 'agentId', _b));
    // A webchat conversation is read in the roots view, which builds its rows itself.
    final roots = threadedEntries(items, const {}, (_) {});
    expect(roots.whereType<AgentEntry>().map((e) => e.agentId), [_a, _b]);
  });

  test("live rows of two agents written side by side stay together, in the order agents first wrote", () {
    LiveItem it(LiveKind k, String t, String? a) => LiveItem(k, t, agentId: a);
    final items = [
      it(LiveKind.user, 'hello', null),
      it(LiveKind.notice, 'B starting', _b),
      it(LiveKind.agent, 'A1', _a),
      it(LiveKind.tool, 'B tool', _b),
      it(LiveKind.agent, 'A2', _a),
      it(LiveKind.agent, 'B1', _b),
      it(LiveKind.user, 'next', null),
      it(LiveKind.agent, 'A3', _a),
    ];
    expect(groupLiveByAgent(items).map((i) => i.text),
        ['hello', 'B starting', 'B tool', 'B1', 'A1', 'A2', 'next', 'A3']);
    final entries = entriesFromLive(items, 'me', byAgent: true);
    expect(entries.whereType<AgentEntry>().map((e) => e.agentId), [_b, _a, _a, _a]);
  });

  test("two agents' commands aren't grouped together", () {
    final grouped = groupTools(const [
      ToolEntry(title: 'a1', agentId: _a),
      ToolEntry(title: 'a2', agentId: _a),
      ToolEntry(title: 'b1', agentId: _b),
    ]);
    expect(grouped.length, 2);
  });

  testWidgets("each message shows its own agent; a run of one agent's shows it once", (tester) async {
    await tester.pumpWidget(_host(Column(children: [
      EntryView(entry: const AgentEntry('first', agentId: _a), agent: null, agentOf: (id) => _agents[id]),
      EntryView(
          entry: const AgentEntry('second', agentId: _a),
          agent: null,
          agentOf: (id) => _agents[id],
          showAuthor: false),
      EntryView(entry: const AgentEntry('third', agentId: _b), agent: null, agentOf: (id) => _agents[id]),
      EntryView(entry: const AgentEntry('fourth', agentId: 'ffffffff-unknown'), agent: null, agentOf: (id) => _agents[id]),
    ])));
    expect(find.text('Agent A'), findsOneWidget);
    expect(find.text('agent-b'), findsOneWidget);
    expect(find.text('ffffffff'), findsOneWidget, reason: 'an agent the org list lacks shows its short id');
  });

  testWidgets('without agentOf every message keeps the chat agent', (tester) async {
    await tester.pumpWidget(_host(Column(children: [
      EntryView(entry: const AgentEntry('one', agentId: _b), agent: _agents[_a]),
    ])));
    expect(find.text('Agent A'), findsOneWidget);
  });

  testWidgets('a multi-agent room shows how many agents in place of run settings', (tester) async {
    var opened = 0;
    Widget view(List<String> roster) => AppScope(
          state: AppState(secrets: MemoryStore()),
          child: MaterialApp(
            theme: buildTheme(Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ChatView(
                key: ValueKey(roster.length),
                agent: _agents[_a],
                agentId: _a,
                agentName: 'Agent A',
                runDefaults: const RunDefaults(model: 'model-x'),
                roster: roster,
                onRoster: () => opened++,
              ),
            ),
          ),
        );
    await tester.pumpWidget(view(const [_a, _b]));
    expect(find.byType(RunChips), findsNothing);
    expect(find.text('Message 2 agents…'), findsOneWidget);
    await tester.tap(find.text('2 agents'));
    expect(opened, 1);

    await tester.pumpWidget(view(const [_a]));
    expect(find.byType(RunChips), findsOneWidget);
    expect(find.text('1 agent'), findsNothing);
  });

  test("this device's own notes keep their place between agents' runs", () {
    LiveItem it(LiveKind k, String t, String? a) => LiveItem(k, t, agentId: a);
    final items = [
      it(LiveKind.user, 'hello', null),
      it(LiveKind.agent, 'A1', _a),
      it(LiveKind.agent, 'B1', _b),
      it(LiveKind.notice, 'Added C', null),
      it(LiveKind.agent, 'B2', _b),
      it(LiveKind.agent, 'A2', _a),
    ];
    expect(groupLiveByAgent(items).map((i) => i.text), ['hello', 'A1', 'B1', 'Added C', 'B2', 'A2']);
  });
}
