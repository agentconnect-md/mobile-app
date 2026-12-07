import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/capability_requests.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/auth/token_store.dart';
import 'package:agentconnect/features/chat/capability_request_screen.dart';
import 'package:agentconnect/features/nav.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _req = '7f3a1c56-8a2b-4c3d-9e4f-0a1b2c3d4e5f';

// `CapabilityRequestDto` as `GET /orgs/{org}/capability-requests/{id}` answers it.
Map<String, dynamic> _dto({String status = 'open', Map<String, dynamic>? viewer}) => {
      'id': _req,
      'agentName': 'pilot',
      'summary': 'add the MCP server "Linear"',
      'reason': 'filing the bug needs <b>Linear</b>',
      'status': status,
      'generation': 1,
      'expiresAt': '2026-11-02T09:00:00.000Z',
      'settledBy': status == 'completed' ? {'kind': 'console', 'userId': 'u', 'name': 'Ada'} : null,
      'viewer': viewer ??
          {'canComplete': true, 'canDecline': true, 'canReopen': false, 'canForward': true, 'missing': null, 'whoCan': <dynamic>[]},
    };

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    );

void main() {
  const channel = MethodChannel('agentconnect/native');
  final cleared = <List<String>>[];
  Object? initialOpen;

  setUp(() {
    cleared.clear();
    initialOpen = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'notifyClear') cleared.add((c.arguments as List).cast<String>());
      if (c.method == 'initialOpen') return initialOpen;
      return null;
    });
  });

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  testWidgets('shows what was asked, the reason as plain text, the agent, and the way to the console', (tester) async {
    final asked = <String>[];
    var opened = 0;
    await tester.pumpWidget(_host(CapabilityRequestScreen(
      requestId: _req,
      load: (id) async {
        asked.add(id);
        return CapabilityRequest.fromJson(_dto())!;
      },
      open: () async => opened++,
    )));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump();
    await tester.pump();
    expect(find.text('Access request'), findsOneWidget);
    expect(find.text('pilot'), findsOneWidget);
    expect(find.text('add the MCP server "Linear"'), findsOneWidget);
    expect(find.text('filing the bug needs <b>Linear</b>'), findsOneWidget);
    expect(find.text('Waiting for someone to act'), findsOneWidget);
    expect(find.text('You can make this change, or decline it, in the web console.'), findsOneWidget);
    // The card is handed the screen's read: one GET.
    expect(asked, [_req]);
    await tester.tap(find.text('Open in console'));
    expect(opened, 1);
    // Still open: its notification stays.
    expect(cleared, isEmpty);
  });

  testWidgets('someone who can\'t act is told who can', (tester) async {
    await tester.pumpWidget(_host(CapabilityRequestScreen(
      requestId: _req,
      load: (_) async => CapabilityRequest.fromJson(_dto(viewer: {
            'canComplete': false,
            'canDecline': false,
            'missing': 'Needs the editor role on this agent.',
            'whoCan': [
              {'userId': 'u1', 'name': 'Ada'}
            ],
          }))!,
      open: () async {},
    )));
    await tester.pump();
    await tester.pump();
    expect(find.text('Needs the editor role on this agent.'), findsOneWidget);
    expect(find.text('People who can: Ada'), findsOneWidget);
    expect(find.text('You can make this change, or decline it, in the web console.'), findsNothing);
  });

  testWidgets('a settled request shows how it ended and takes its notification away', (tester) async {
    await tester.pumpWidget(_host(CapabilityRequestScreen(
      requestId: _req,
      load: (_) async => CapabilityRequest.fromJson(_dto(status: 'completed'))!,
    )));
    await tester.pump();
    await tester.pump();
    expect(find.text('Completed by Ada'), findsOneWidget);
    expect(find.text('Open in console'), findsNothing);
    expect(cleared, [
      ['req:$_req']
    ]);
  });

  testWidgets('gone (404) says so; another failure offers to try again', (tester) async {
    await tester.pumpWidget(_host(CapabilityRequestScreen(
      requestId: _req,
      load: (_) async => throw ApiException(404, 'not found'),
    )));
    await tester.pump();
    await tester.pump();
    expect(find.text('This request is gone, or it isn\'t yours to see.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    var calls = 0;
    await tester.pumpWidget(_host(CapabilityRequestScreen(
      key: const ValueKey('second'),
      requestId: _req,
      load: (_) async {
        if (calls++ == 0) throw Exception('offline');
        return CapabilityRequest.fromJson(_dto())!;
      },
      open: () async {},
    )));
    await tester.pump();
    await tester.pump();
    expect(find.text('Couldn\'t load where this request stands.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('add the MCP server "Linear"'), findsOneWidget);
  });

  testWidgets('openCapabilityRequest pushes the request screen for that id', (tester) async {
    final app = AppState(secrets: MemoryStore(), build: const BuildConfig(env: AppEnv.placeholder));
    await tester.pumpWidget(AppScope(
      state: app,
      child: _host(Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => openCapabilityRequest(context, _req), child: const Text('go')),
        ),
      )),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(tester.widget<CapabilityRequestScreen>(find.byType(CapabilityRequestScreen)).requestId, _req);
  });

  test('cold start: a request push that launched the app is read as its target', () async {
    initialOpen = {
      'push': {'v': '1', 'kind': 'request', 'orgId': 'org-2', 'target': '{"kind":"capabilityRequest","id":"$_req"}'}
    };
    final t = (await Native.initialOpen())!;
    expect((t.kind, t.id, t.orgId), ('capabilityRequest', _req, 'org-2'));
  });
}
