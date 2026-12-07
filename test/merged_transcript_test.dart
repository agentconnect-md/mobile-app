import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:agentconnect/features/sessions/merged_transcript.dart';
import 'package:agentconnect/features/sessions/transcript.dart';
import 'package:agentconnect/features/sessions/transcript_pager.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';
const _me = 'user-1';

/// A row as `GET /sessions/:id/messages` returns it; [t] is the event time in seconds.
ApiMessage _m(int seq, String kind, String sender, String text, int t, {String? post, String? tool}) =>
    ApiMessage.fromJson({
      'seq': seq,
      'kind': kind,
      'sender': sender,
      'text': text,
      'eventTimeUs': t * 1000000,
      'postId': ?post,
      'toolCallId': ?tool,
    });

List<TranscriptItem> _rows(List<ApiMessage> m) => buildTranscript(m, {_a, _b});

SessionRow _row(String sid, String agent) => SessionRow.fromJson({
      'sessionId': sid,
      'agentId': agent,
      'agentName': agent == _a ? 'Agent A' : 'Agent B',
      'sessionKey': {'platform': 'webchat', 'channel': 'c', 'thread': 'webchat:c'},
    });

void main() {
  group('merging member transcripts', () {
    // A's daemon and B's daemon number rows on their own: seqs don't compare across members, times do.
    final aRows = [
      _m(10, 'text', _me, 'hello both', 100, post: 'p1'),
      _m(11, 'tool', _a, 'ls', 101, tool: 't1'),
      _m(12, 'text', _a, 'A here', 102, post: 'p2'),
      _m(13, 'text', _b, 'B here (context copy)', 104, post: 'p3'),
    ];
    final bRows = [
      _m(500, 'text', _me, 'hello both', 100, post: 'p1'),
      _m(501, 'text', _a, 'A here (context copy)', 102, post: 'p2'),
      _m(502, 'reasoning', _b, 'thinking about it', 103),
      _m(503, 'text', _b, 'B here', 104, post: 'p3'),
    ];

    test("each message shows once, the author's own copy, with every agent's work in time order", () {
      final merged = mergeTranscripts([
        (sessionId: 's-a', agentId: _a, items: _rows(aRows)),
        (sessionId: 's-b', agentId: _b, items: _rows(bRows)),
      ]);
      expect(merged.map((i) => (i.text, i.source)), [
        ('hello both', 's-a'),
        ('ls', 's-a'),
        ('A here', 's-a'),
        ('thinking about it', 's-b'),
        ('B here', 's-b'),
      ]);
    });

    test('the result is the same whichever member is read first', () {
      final one = mergeTranscripts([
        (sessionId: 's-a', agentId: _a, items: _rows(aRows)),
        (sessionId: 's-b', agentId: _b, items: _rows(bRows)),
      ]).map((i) => i.text);
      final two = mergeTranscripts([
        (sessionId: 's-b', agentId: _b, items: _rows(bRows)),
        (sessionId: 's-a', agentId: _a, items: _rows(aRows)),
      ]).map((i) => i.text);
      expect(two, one);
    });

    test('members on one daemon read the same stored rows: each shows once', () {
      final shared = [
        _m(1, 'text', _me, 'go', 100, post: 'p1'),
        _m(2, 'tool', _a, 'ls', 101, tool: 't1'),
        _m(3, 'text', _a, 'done', 102, post: 'p2'),
      ];
      final merged = mergeTranscripts([
        (sessionId: 's-a', agentId: _a, items: _rows(shared)),
        (sessionId: 's-b', agentId: _b, items: _rows(shared)),
      ]);
      expect(merged.map((i) => i.text), ['go', 'ls', 'done']);
    });

    test('rows carry the member they were read from into their entries', () {
      final merged = mergeTranscripts([(sessionId: 's-b', agentId: _b, items: _rows(bRows))]);
      final entries = entriesFromTranscript(merged);
      expect(entries.whereType<AgentEntry>().map((e) => e.source).toSet(), {'s-b'});
      expect(entries.whereType<UserEntry>().single.source, 's-b');
    });
  });

  group('the merged pager', () {
    TranscriptPager pager(List<MessagePage> newest, {Map<String, MessagePage> older = const {}, Object? fails}) =>
        TranscriptPager(({cursor, after}) async {
          if (fails != null) throw fails;
          if (cursor != null) return older[cursor]!;
          return newest.removeAt(0);
        }, {_a, _b});

    test('reads every member, leaves out one it may not read and names one that is offline', () async {
      final p = MergedPager([
        MergeSource(_row('s-a', _a), pager([MessagePage(messages: [_m(1, 'text', _a, 'A', 100, post: 'p1')])])),
        MergeSource(_row('s-b', _b), pager(const [], fails: ApiException(403))),
        MergeSource(_row('s-c', _b), pager(const [], fails: ApiException(503))),
      ]);
      await p.loadNewest();
      expect(p.items.map((i) => i.text), ['A']);
      expect(p.unreadable, {'s-b', 's-c'});
      expect(p.offline, {'s-c'});
    });

    test("pages back the member whose rows end latest, so the window has no gap", () async {
      final p = MergedPager([
        // A's newest page reaches back to t=200, and it has more before.
        MergeSource(
            _row('s-a', _a),
            pager([
              MessagePage(messages: [_m(20, 'text', _a, 'A2', 200, post: 'a2'), _m(21, 'text', _a, 'A3', 300, post: 'a3')], nextCursor: 'a-older'),
            ], older: {
              'a-older': MessagePage(messages: [_m(19, 'text', _a, 'A1', 150, post: 'a1')]),
            })),
        // B's whole record, from t=100.
        MergeSource(
            _row('s-b', _b),
            pager([
              MessagePage(messages: [_m(5, 'text', _b, 'B1', 100, post: 'b1'), _m(6, 'text', _b, 'B2', 250, post: 'b2')]),
            ])),
      ]);
      await p.loadNewest();
      expect(p.items.map((i) => i.text), ['A2', 'B2', 'A3'], reason: 'B1 is older than what A has shown');
      expect(p.hasOlder, isTrue);
      expect(await p.loadOlder(), isTrue);
      expect(p.items.map((i) => i.text), ['B1', 'A1', 'A2', 'B2', 'A3']);
      expect(p.hasOlder, isFalse);
      expect(p.earlier.map((i) => i.text), ['B1', 'A1']);
    });

    test('all members failing is an error', () async {
      final p = MergedPager([MergeSource(_row('s-a', _a), pager(const [], fails: ApiException(503)))]);
      expect(p.loadNewest(), throwsA(isA<ApiException>()));
    });
  });

  test("the New divider follows each member's own read mark", () {
    final merged = mergeTranscripts([
      (sessionId: 's-a', agentId: _a, items: _rows([_m(10, 'text', _a, 'A old', 100, post: 'p1'), _m(11, 'text', _a, 'A new', 300, post: 'p3')])),
      (sessionId: 's-b', agentId: _b, items: _rows([_m(500, 'text', _b, 'B new', 200, post: 'p2')])),
    ]);
    expect(mergedNewDivider(merged, {'s-a': 10, 's-b': 499})?.text, 'B new');
    expect(mergedNewDivider(merged, {'s-a': 11, 's-b': 500}), isNull, reason: 'all read');
    expect(mergedNewDivider(merged, const {}), isNull, reason: 'never read here');
  });

  testWidgets("a multi-agent room names whose commands a group holds", (tester) async {
    const agents = {_b: Agent(id: _b, name: 'agent-b', displayName: 'Agent B')};
    await tester.pumpWidget(AppScope(
      state: AppState(secrets: MemoryStore()),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(children: [
            for (final e in groupTools(const [ToolEntry(title: 'ls', agentId: _b), ToolEntry(title: 'pwd', agentId: _b)]))
              EntryView(entry: e, agent: null, agentOf: (id) => agents[id]),
            const EntryView(entry: ToolEntry(title: 'ls', agentId: _b), agent: null),
          ]),
        ),
      ),
    ));
    expect(find.text('Agent B ran 2 commands'), findsOneWidget);
    expect(find.text('Ran 1 command'), findsOneWidget, reason: 'a single-agent chat keeps the plain line');
  });

  testWidgets("a link lands on its own member's message when two members share a seq", (tester) async {
    await tester.pumpWidget(AppScope(
      state: AppState(secrets: MemoryStore()),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: ChatView(
            agent: null,
            agentId: _a,
            agentName: 'Agent A',
            focusSeq: 5,
            focusSource: 's-b',
            header: [
              AgentEntry('from A', seq: 5, agentId: _a, source: 's-a'),
              AgentEntry('from B', seq: 5, agentId: _b, source: 's-b'),
            ],
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'one row holds the focus key');
    final highlighted = tester
        .widgetList<EntryView>(find.byType(EntryView))
        .where((v) => v.highlight)
        .map((v) => (v.entry as AgentEntry).text);
    expect(highlighted, ['from B']);
    await tester.pump(const Duration(seconds: 3));
  });
}
