import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/meetings/player.dart';
import 'package:agentconnect/features/meetings/meeting_notes.dart';
import 'package:agentconnect/features/meetings/recording_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'meeting_fakes.dart';
import 'meeting_player_test.dart' show FakeControls, FakeEngine, FakeFiles, part, rec;

/// The recording's bar and the play buttons in the transcript.
void main() {
  late FakeMeetingApi api;
  late FakeFiles files;
  late FakeEngine engine;
  late Directory dir;

  setUp(() {
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    dir = Directory.systemTemp.createTempSync('recording-test-');
    api = FakeMeetingApi()..recording = rec([part(1, from: 0, to: 1800000)]);
    files = FakeFiles();
  });
  tearDown(() => dir.existsSync() ? dir.deleteSync(recursive: true) : null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> open(WidgetTester tester, {SignedFetch? transcript, Size size = const Size(375, 667), double text = 1}) async {
    engine = FakeEngine(tester.binding.clock.now);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(api),
      Scaffold(
        body: MeetingNotes(
          meetingId: meetingId,
          title: 'Launch review',
          fetch: transcript ?? FakeSignedFetch.transcript(),
          notes: const Center(child: Text('THE NOTES')),
          newPlayer: (client, org, id) => MeetingPlayer(
            client: client,
            org: org,
            meetingId: id,
            fetch: files,
            engine: () => engine,
            controls: FakeControls(),
            caf: false,
            folder: () async => dir,
          ),
        ),
      ),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }

  final bar = find.byType(RecordingBar);
  Finder inBar(Finder f) => find.descendant(of: bar, matching: f);

  testWidgets('plays under the notes and the transcript, with time and speed', (tester) async {
    await open(tester);
    expect(find.text('THE NOTES'), findsOneWidget);
    expect(inBar(find.text('0:00 / 30:00')), findsOneWidget);
    expect(inBar(find.textContaining('Part')), findsNothing, reason: 'one part needs no choice');
    expect(files.fetched, isEmpty, reason: 'nothing is downloaded before it is asked for');

    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 65));
    await tester.pump(const Duration(milliseconds: 200));
    expect(inBar(find.text('1:05 / 30:00')), findsOneWidget);
    expect(find.byTooltip('Pause'), findsOneWidget);

    await tester.tap(find.text('Transcript'));
    await settle(tester);
    expect(bar, findsOneWidget);
    await tester.tap(find.text('1×'));
    await settle(tester);
    await tester.tap(find.text('1.5×').last);
    await settle(tester);
    expect(inBar(find.text('1.5×')), findsOneWidget);
    await tester.tap(inBar(find.byTooltip('Pause')));
    await settle(tester);
    expect(engine.playing, isFalse);
    await close(tester);
  });

  testWidgets('a line plays from the transcript; chat and unrecorded lines have no button', (tester) async {
    api.recording = rec([part(1, from: 0, to: 1800000, sound: [[0, 4500], [300000, 1800000]])]);
    await open(tester);
    await tester.tap(find.text('Transcript'));
    await settle(tester);
    final lines = inTranscript(find.byType(IconButton));
    expect(lines, findsOneWidget);
    expect(inTranscript(find.text('No audio')), findsOneWidget, reason: 'said with audio switched off');
    await tester.tap(lines);
    await settle(tester);
    expect(engine.log, ['open 1 0', 'play 0']);
    expect(inTranscript(find.byTooltip('Pause')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(engine.playing, isFalse, reason: 'it stops at the line’s end');
    expect(inTranscript(find.byTooltip('Pause')), findsNothing);
    await close(tester);
  });

  testWidgets('another part is chosen from a list', (tester) async {
    api.recording = rec([part(1, from: 0, to: 60000), part(2, from: 90000, to: 210000)]);
    await open(tester);
    await tester.tap(find.text('Part 1'));
    await settle(tester);
    await tester.tap(find.text('Part 2 · 2:00'));
    await settle(tester);
    expect(find.text('Part 2'), findsOneWidget);
    expect(inBar(find.text('0:00 / 2:00')), findsOneWidget);
    await close(tester);
  });

  testWidgets('says why there is nothing to play, and nothing where it isn’t this person’s to hear', (tester) async {
    for (final (Object answer, String? says) in [
      (rec([], {'audioKept': false}), 'This meeting was transcribed only; no audio was saved.'),
      (rec([]), 'No recording available. It was deleted or wasn’t recorded.'),
      (rec([], {'preparing': true}), 'The recording is still being prepared.'),
      (ApiException(410), 'No recording available. It was deleted or wasn’t recorded.'),
      (rec([part(1, from: 0, to: 60000, sound: [])]), 'This recording has no audio.'),
      (rec([part(1, from: 0, to: 60000)], {'partial': true}),
          'Part of the recording is missing because the notetaker’s browser stopped during the call.'),
      (ApiException(503), 'Couldn’t load the recording.'),
      (ApiException(404), null),
    ]) {
      api.recording = answer;
      await open(tester);
      says == null
          ? expect(inBar(find.byType(Text)), findsNothing)
          : expect(inBar(find.text(says)), findsOneWidget, reason: '$answer');
      await close(tester);
    }
  });

  testWidgets('a recording that failed to load, or to play, can be tried again', (tester) async {
    api.recording = NetworkException();
    await open(tester);
    api.recording = rec([part(1, from: 0, to: 60000)]);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    engine.broken = true;
    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    expect(find.text('Couldn’t play the recording.'), findsOneWidget);
    engine.broken = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(engine.playing, isTrue);
    await close(tester);
  });

  testWidgets('no bar during the call', (tester) async {
    final call = FakeLive()..say('Morning, everyone.');
    api.transcript = [call];
    await open(tester, transcript: call);
    expect(bar, findsNothing);
    expect(api.askedPaths.where((p) => p.endsWith('/recording')), isEmpty);
    await close(tester);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('fits a narrow window with large text on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      api.recording = rec([
        part(1, from: 0, to: 7500000, sound: [[60000, 7500000]]),
        part(2, from: 7600000, to: 9000000),
      ], {'partial': true});
      for (final text in [1.0, 2.0, 3.1]) {
        await open(tester, text: text);
        expect(tester.takeException(), isNull, reason: 'text $text');
        final play = tester.getSize(inBar(find.byTooltip('Play')));
        if (platform != TargetPlatform.macOS) {
          expect(play.width, greaterThanOrEqualTo(44));
          expect(play.height, greaterThanOrEqualTo(44));
        }
        await close(tester);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
