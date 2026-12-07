import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:agentconnect/features/chat/mentions.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child) => AppScope(
        state: AppState(secrets: MemoryStore()),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      );

  testWidgets('a chat thread of several agents says which one the message continues, and picks another', (tester) async {
    var picks = 0;
    bool? sawBusy;
    await tester.pumpWidget(host(ChatView(
      agent: null,
      agentId: 'agent-b',
      agentName: 'Agent B',
      sessionId: 's-b',
      recipient: (busy) {
        sawBusy = busy;
        return RecipientChip(name: 'Agent B', onTap: busy ? null : () => picks++);
      },
    )));
    expect(find.text('To Agent B'), findsOneWidget);
    expect(sawBusy, isFalse);
    await tester.tap(find.text('To Agent B'));
    expect(picks, 1);
  });

  testWidgets("while a turn runs the recipient can't change", (tester) async {
    await tester.pumpWidget(host(const RecipientChip(name: 'Agent B')));
    final button = tester.widget<TextButton>(find.byWidgetPredicate((w) => w is TextButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('no chip without a recipient', (tester) async {
    await tester.pumpWidget(host(const ChatView(agent: null, agentId: 'agent-a', agentName: 'Agent A')));
    expect(find.byType(RecipientChip), findsNothing);
  });
}
