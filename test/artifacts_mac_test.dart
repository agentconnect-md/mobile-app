import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/features/files/workspace_files.dart';
import 'package:agentconnect/core/artifacts/auto_open.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/cellular.dart';
import 'package:agentconnect/features/artifacts/artifact_card.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/desktop/session_panel.dart';
import 'package:agentconnect/features/settings/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show id;

const other = '1c2d3e4f-5a6b-4c7d-8e9f-0a1b2c3d4e5f';
ArtifactMarker card(String artifactId, int n) => ArtifactMarker(artifactId: artifactId, revision: n, title: 'T');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
    CellularAsk.debugReset();
  });

  group('open on publish (D23)', () {
    test('the first page only records; a card that arrives after it opens', () {
      final o = ArtifactAutoOpen();
      expect(o.arrived('s', [card(id, 1)]), isNull);
      expect(o.arrived('s', [card(id, 1)]), isNull);
      expect(o.arrived('s', [card(id, 1), card(id, 2)]), card(id, 2));
      // Several at once: the newest.
      expect(o.arrived('s', [card(id, 1), card(id, 2), card(other, 1), card(id, 3)]), card(id, 3));
    });

    test('never a closed revision, nor the artifact the viewer already shows', () {
      final o = ArtifactAutoOpen()..arrived('s', const []);
      o.closed(id, 2);
      expect(o.arrived('s', [card(id, 2)]), isNull);
      expect(o.arrived('s', [card(id, 2), card(id, 3)], showing: id), isNull);
      expect(o.arrived('s', [card(id, 2), card(id, 3), card(other, 1)], showing: id), card(other, 1));
    });

    test('another session starts over without opening its history', () {
      final o = ArtifactAutoOpen()..arrived('s', [card(id, 1)]);
      expect(o.arrived('t', [card(other, 1), card(other, 2)]), isNull);
      expect(o.arrived('t', [card(other, 1), card(other, 2), card(other, 3)]), card(other, 3));
      o.reset();
      expect(o.arrived('t', [card(other, 4)]), isNull);
    });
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
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final panel = SessionPanel();
    addTearDown(panel.dispose);
    final app = FakeArtifactApp(FakeArtifactApi());
    await tester.pumpWidget(wrapArtifactApp(
      app,
      ListenableBuilder(
        listenable: panel,
        builder: (_, _) => SessionSidePanel(panel: panel, sessions: const Text('the list')),
      ),
    ));
    panel.publish(const PanelWorkspace(ref: WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1'), tasks: []));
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
    expect(find.byType(ArtifactViewer), findsOneWidget);
    expect(panel.showingArtifact, id);
    expect(find.text('r3'), findsOneWidget);

    // Another viewer replaces it: the first wasn't closed by the person, so it may still open by itself.
    panel.autoOpen.arrived('s-1', const []);
    panel.showArtifact(artifactId: other, revision: 1, app: app);
    await tester.pumpAndSettle();
    expect(panel.showingArtifact, other);
    expect(panel.autoOpen.arrived('s-1', [card(id, 0)]), card(id, 0));
    // Closing it by Back is the person's: it stays closed for the visit.
    expect(panel.back(), isTrue);
    await tester.pumpAndSettle();
    expect(panel.showingArtifact, isNull);
    expect(panel.autoOpen.arrived('s-1', [card(id, 0), card(other, 1)]), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('macOS: a card in the conversation opens in the panel; one that arrives opens by itself', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final panel = SessionPanel();
    addTearDown(panel.dispose);
    final app = FakeArtifactApp(FakeArtifactApi());
    panel
      ..artifactsEnabled = true
      ..publish(const PanelWorkspace(ref: WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1'), tasks: []));
    await tester.pumpWidget(wrapArtifactApp(
      app,
      SessionPanelScope(
        panel: panel,
        child: Scaffold(body: ArtifactCard(marker: card(id, 3), sessionId: 's-1')),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ArtifactCard));
    await tester.pump();
    expect(panel.tab, PanelTab.artifacts);
    expect(panel.showingArtifact, id);

    // D23: history doesn't open; a new card does, without showing a hidden panel over a draft.
    panel.attach(null);
    panel
      ..artifactsEnabled = true
      ..publish(const PanelWorkspace(ref: WorkspaceRef(agentId: 'a-1', agentName: 'writer', sessionId: 's-1'), tasks: []));
    await tester.pump();
    panel.cardsArrived('s-1', [card(id, 1)], composing: false, app: app);
    expect(panel.showingArtifact, isNull);
    panel.toggle();
    expect(panel.shown, isFalse);
    panel.cardsArrived('s-1', [card(id, 1), card(other, 1)], composing: true, app: app);
    expect(panel.showingArtifact, other);
    expect(panel.tab, PanelTab.artifacts);
    expect(panel.shown, isFalse);
    panel.cardsArrived('s-1', [card(id, 1), card(other, 1), card(other, 2)], composing: false, app: app);
    // The viewer already shows that artifact: it follows by itself (§11.4).
    expect(panel.shown, isFalse);
    panel.cardsArrived('s-1', [card(id, 1), card(other, 1), card(other, 2), card(id, 2)], composing: false, app: app);
    expect(panel.showingArtifact, id);
    expect(panel.shown, isTrue);
    await tester.pump();
    debugDefaultTargetPlatformOverride = null;
  });
}
