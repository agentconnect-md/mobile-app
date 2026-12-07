import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/sessions/participants_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _a = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _b = '7edf95fd-0fac-481e-be2b-10ba62929741';

SessionRow _row(String sid, String agentId, String name) => SessionRow.fromJson({
      'sessionId': sid,
      'agentId': agentId,
      'agentName': name,
      'sessionKey': {'platform': 'webchat', 'channel': 'c', 'thread': 'webchat:c'},
      'model': 'model-$name',
    });

void main() {
  test('the session detail names the roster and its primary', () {
    final info = SessionInfo.fromJson({
      'ownsConversation': true,
      'participants': [
        {'agentId': _a, 'name': 'Agent A', 'primary': true},
        {'agentId': _b, 'name': null, 'primary': false},
      ],
    });
    expect(info.participants!.map((p) => p.agentId), [_a, _b]);
    expect(info.primaryAgentId, _a);
    expect(info.ownsConversation, isTrue);
    final older = SessionInfo.fromJson({'participants': null});
    expect(older.participants, isNull);
    expect(older.primaryAgentId, isNull);
  });

  testWidgets('the faces open the sheet, where another agent becomes the focus', (tester) async {
    final members = [
      RoomMember(session: _row('s-a', _a, 'agent-a'), focused: true),
      RoomMember(session: _row('s-b', _b, 'agent-b')),
    ];
    String? picked;
    await tester.pumpWidget(AppScope(
      state: AppState(secrets: MemoryStore()),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          appBar: AppBar(actions: [
            Builder(
              builder: (context) => RoomFaces(
                agents: members,
                onTap: () => showParticipants(context, agents: members, people: const ['Ann'], onFocus: (id) => picked = id),
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.tap(find.byType(RoomFaces));
    await tester.pumpAndSettle();
    expect(find.text('agent-a'), findsOneWidget);
    expect(find.text('model-agent-a'), findsOneWidget, reason: "the focused agent's model shows");
    expect(find.text('Ann'), findsOneWidget);
    await tester.tap(find.text('agent-b'));
    await tester.pumpAndSettle();
    expect(picked, 's-b');
    expect(find.text('Ann'), findsNothing, reason: 'the sheet closed');
  });

  testWidgets('Add closes the sheet before the picker opens, so picking leaves no stale sheet', (tester) async {
    final members = [
      RoomMember(session: _row('s-a', _a, 'agent-a'), focused: true, primary: true),
      RoomMember(session: _row('s-b', _b, 'agent-b')),
    ];
    late BuildContext host;
    await tester.pumpWidget(AppScope(
      state: AppState(secrets: MemoryStore()),
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Builder(builder: (c) {
          host = c;
          return const SizedBox();
        })),
      ),
    ));
    showParticipants(host,
        agents: members,
        people: const [],
        edit: RosterActions(
          onAdd: () => showModalBottomSheet<void>(context: host, builder: (_) => const Text('picker')),
          onRemove: (_) {},
        ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppLocalizations.of(host).addAgentToRoom));
    await tester.pumpAndSettle();
    expect(find.text('picker'), findsOneWidget);
    expect(find.text('agent-b'), findsNothing, reason: 'the participants sheet closed');
    Navigator.of(host).pop();
    await tester.pumpAndSettle();
    expect(find.text('agent-b'), findsNothing, reason: 'no stale sheet under the picker');
  });
}
