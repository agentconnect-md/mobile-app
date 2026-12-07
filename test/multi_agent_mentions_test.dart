import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/mentions.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

const _base = 'https://api.example.test/v1';
const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';
const _c = 'c0ffee00-1111-4222-8333-444455556666';

ChatController _chat(List<Map<String, dynamic>> sent) =>
    ChatController(client: ApiClient(_base, _NoTokens()), orgId: 'o', agentId: _a)
      ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));

String _ready(List<String> agents) => jsonEncode({
      'type': 'ready',
      'conversationId': 'c',
      'agentId': agents.first,
      'participants': [
        for (final (i, a) in agents.indexed) {'agentId': a, if (i == 0) 'primary': true}
      ],
      'features': <String>[],
    });

String _ack(String turnId, String agent) => jsonEncode({
      'type': 'ack',
      'ack': {'accepted': true, 'turnId': turnId, 'agentId': agent}
    });

String _done(String turnId, String agent) => jsonEncode({
      'type': 'done',
      'done': {'conversationId': 'c', 'turnId': turnId, 'agentId': agent, 'stopReason': 'end_turn'}
    });

Map<String, dynamic> _turn(List<Map<String, dynamic>> sent) => sent.lastWhere((m) => m['turnId'] != null);

/// Lists each agent's runtime commands as the server would.
class _Api extends ApiClient {
  _Api(this.commands) : super(_base, _NoTokens());
  final Map<String, List<RuntimeCommand>> commands;
  final asked = <String>[];

  @override
  Future<List<RuntimeCommand>> runtimeCommands(String org, String agentId) async {
    asked.add(agentId);
    final c = commands[agentId];
    if (c == null) throw ApiException(503);
    return c;
  }
}

class _App extends AppState {
  _App(this.client) : super(secrets: MemoryStore()) {
    orgData = OrgData(client, 'o', null)
      ..agents = const [
        Agent(id: _a, name: 'alpha', displayName: 'Alpha'),
        Agent(id: _b, name: 'beta', displayName: 'Beta'),
        Agent(id: _c, name: 'gamma', displayName: '研究助理'),
      ];
    current = const Account(
      id: 'account',
      apiBase: _base,
      orgId: 'o',
      orgName: 'Org',
      userId: 'u',
      userName: 'Me',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
    );
  }

  @override
  final _Api client;
}

Widget _view(_Api api, List<String> roster, MentionTextController text) => AppScope(
      state: _App(api),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatView(agent: null, agentId: _a, agentName: 'Alpha', roster: roster, draftController: text),
        ),
      ),
    );

/// Types [value] with the caret at its end, as the keyboard would.
Future<void> _type(WidgetTester tester, MentionTextController text, String value, {TextRange? composing}) async {
  text.value = TextEditingValue(
      text: value, selection: TextSelection.collapsed(offset: value.length), composing: composing ?? TextRange.empty);
  await tester.pump();
}

/// The @ list's rows, top to bottom.
List<String> _rows(WidgetTester tester) {
  final texts = find.descendant(of: find.byType(MentionList), matching: find.byType(Text));
  final marks = find.descendant(of: find.byType(AgentAvatar), matching: find.byType(Text));
  final skip = tester.widgetList<Text>(marks).toSet();
  return [
    for (final t in tester.widgetList<Text>(texts))
      if (!skip.contains(t) && t.data != 'In conversation') ?t.data,
  ];
}

void main() {
  group('sending', () {
    test('typed mentions narrow the turn and only their lanes are waited for', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('@Beta look', mentions: [_b]);
      final frame = _turn(sent);
      expect(frame['mentions'], [_b]);
      final id = frame['turnId'] as String;
      expect(c.lanes.map((l) => l.agentId), [_b]);
      c
        ..debugFrame(_ack(id, _b))
        ..debugFrame(_done(id, _b));
      expect(c.busy, isFalse, reason: 'only B was addressed');
    });

    test('no mentions, or only agents no longer in the room, go to everyone', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('hi', mentions: const []);
      expect(_turn(sent)['mentions'], [_a, _b]);
      final id = _turn(sent)['turnId'] as String;
      c
        ..debugFrame(_done(id, _a))
        ..debugFrame(_done(id, _b));
      c.send('hi again', mentions: [_c, _b]);
      expect(_turn(sent)['mentions'], [_b]);
      final id2 = _turn(sent)['turnId'] as String;
      c.debugFrame(_done(id2, _b));
      c.send('and again', mentions: [_c]);
      expect(_turn(sent)['mentions'], [_a, _b]);
    });

    test('a single-agent chat sends no mentions, whatever it is given', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a]));
      c.send('@Alpha hi', mentions: [_a]);
      expect(_turn(sent).containsKey('mentions'), isFalse);
      expect(c.lanes, isEmpty);
    });

    test('a turn sent before ready keeps its narrowing once ready names the roster', () {
      final sent = <Map<String, dynamic>>[];
      final c = ChatController(client: ApiClient(_base, _NoTokens()), orgId: 'o', agentId: _a);
      c.send('@Beta early', mentions: [_b]);
      c
        ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>))
        ..debugFrame(_ready([_a, _b]));
      expect(_turn(sent)['mentions'], [_b]);
      expect(c.lanes.map((l) => l.agentId), [_b]);
    });

    test('a narrowed turn nobody answered is sent again to the same agents; an answered one resumes their lanes', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('@Beta look', mentions: [_b]);
      final first = _turn(sent);
      c
        ..debugClosed()
        ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>))
        ..debugFrame(_ready([_a, _b]));
      expect(sent.last, first, reason: 'the same frame, narrowing included');
      final id = first['turnId'] as String;

      c.debugFrame(_ack(id, _b));
      c
        ..debugClosed()
        ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>))
        ..debugFrame(_ready([_a, _b]));
      final resumes = sent.where((m) => m['type'] == 'resume').toList();
      expect(resumes.map((m) => (m['turnId'], m['agentId'])), [(id, _b)], reason: 'A was never addressed');
      c.debugFrame(_done(id, _b));
      expect(c.busy, isFalse);
    });

    test('a queued message keeps its own narrowing', () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..debugFrame(_ready([_a, _b]));
      c.send('first');
      final id = _turn(sent)['turnId'] as String;
      c.send('@Alpha second', mentions: [_a]);
      expect(c.queue.single.mentions, [_a]);
      c
        ..debugFrame(_done(id, _a))
        ..debugFrame(_done(id, _b));
      expect(_turn(sent)['text'], '@Alpha second');
      expect(_turn(sent)['mentions'], [_a]);
    });
  });

  group('composer', () {
    testWidgets('@ opens the room list above the box, filtered by substring, and a pick keeps typing', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a, _b, _c], text));
      expect(find.text('→ Everyone'), findsOneWidget);
      expect(find.byTooltip('Mention an agent'), findsOneWidget);

      await tester.showKeyboard(find.byType(TextField));
      await _type(tester, text, 'hey @');
      expect(_rows(tester), ['Alpha', 'Beta', '研究助理']);
      expect(find.text('In conversation'), findsNWidgets(3));
      expect(find.text('→ Everyone'), findsNothing, reason: 'the hint gives way to the list');
      expect(tester.getSize(find.byType(InkWell).first).height, 44);

      await _type(tester, text, 'hey @ET');
      expect(_rows(tester), ['Beta']);
      await tester.tap(find.text('Beta'));
      await tester.pump();
      expect(text.text, 'hey @Beta ');
      expect(text.selection.baseOffset, text.text.length);
      expect(find.byType(MentionList), findsNothing);
      expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard stays up');
      expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNotNull);
      expect(find.text('→ Beta'), findsOneWidget);

      // The whole token is replaced, not just what precedes the caret.
      text.value = const TextEditingValue(text: 'x @al tail', selection: TextSelection.collapsed(offset: 4));
      await tester.pump();
      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(text.text, 'x @Alpha  tail');

      await _type(tester, text, '@研究');
      expect(_rows(tester), ['研究助理']);
      await _type(tester, text, 'mail foo@');
      expect(find.byType(MentionList), findsNothing, reason: 'an @ glued to a word addresses no one');
      await _type(tester, text, '@zzz');
      expect(find.byType(MentionList), findsNothing);
    });

    testWidgets('the routing hint names who a typed mention narrows to', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a, _b, _c], text));
      await _type(tester, text, '@研究助理 and @Alpha please');
      expect(find.text('→ Alpha, 研究助理'), findsOneWidget);
      // The same matching colors them.
      final span = text.buildTextSpan(context: tester.element(find.byType(TextField)), withComposing: true);
      final colored = [for (final s in span.children!.cast<TextSpan>()) if (s.style?.color != null) s.text];
      expect(colored, ['@研究助理', '@Alpha']);
    });

    testWidgets('nothing happens while an input method composes', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a, _b, _c], text));
      await tester.showKeyboard(find.byType(TextField));
      // Pinyin after the @: the list stays open and unfiltered until the characters are committed.
      await _type(tester, text, '@yan', composing: const TextRange(start: 1, end: 4));
      expect(_rows(tester), ['Alpha', 'Beta', '研究助理']);
      await _type(tester, text, '@yan jiu', composing: const TextRange(start: 1, end: 8));
      expect(find.byType(MentionList), findsOneWidget, reason: "the composition's space doesn't close it");
      // Return confirms the composition, not a row.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(text.text, '@yan jiu');
      await _type(tester, text, '@研究');
      expect(_rows(tester), ['研究助理']);
      // A composing word that holds the @ itself (a Latin keyboard's word) is read as typed.
      await _type(tester, text, '@be', composing: const TextRange(start: 0, end: 3));
      expect(_rows(tester), ['Beta']);
    });

    testWidgets('hardware keys: arrows move, Return and Tab pick, Esc closes', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a, _b, _c], text));
      await tester.showKeyboard(find.byType(TextField));
      await _type(tester, text, '@');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(text.text, '@Beta ');

      await _type(tester, text, '@Beta @');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(text.text, '@Beta @研究助理 ', reason: 'up from the first row wraps to the last');

      await _type(tester, text, 'x @');
      expect(find.byType(MentionList), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byType(MentionList), findsNothing);
      expect(text.text, 'x @');
    });

    testWidgets('the @ button puts an @ at the caret and opens the list', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a, _b], text));
      text.value = const TextEditingValue(text: 'hi', selection: TextSelection.collapsed(offset: 2));
      await tester.tap(find.byTooltip('Mention an agent'));
      await tester.pump();
      expect(text.text, 'hi @');
      expect(_rows(tester), ['Alpha', 'Beta']);
    });

    testWidgets('in a single-agent chat @ is an ordinary character', (tester) async {
      final text = MentionTextController();
      await tester.pumpWidget(_view(_Api(const {}), const [_a], text));
      await _type(tester, text, 'hey @');
      expect(find.byType(MentionList), findsNothing);
      expect(find.byTooltip('Mention an agent'), findsNothing);
      expect(find.byType(RoutingHint), findsNothing);
    });

    testWidgets("each member's skills are listed with their owner, and a pick narrows to it", (tester) async {
      const review = RuntimeCommand(name: 'review', description: 'Review a diff', skill: true);
      final api = _Api({
        _a: const [review, RuntimeCommand(name: 'compact', skill: false)],
        _b: const [review, RuntimeCommand(name: 'deploy', skill: true)],
      });
      final text = MentionTextController();
      await tester.pumpWidget(_view(api, const [_a, _b, _c], text));
      await _type(tester, text, '/');
      await tester.pump();
      expect(api.asked, unorderedEquals([_a, _b, _c]), reason: "one member's failure leaves the others listed");
      expect(find.text('/review'), findsNWidgets(2));
      expect(find.text('/deploy'), findsOneWidget);
      expect(find.text('/compact'), findsNothing);
      List<String> owners() => [for (final a in tester.widgetList<AgentAvatar>(find.byType(AgentAvatar))) a.name];
      expect(owners(), ['Alpha', 'Beta', 'Beta'], reason: "each row ends with its owner's avatar");

      await tester.tap(find.text('/review').last);
      await tester.pump();
      expect(text.text, '/review ');
      expect(find.text('→ Beta'), findsOneWidget);
      await _type(tester, text, 'please /review');
      expect(find.text('→ Everyone'), findsOneWidget, reason: 'the token no longer leads');
    });

    testWidgets('a single-agent chat asks for its own skills only', (tester) async {
      final api = _Api({
        _a: const [RuntimeCommand(name: 'review', skill: true)],
      });
      final text = MentionTextController();
      await tester.pumpWidget(_view(api, const [_a], text));
      await _type(tester, text, '/');
      await tester.pump();
      expect(api.asked, [_a]);
      expect(find.text('/review'), findsOneWidget);
      expect(find.byType(AgentAvatar), findsNothing);
    });
  });
}
