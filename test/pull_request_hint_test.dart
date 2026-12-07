import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/sessions/session_tile.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/icons.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String id, {Object? linked}) => {
      'sessionId': id,
      'agentId': 'a1',
      'agentName': 'deploy-bot',
      'platform': 'webchat',
      'title': 'Deploy',
      'pullRequestLinked': ?linked,
    };

void main() {
  test('the list hint: true, false, or unknown from an older server', () {
    expect(SessionRow.fromJson(_row('s1', linked: true)).pullRequestLinked, isTrue);
    expect(SessionRow.fromJson(_row('s1', linked: false)).pullRequestLinked, isFalse);
    expect(SessionRow.fromJson(_row('s1')).pullRequestLinked, isNull);
  });

  Future<void> tile(WidgetTester tester, Object? linked) async {
    final state = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    addTearDown(state.dispose);
    final conversation = Conversation(key: 'k', platform: 'webchat', sessions: [SessionRow.fromJson(_row('s1', linked: linked))]);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Material(child: SessionTile(conversation: conversation)),
      ),
    ));
  }

  testWidgets('a row with a linked pull request carries the mark', (tester) async {
    await tile(tester, true);
    expect(find.byIcon(AppIcons.mergeType), findsOneWidget);
    await tile(tester, false);
    expect(find.byIcon(AppIcons.mergeType), findsNothing);
    await tile(tester, null);
    expect(find.byIcon(AppIcons.mergeType), findsNothing);
  });
}
