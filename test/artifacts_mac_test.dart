import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/cellular.dart';
import 'package:agentconnect/core/streaming/live_updates.dart';
import 'package:agentconnect/features/artifacts/artifact_card.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/files/workspace_files.dart';
import 'package:agentconnect/features/sessions/session_screen.dart';
import 'package:agentconnect/features/settings/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show artifactJson, id, marker, revisionJson;

const _other = '1c2d3e4f-5a6b-4c7d-8e9f-0a1b2c3d4e5f';

ApiMessage _publication(int seq, String artifactId, int revision, String title) =>
    ApiMessage(seq: seq, sender: 'a-1', kind: 'text', text: marker(artifactId, revision, title));

class _SessionApi extends FakeArtifactApi {
  final recent = [_publication(2, id, 3, 'Q4 sales dashboard')];

  @override
  Future<MessagePage> messages(
    String org,
    String sessionId, {
    String? cursor,
    String? after,
    int limit = 50,
    bool roots = false,
  }) async {
    if (cursor == 'older') {
      return MessagePage(messages: [_publication(1, _other, 1, 'Launch notes')]);
    }
    return MessagePage(messages: List.of(recent), nextCursor: 'older');
  }

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    if (path == '/orgs/org/artifacts/$id') {
      paths.add(path);
      return {
        ...artifactJson(latest: latest, kept: kept),
        'revisions': [for (final n in kept) revisionJson(n)..remove('createdAt')],
      };
    }
    if (path == '/orgs/org/artifacts/$_other') {
      return {
        ...artifactJson(latest: 2, kept: [2, 1]),
        'id': _other,
        'title': 'Launch notes',
      };
    }
    if (path == '/orgs/org/sessions/s-1/pull-request') throw ApiException(404);
    return super.request(method, path, query: query, body: body);
  }
}

class _SessionEvents extends LiveUpdates {
  _SessionEvents(FakeArtifactApi api) : super(api, 'org');

  final updates = StreamController<LiveEvent>.broadcast();

  @override
  Stream<LiveEvent> get events => updates.stream;

  @override
  void dispose() {
    unawaited(updates.close());
    super.dispose();
  }
}

class _SessionApp extends FakeArtifactApp {
  _SessionApp(super.client) : live = _SessionEvents(client);

  @override
  final _SessionEvents live;
}

void _mac(WidgetTester tester, Size size) {
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _mountSession(WidgetTester tester, SessionPanel panel, _SessionApp app) async {
  final main = GlobalKey<NavigatorState>();
  panel.attach(main);
  await tester.pumpWidget(
    wrapArtifactApp(
      app,
      SessionPanelScope(
        panel: panel,
        child: ListenableBuilder(
          listenable: panel,
          builder: (_, _) => Stack(
            children: [
              Positioned.fill(
                right: panel.beside && panel.shown ? panel.width : 0,
                child: Navigator(
                  key: main,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => const SessionScreen(
                      conversation: Conversation(
                        key: 's-1',
                        platform: 'webchat',
                        sessions: [
                          SessionRow(sessionId: 's-1', agentId: 'a-1', agentName: 'writer', platform: 'webchat'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: panel.width,
                child: Offstage(
                  offstage: !panel.shown,
                  child: SessionSidePanel(panel: panel, sessions: const Text('Session list')),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _refreshTranscript(WidgetTester tester, _SessionApp app, LiveEvent event) async {
  app.live.updates.add(event);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
    CellularAsk.debugReset();
  });

  group('cellular', () {
    test('a large file asks on cellular unless turned off', () async {
      CellularAsk.onCellular = () async => true;
      expect(await CellularAsk.shouldAsk(largeArtifactBytes), isTrue);
      expect(await CellularAsk.shouldAsk(largeArtifactBytes - 1), isFalse);
      CellularAsk.onCellular = () async => false;
      expect(await CellularAsk.shouldAsk(largeArtifactBytes * 2), isFalse);
      CellularAsk.onCellular = () async => true;
      await CellularAsk.set(false);
      expect(await CellularAsk.shouldAsk(largeArtifactBytes * 2), isFalse);
      expect((await SharedPreferences.getInstance()).getBool('artifacts.askOnCellular'), isFalse);
    });

    testWidgets('a large image asks before it loads', (tester) async {
      CellularAsk.onCellular = () async => true;
      final api = FakeArtifactApi()
        ..entry = 'photo.png'
        ..entryType = 'image/png'
        ..bytes = 25 * 1024 * 1024;
      await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(api), const ArtifactViewer(artifactId: id)));
      await tester.pumpAndSettle();
      expect(find.text('This file is 25 MB'), findsOneWidget);
      expect(find.text('Load'), findsOneWidget);
      // Nothing was signed or fetched yet.
      expect(api.paths.where((p) => p.endsWith('/file')), isEmpty);
    });

    testWidgets('Settings turns the question off', (tester) async {
      tester.view.physicalSize = const Size(375, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(FakeArtifactApi()), const SettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Ask before large files on cellular'), findsOneWidget);
      await tester.tap(find.text('Ask before large files on cellular'));
      await tester.pumpAndSettle();
      expect(CellularAsk.enabled.value, isFalse);
    });
  });

  testWidgets('macOS: the side panel has an Artifacts tab; a row opens the viewer in the panel', (tester) async {
    _mac(tester, const Size(420, 900));
    final panel = SessionPanel();
    addTearDown(panel.dispose);
    final app = FakeArtifactApp(FakeArtifactApi());
    await tester.pumpWidget(
      wrapArtifactApp(
        app,
        ListenableBuilder(
          listenable: panel,
          builder: (_, _) => SessionSidePanel(panel: panel, sessions: const Text('the list')),
        ),
      ),
    );
    panel.publish(
      const PanelWorkspace(
        ref: WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1'),
        tasks: [],
      ),
    );
    await tester.pump();
    await tester.pump();
    // Not on a deployment without artifacts.
    expect(find.text('Artifacts'), findsNothing);
    panel.artifactsEnabled = true;
    await tester.pump();
    await tester.pump();
    expect(find.text('Artifacts'), findsOneWidget);

    await tester.tap(find.text('Artifacts'));
    await tester.pumpAndSettle();
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
    await tester.tap(find.text('Q4 sales dashboard'));
    await tester.pumpAndSettle();
    final viewer = find.byType(ArtifactViewer);
    expect(tester.widget<ArtifactViewer>(viewer).artifactId, id);
    expect(find.text('r3'), findsOneWidget);

    expect(panel.back(), isTrue);
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS: opening history and reconnecting leave a hidden panel and the draft alone', (tester) async {
    _mac(tester, const Size(760, 520));
    final api = _SessionApi()
      ..recent.addAll([
        for (var seq = 3; seq <= 14; seq++)
          ApiMessage(seq: seq, sender: 'me', kind: 'text', text: 'Message $seq'),
      ]);
    final app = _SessionApp(api);
    final panel = SessionPanel()..beside = false;
    addTearDown(app.live.dispose);
    addTearDown(panel.dispose);
    await _mountSession(tester, panel, app);

    final viewer = find.byType(ArtifactViewer, skipOffstage: false);
    expect(viewer, findsNothing);
    final position = tester.widget<CustomScrollView>(find.byType(CustomScrollView)).controller!.position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load earlier messages'));
    await tester.pumpAndSettle();
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Launch notes'), findsOneWidget);
    expect(panel.tab, PanelTab.sessions);
    expect(panel.shown, isFalse);
    expect(viewer, findsNothing);

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.enterText(field, 'Keep this draft');
    final composer = tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(composer.focusNode.hasPrimaryFocus, isTrue);
    api.recent.add(_publication(15, _other, 2, 'Launch notes'));
    await _refreshTranscript(tester, app, const LiveEvent('connected'));

    expect(
      find.byWidgetPredicate((w) => w is ArtifactCard && w.marker.artifactId == _other && w.marker.revision == 2),
      findsOneWidget,
    );
    expect(panel.tab, PanelTab.sessions);
    expect(panel.shown, isFalse);
    expect(viewer, findsNothing);
    expect(composer.focusNode.hasPrimaryFocus, isTrue);
    expect(composer.controller.text, 'Keep this draft');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS: a new card leaves the open preview and composer focus in place', (tester) async {
    _mac(tester, const Size(1200, 780));
    final api = _SessionApi();
    final app = _SessionApp(api);
    final panel = SessionPanel();
    addTearDown(app.live.dispose);
    addTearDown(panel.dispose);
    await _mountSession(tester, panel, app);
    await tester.tap(find.byType(ArtifactCard));
    await tester.pumpAndSettle();
    final viewer = find.byType(ArtifactViewer);
    final preview = tester.state(viewer);
    expect(panel.tab, PanelTab.artifacts);
    expect(tester.widget<ArtifactViewer>(viewer).artifactId, id);

    await tester.tap(find.byType(EditableText));
    final focus = tester.widget<EditableText>(find.byType(EditableText)).focusNode;
    expect(focus.hasPrimaryFocus, isTrue);
    api.recent.add(_publication(3, _other, 2, 'Launch notes'));
    await _refreshTranscript(tester, app, const LiveEvent('session-activity', sessionId: 's-1'));

    expect(find.text('Launch notes'), findsOneWidget);
    expect(panel.tab, PanelTab.artifacts);
    expect(panel.shown, isTrue);
    expect(tester.state(viewer), same(preview));
    expect(focus.hasPrimaryFocus, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS: cards refresh the open viewer and preserve a selected older revision', (tester) async {
    _mac(tester, const Size(1200, 780));
    final api = _SessionApi();
    final app = _SessionApp(api);
    final panel = SessionPanel();
    addTearDown(app.live.dispose);
    addTearDown(panel.dispose);
    await _mountSession(tester, panel, app);
    await tester.tap(find.byType(ArtifactCard));
    await tester.pumpAndSettle();

    api
      ..latest = 4
      ..kept.insert(0, 4)
      ..recent.add(_publication(3, id, 4, 'Q4 sales dashboard'));
    await _refreshTranscript(tester, app, const LiveEvent('session-activity', sessionId: 's-1'));
    expect(find.text('Updated to r4.'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Revision 4, choose another'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('r2 · writer'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Revision 2, choose another'), findsOneWidget);

    api
      ..latest = 5
      ..kept.insert(0, 5)
      ..recent.add(_publication(4, id, 5, 'Q4 sales dashboard'));
    await _refreshTranscript(tester, app, const LiveEvent('connected'));
    expect(find.text('A newer revision (r5) is available.'), findsOneWidget);
    expect(find.bySemanticsLabel('Revision 2, choose another'), findsOneWidget);
    expect(panel.tab, PanelTab.artifacts);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS: a card in the Tasks panel opens in the conversation column', (tester) async {
    _mac(tester, const Size(1200, 780));
    final api = _SessionApi();
    final app = _SessionApp(api);
    final panel = SessionPanel();
    addTearDown(app.live.dispose);
    addTearDown(panel.dispose);
    await _mountSession(tester, panel, app);
    panel.showThread(
      const Scaffold(
        body: ArtifactCard(
          marker: ArtifactMarker(artifactId: id, revision: 2, title: 'Q4 sales dashboard'),
          sessionId: 's-1',
        ),
      ),
      app,
    );
    await tester.pumpAndSettle();
    final taskCard = find.descendant(of: find.byType(SessionSidePanel), matching: find.byType(ArtifactCard));
    await tester.tap(taskCard);
    await tester.pumpAndSettle();

    final viewer = find.byType(ArtifactViewer);
    expect(tester.widget<ArtifactViewer>(viewer).revision, 2);
    expect(find.descendant(of: find.byType(SessionSidePanel), matching: viewer), findsNothing);
    expect(panel.tab, PanelTab.tasks);
    expect(taskCard, findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
