import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/artifacts/artifacts_page.dart';
import 'package:agentconnect/features/meetings/meeting_notes.dart';
import 'package:agentconnect/features/meetings/meeting_notes_page.dart';
import 'package:agentconnect/features/meetings/meeting_transcript_view.dart';
import 'package:agentconnect/features/sessions/session_tile.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show id;
import 'meeting_fakes.dart';

class _App extends FakeArtifactApp {
  _App(super.client);
  @override
  bool get canWrite => true;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

void _size(WidgetTester tester, double w, double h) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  // The test font's square glyphs are far wider than the app's own.
  setUpAll(() async => (FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'))).load());

  late FakeMeetingApi api;
  late _App app;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    api = FakeMeetingApi();
    app = _App(api);
  });
  tearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));

  Widget meetingNotes({FakeSignedFetch? fetch, String? meeting = meetingId}) => wrapArtifactApp(
      app,
      Scaffold(
          body: MeetingNotes(
              meetingId: meeting, notes: const Text('THE NOTES'), fetch: fetch ?? FakeSignedFetch.transcript())));

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    _on('a phone switches between notes and transcript (${platform.name})', platform, (tester) async {
      _size(tester, 375, 667);
      await tester.pumpWidget(meetingNotes());
      await _settle(tester);
      expect(find.text('THE NOTES').hitTestable(), findsOneWidget);
      expect(find.textContaining('Morning, everyone').hitTestable(), findsNothing);
      await tester.tap(find.text('Transcript'));
      await _settle(tester);
      expect(find.text('THE NOTES').hitTestable(), findsNothing);
      expect(inTranscript(find.textContaining('Morning, everyone')).hitTestable(), findsOneWidget);
      expect(inTranscript(find.text('Dana')), findsOneWidget);
      expect(inTranscript(find.text('Unknown speaker')), findsOneWidget);
      expect(inTranscript(find.text('Chat message')), findsOneWidget);
      expect(inTranscript(find.textContaining('Not transcribed · ')), findsOneWidget);
    });
  }

  _on('a wide Mac column shows both beside each other, a narrow one switches', TargetPlatform.macOS, (tester) async {
    _size(tester, 1000, 700);
    await tester.pumpWidget(meetingNotes());
    await _settle(tester);
    expect(find.text('THE NOTES').hitTestable(), findsOneWidget);
    expect(inTranscript(find.textContaining('Morning, everyone')).hitTestable(), findsOneWidget);
    // The usual margin of its own pane, however wide the column is.
    tester.view.physicalSize = const Size(1400, 700);
    await _settle(tester);
    final pane = tester.getRect(find.byType(MeetingTranscriptView));
    expect(pane.width, 360);
    expect(tester.getRect(inTranscript(find.text('Dana'))).left - pane.left, 16);
    tester.view.physicalSize = const Size(500, 520);
    await _settle(tester);
    expect(find.text('THE NOTES').hitTestable(), findsOneWidget);
    expect(inTranscript(find.textContaining('Morning, everyone')).hitTestable(), findsNothing);
    expect(api.askedPaths.where((p) => p.endsWith('/transcript')), hasLength(1), reason: 'the layout reads nothing again');
  });

  testWidgets('the transcript survives large text on a narrow phone', (tester) async {
    _size(tester, 375, 667);
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(meetingNotes());
    await _settle(tester);
    await tester.tap(find.text('Transcript'));
    await _settle(tester);
    await tester.drag(inTranscript(find.byType(ListView)), const Offset(0, -900));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a deleted transcript says so, one in the making can be checked again', (tester) async {
    api.transcript = [
      {'startedAt': meetingStart, 'live': {'url': 'https://meet.example.test/live'}},
      ApiException(410),
    ];
    await tester.pumpWidget(meetingNotes());
    await _settle(tester);
    await tester.tap(find.text('Transcript'));
    await _settle(tester);
    expect(find.text('The transcript isn’t ready yet'), findsOneWidget);
    await tester.tap(find.text('Check again'));
    await _settle(tester);
    expect(find.text('Transcript deleted'), findsOneWidget);
  });

  testWidgets('only the notes show when the transcript is not this person’s to read', (tester) async {
    api.transcript = [ApiException(404)];
    await tester.pumpWidget(meetingNotes());
    await _settle(tester);
    expect(find.text('THE NOTES'), findsOneWidget);
    expect(find.text('Transcript'), findsNothing);
  });

  for (final meetings in [false, null]) {
    testWidgets('nothing about meetings, and no request, with meetingService $meetings', (tester) async {
      api.meetings = meetings;
      await tester.pumpWidget(meetingNotes());
      await _settle(tester);
      expect(find.text('THE NOTES'), findsOneWidget);
      expect(find.text('Transcript'), findsNothing);
      await tester.pumpWidget(wrapArtifactApp(app, const ArtifactsPage()));
      await _settle(tester);
      expect(find.text('Meeting notes'), findsNothing);
      expect(api.askedPaths.where((p) => p.contains('/notes') || p.contains('/meetings')), isEmpty);
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    _on('the viewer offers no edit, share, rename, delete or restore on meeting notes (${platform.name})', platform,
        (tester) async {
      _size(tester, 700, 1000);
      api.kept = [3, 2, 1];
      await tester.pumpWidget(wrapArtifactApp(app, const ArtifactViewer(artifactId: id, revision: 2)));
      await _settle(tester);
      expect(find.text('Launch review'), findsOneWidget);
      expect(find.text('Transcript'), findsWidgets);
      expect(find.textContaining('Restore'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      expect(find.text('Open the conversation'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
      for (final word in ['Open session', 'Fork', 'Share', 'Rename', 'Change who can see it', 'Delete', 'Restore']) {
        expect(find.textContaining(word), findsNothing, reason: word);
      }
    });
  }

  testWidgets('other artifacts keep their actions and get no transcript', (tester) async {
    api.notesSource = null;
    await tester.pumpWidget(wrapArtifactApp(app, const ArtifactViewer(artifactId: id)));
    await _settle(tester);
    expect(find.text('Transcript'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Open the conversation'), findsNothing);
    expect(api.askedPaths.where((p) => p.contains('/meetings')), isEmpty);
  });

  testWidgets('the Artifacts page leads to the meeting notes, page by page', (tester) async {
    api.notes = {
      '': {'notes': [notesRow('n-1', 'Weekly sync'), notesRow('n-2', '')], 'nextCursor': 'c1'},
      'c1': {'notes': [notesRow('n-1', 'Weekly sync'), notesRow('n-3', 'Launch review')], 'nextCursor': null},
    };
    await tester.pumpWidget(wrapArtifactApp(app, const ArtifactsPage()));
    await _settle(tester);
    await tester.tap(find.text('Meeting notes'));
    await _settle(tester);
    expect(find.byType(MeetingNotesListPage), findsOneWidget);
    expect(find.text('Weekly sync'), findsOneWidget);
    expect(find.text('Untitled meeting'), findsOneWidget);
    await tester.tap(find.text('Show more'));
    await _settle(tester);
    expect(find.text('Launch review'), findsOneWidget);
    expect(find.text('Weekly sync'), findsOneWidget, reason: 'one that moved between the pages shows once');
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('no link while there are no notes to view', (tester) async {
    api.notes = {'': {'notes': <Object?>[], 'nextCursor': null}};
    await tester.pumpWidget(wrapArtifactApp(app, const ArtifactsPage()));
    await _settle(tester);
    expect(find.text('Meeting notes'), findsNothing);
  });

  testWidgets('a session opened for a meeting says so in the list', (tester) async {
    _size(tester, 375, 667);
    Widget tile(bool meeting, {String agent = 'Scribe'}) => wrapArtifactApp(
        app,
        Scaffold(
            body: SessionTile(
                preview: true,
                conversation: Conversation(key: 's', platform: 'webchat', sessions: [
                  SessionRow.fromJson({'sessionId': 's', 'title': 'Launch review', 'platform': 'webchat', 'agentName': agent, if (meeting) 'meeting': true}),
                ]))));
    // Whole beside a name too long for the line.
    for (final agent in ['Scribe', 'The release and incident review notetaker of the infrastructure team']) {
      await tester.pumpWidget(tile(true, agent: agent));
      expect(tester.getRect(find.text('Meeting')).right, lessThanOrEqualTo(375 - 14));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(tile(false));
    expect(find.text('Meeting'), findsNothing);
    // Large text leaves no room beside the place: a line of its own.
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(tile(true));
    expect(find.text('Meeting'), findsOneWidget);
  });

  test('a renamed session is still a meeting’s', () {
    final row = SessionRow.fromJson({'sessionId': 's', 'title': 'Launch review', 'platform': 'webchat', 'meeting': true});
    expect(row.withTitle('Launch').meeting, isTrue);
  });
}
