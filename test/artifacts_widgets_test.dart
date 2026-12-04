import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/artifacts/artifact_card.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/sessions/workspace_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifacts_test.dart' show artifactJson, id, revisionJson;

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// The artifact routes, answered from memory.
class _Api extends ApiClient {
  _Api() : super('https://example.test/v1', _Tokens());
  int latest = 3;
  List<int> kept = [3, 2, 1];
  int status = 200;
  String? code;
  String entry = 'index.html';
  String entryType = 'text/html';
  final paths = <String>[];

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    paths.add(path);
    if (path == '/runtime-config') return {'artifacts': {'enabled': true, 'contentDomain': 'c.example.test'}};
    if (path == '/orgs/org/artifacts/$id') {
      if (status != 200) throw ApiException(status, code);
      return artifactJson(latest: latest, kept: kept);
    }
    final rev = RegExp('^/orgs/org/artifacts/$id/revisions/(\\d+)\$').firstMatch(path);
    if (rev != null) {
      final n = int.parse(rev.group(1)!);
      return {
        ...revisionJson(n, entry: entry, type: entryType),
        'artifactId': id,
        'latestRevision': latest,
        'manifest': {
          'entry': entry,
          'files': [
            {'path': entry, 'sha256': 'x', 'bytes': 2048, 'mediaType': entryType},
          ],
        },
      };
    }
    if (path == '/orgs/org/sessions/s-1/artifacts') {
      return {
        'artifacts': [
          {...artifactJson(latest: latest), 'revisions': null, 'latest': revisionJson(latest)},
        ],
        'nextCursor': null,
      };
    }
    return null;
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
  final _Api client;
}

Widget _wrap(AppState app, Widget child) => AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );

ArtifactMarker _marker(int n) => ArtifactMarker(artifactId: id, revision: n, title: 'From the marker');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  Future<void> card(WidgetTester tester, _Api api, int revision) async {
    await tester.pumpWidget(_wrap(_App(api), Scaffold(body: ArtifactCard(marker: _marker(revision), sessionId: 's-1'))));
    await tester.pumpAndSettle();
  }

  testWidgets('the card shows the latest revision with its type, size and state', (tester) async {
    await card(tester, _Api(), 3);
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
    expect(find.text('r3 · 2.0 KB'), findsOneWidget);
    expect(find.text('Document · Latest revision'), findsOneWidget);
  });

  testWidgets('an older card says a newer revision is available', (tester) async {
    await card(tester, _Api(), 2);
    expect(find.text('Document · Newer revision available (r3)'), findsOneWidget);
  });

  testWidgets('a card for a revision no longer kept says so', (tester) async {
    await card(tester, _Api()..kept = [3, 2], 1);
    expect(find.text('This revision is no longer kept'), findsOneWidget);
  });

  testWidgets('a deleted artifact, or one out of reach, is unavailable and keeps the marker title', (tester) async {
    await card(tester, _Api()..status = 404, 3);
    expect(find.text('From the marker'), findsOneWidget);
    expect(find.textContaining('Unavailable.'), findsOneWidget);
  });

  testWidgets('a deployment without artifacts reads nothing', (tester) async {
    ArtifactsAvailability.debugSet('https://example.test/v1', false);
    final api = _Api();
    await card(tester, api, 3);
    expect(find.text('Artifacts are not enabled on this deployment.'), findsOneWidget);
    expect(api.paths, isEmpty);
  });

  testWidgets('an agent message ending in a marker shows its caption and a card, not the marker', (tester) async {
    final text = 'Here is the dashboard.\n[artifact: $id r3 "From the marker"]';
    await tester.pumpWidget(_wrap(
        _App(_Api()),
        Scaffold(body: ListView(children: [EntryView(entry: AgentEntry(text), agent: null, sessionId: 's-1')]))));
    await tester.pumpAndSettle();
    expect(find.text('Here is the dashboard.'), findsOneWidget);
    expect(find.textContaining('[artifact:'), findsNothing);
    expect(find.byType(ArtifactCard), findsOneWidget);
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
  });

  testWidgets('cards of one session share one read', (tester) async {
    final api = _Api();
    await tester.pumpWidget(_wrap(
        _App(api),
        Scaffold(
          body: Column(children: [
            ArtifactCard(marker: _marker(1), sessionId: 's-1'),
            ArtifactCard(marker: _marker(2), sessionId: 's-1'),
            ArtifactCard(marker: _marker(3), sessionId: 's-1'),
          ]),
        )));
    await tester.pumpAndSettle();
    expect(api.paths.where((p) => p == '/orgs/org/artifacts/$id'), hasLength(1));
    expect(find.textContaining('Newer revision available (r3)'), findsNWidgets(2));
  });

  testWidgets('the viewer shows the asked revision with the newer-revision notice, and switches', (tester) async {
    final api = _Api();
    await tester.pumpWidget(_wrap(_App(api), const ArtifactViewer(artifactId: id, revision: 2, sessionId: 's-1')));
    await tester.pumpAndSettle();
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
    expect(find.textContaining('writer · Organization · Updated'), findsOneWidget);
    expect(find.text('r2'), findsOneWidget);
    expect(find.text('A newer revision (r3) is available.'), findsOneWidget);
    // HTML waits for the in-app web view: the browser for now.
    expect(find.text('Opens in the browser for now'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);

    await tester.tap(find.text('View latest'));
    await tester.pumpAndSettle();
    expect(find.text('r3'), findsOneWidget);
    expect(find.text('A newer revision (r3) is available.'), findsNothing);
    expect(api.paths, contains('/orgs/org/artifacts/$id/revisions/3'));
  });

  testWidgets('the revision menu lists every kept revision', (tester) async {
    await tester.pumpWidget(_wrap(_App(_Api()), const ArtifactViewer(artifactId: id, sessionId: 's-1')));
    await tester.pumpAndSettle();
    expect(find.text('r3'), findsOneWidget);
    expect(find.textContaining('is available'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Revision 3, choose another'));
    await tester.pumpAndSettle();
    expect(find.textContaining('r1 · writer'), findsOneWidget);
    await tester.tap(find.textContaining('r1 · writer'));
    await tester.pumpAndSettle();
    expect(find.text('r1'), findsOneWidget);
    expect(find.text('A newer revision (r3) is available.'), findsOneWidget);
  });

  testWidgets('an aged-out link opens the latest with a notice', (tester) async {
    await tester.pumpWidget(_wrap(_App(_Api()..kept = [3, 2]), const ArtifactViewer(artifactId: id, revision: 1)));
    await tester.pumpAndSettle();
    expect(find.text('r3'), findsOneWidget);
    expect(find.text('Revision 1 is no longer kept, so the latest revision (r3) is shown.'), findsOneWidget);
  });

  testWidgets('the viewer follows a newer revision while it shows the latest', (tester) async {
    final api = _Api();
    await tester.pumpWidget(_wrap(_App(api), const ArtifactViewer(artifactId: id, sessionId: 's-1')));
    await tester.pumpAndSettle();
    expect(find.text('r3'), findsOneWidget);
    api
      ..latest = 4
      ..kept = [4, 3, 2, 1];
    await ArtifactCache.of(api, 'org', 's-1').refresh(id);
    await tester.pumpAndSettle();
    expect(find.text('r4'), findsOneWidget);
    expect(find.text('Updated to r4.'), findsOneWidget);
  });

  testWidgets('an unavailable artifact says so', (tester) async {
    await tester.pumpWidget(_wrap(_App(_Api()..status = 404), const ArtifactViewer(artifactId: id)));
    await tester.pumpAndSettle();
    expect(find.text('Artifact unavailable'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('the workspace sheet has an Artifacts segment (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.physicalSize = const Size(375, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final app = _App(_Api());
      await tester.pumpWidget(_wrap(
          app,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openWorkspace(
                  context,
                  const WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1', title: 'Sales'),
                  tasks: const [],
                ),
                child: const Text('open'),
              ),
            ),
          )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (platform == TargetPlatform.iOS) {
        expect(find.descendant(of: find.byType(Segmented<int>), matching: find.text('Artifacts')), findsOneWidget);
      } else {
        expect(find.byType(Segmented<int>), findsNothing);
      }
      await tester.tap(find.text('Artifacts'));
      await tester.pumpAndSettle();
      expect(find.text('Q4 sales dashboard'), findsOneWidget);
      expect(find.text('r3'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('no Artifacts segment where the deployment has none', (tester) async {
    ArtifactsAvailability.debugSet('https://example.test/v1', false);
    tester.view.physicalSize = const Size(375, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
        _App(_Api()),
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => openWorkspace(
                context,
                const WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1'),
                tasks: const [],
              ),
              child: const Text('open'),
            ),
          ),
        )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Artifacts'), findsNothing);
    expect(find.text('Files'), findsOneWidget);
  });
}
