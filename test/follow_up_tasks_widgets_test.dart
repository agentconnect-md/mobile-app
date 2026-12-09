import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api() : super('https://example.test/v1', _Tokens());
  final calls = <(String, String, Object?)>[];

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    calls.add((method, path, body));
    return {'result': 'stopped'};
  }
}

class _App extends AppState {
  _App(this.client)
    : super(
        secrets: MemoryStore(),
        build: const BuildConfig(env: AppEnv.placeholder),
      ) {
    current = const Account(
      id: 'account',
      apiBase: 'https://example.test/v1',
      auth: AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
      orgId: 'org',
      orgName: 'Org',
      userId: 'user',
      userName: 'User',
    );
  }

  @override
  final _Api client;
}

void main() {
  // Today at 3 PM local, so the label is a clock time whatever the day.
  final now = DateTime.now();
  final at = DateTime(now.year, now.month, now.day, 15).toUtc().toIso8601String();
  const parent = {'sessionId': 'conv-1'};

  final reminder = AgentTask.fromJson({
    'title': 'Post the release notes',
    'state': 'open',
    'canStop': true,
    'parent': parent,
    'kind': 'follow-up',
    'followUp': {'id': 'f1', 'status': 'waiting', 'nextCheck': at, 'once': 'remind', 'recentChecks': []},
  });
  final comesBack = AgentTask.fromJson({
    'title': 'Look at the flaky test again',
    'state': 'open',
    'canStop': true,
    'parent': parent,
    'kind': 'follow-up',
    'followUp': {'id': 'f2', 'status': 'waiting', 'nextCheck': at, 'once': 'do', 'recentChecks': []},
  });
  final older = AgentTask.fromJson({'title': 'Build', 'state': 'open', 'sessionId': 't1', 'canStop': true});

  Future<void> show(WidgetTester tester, List<AgentTask> tasks) async {
    final state = AppState(
      secrets: MemoryStore(),
      build: const BuildConfig(env: AppEnv.placeholder),
    );
    addTearDown(state.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: WorkspaceTasks(
              ws: const WorkspaceRef(agentId: 'a1', agentName: 'assistant'),
              tasks: tasks,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a reminder and a follow-up read as such, with their time, and can be ended', (tester) async {
    await show(tester, [reminder, comesBack, older]);
    expect(find.text('Reminder · Posts 3:00\u202fPM'), findsOneWidget);
    expect(find.text('Comes back 3:00\u202fPM'), findsOneWidget);
    // An older server's row reads as before.
    expect(find.text('Running'), findsOneWidget);
    expect(find.byTooltip('Cancel reminder'), findsOneWidget);
    expect(find.byTooltip('End follow-up'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel reminder'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel this reminder?'), findsOneWidget);
    expect(find.text('Nothing will be posted.'), findsOneWidget);
    expect(find.text('Keep'), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('End follow-up'));
    await tester.pumpAndSettle();
    expect(find.text('End this follow-up?'), findsOneWidget);
    expect(find.text("The agent won't come back to it."), findsOneWidget);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
  });

  testWidgets('without the permission to end it, no button', (tester) async {
    final readOnly = AgentTask.fromJson({
      'title': 'Post the release notes',
      'state': 'open',
      'canStop': false,
      'parent': parent,
      'kind': 'follow-up',
      'followUp': {'id': 'f1', 'status': 'waiting', 'nextCheck': at, 'once': 'remind', 'recentChecks': []},
    });
    await show(tester, [readOnly]);
    expect(find.text('Reminder · Posts 3:00\u202fPM'), findsOneWidget);
    expect(find.byTooltip('Cancel reminder'), findsNothing);
  });

  testWidgets('the narrow iOS sheet counts only running tasks and updates after cancelling a reminder', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 720);
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final api = _Api();
    final state = _App(api);
    addTearDown(state.dispose);
    AgentTask? ended;
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => openWorkspace(
                    context,
                    const WorkspaceRef(agentId: 'a1', agentName: 'Assistant'),
                    tasks: [reminder, comesBack, older],
                    onFollowUpEnded: (task) => ended = task,
                  ),
                  child: const Text('Open workspace'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Tasks · 1'), findsOneWidget);
    expect(find.text('Reminder · Posts 3:00\u202fPM'), findsOneWidget);
    expect(find.text('Comes back 3:00\u202fPM'), findsOneWidget);

    expect(tester.getSize(find.byTooltip('Cancel reminder')).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(find.byTooltip('Cancel reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel reminder'));
    await tester.pumpAndSettle();

    final (method, path, body) = api.calls.single;
    expect(method, 'POST');
    expect(path, '/orgs/org/agents/a1/assistant/follow-ups/f1/stop');
    expect(body, {'parentSessionId': 'conv-1'});
    expect(ended, same(reminder));
    expect(find.text('Reminder · Stopped'), findsOneWidget);
    expect(find.byTooltip('Cancel reminder'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });
}
