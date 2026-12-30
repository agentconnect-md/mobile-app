import 'dart:async';
import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/meetings/notes_follow.dart';
import 'package:agentconnect/core/meetings/transcript.dart';
import 'package:agentconnect/features/artifacts/artifact_body.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/meetings/meeting_notes.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show id, revisionJson;
import 'meeting_fakes.dart';

// What a meeting's page does during the call: the transcript grows and the notes are read again. Time is the tester's.

/// Long enough for what is due at once.
const _blink = Duration(milliseconds: 1);

String _long(String word) => [for (var i = 0; i < 80; i++) '$word $i'].join('\n\n');

/// Files whose text the test hands over.
class _Files extends ArtifactFiles {
  _Files(ApiClient client) : super(client: client, orgId: 'org', artifactId: id, revision: 1);
  Completer<String> answer = Completer();

  @override
  Future<({Uint8List bytes, bool truncated})> head(String path, {int max = maxArtifactTextBytes}) async =>
      (bytes: utf8.encode(await answer.future), truncated: false);
}

void main() {
  setUpAll(() async => (FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'))).load());

  late FakeMeetingApi api;
  late FakeLive call;
  setUp(() {
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    call = FakeLive();
    api = FakeMeetingApi()..transcript = [call];
  });
  tearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));

  group('the growing transcript', () {
    late MeetingTranscript t;
    Future<void> open(WidgetTester tester) async {
      t = MeetingTranscript(client: api, org: 'org', meetingId: meetingId, fetch: call)..active = true;
      await t.load();
      await tester.pump(_blink);
    }

    // The binding looks for timers left over before a tear-down runs.
    void test(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
          await body(tester);
          t.dispose();
        });

    List<String> said() => [for (final i in t.items.whereType<TranscriptLine>()) i.text];
    int links() => api.askedPaths.where((p) => p.endsWith('/transcript')).length;

    test('pages of 500 follow each other with nothing missing or twice', (tester) async {
      for (var i = 1; i <= 1234; i++) {
        call.say('line $i');
      }
      final shown = <int>[];
      t = MeetingTranscript(client: api, org: 'org', meetingId: meetingId, fetch: call)..active = true;
      t.addListener(() => shown.add(t.items.length));
      await t.load();
      for (var i = 0; i < 5; i++) {
        await tester.pump(_blink);
      }
      expect(call.asked, [0, 500, 1000]);
      expect(said(), [for (var i = 1; i <= 1234; i++) 'line $i']);
      expect(shown.where((n) => n > 0), [1235], reason: 'the first pages show together, under their day');
      call.say('line 1235');
      await tester.pump(const Duration(seconds: 2));
      expect(call.asked.last, 1234);
      expect(said().last, 'line 1235');
      expect(said(), hasLength(1235));
    });

    test('a line answered twice shows once, and one said earlier goes to its place', (tester) async {
      call
        ..say('first', at: 1000)
        ..say('third', at: 5000);
      await open(tester);
      call.lines.add({'seq': 2, 'startMs': 5000, 'text': 'third'});
      call.lines.add({'seq': 3, 'startMs': 3000, 'text': 'second', 'speaker': 'Kim'});
      await tester.pump(const Duration(seconds: 2));
      expect(said(), ['first', 'second', 'third']);
    });

    test('nothing is asked while out of sight; coming back reads at once', (tester) async {
      call.say('one');
      await open(tester);
      expect(t.inCall, isTrue);
      t.active = false;
      final before = call.asked.length;
      call.say('two');
      await tester.pump(const Duration(minutes: 20));
      expect(call.asked, hasLength(before));
      t.active = true;
      await tester.pump(_blink);
      expect(said(), ['one', 'two']);
    });

    test('an expired link is asked for again and goes on from the same line', (tester) async {
      call.say('one');
      await open(tester);
      call
        ..sig = 'b'
        ..say('two');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(_blink);
      await tester.pump(_blink);
      expect(links(), 2);
      expect(said(), ['one', 'two']);
      expect(call.asked, [0, 1, 1]);
      expect(t.stalled, isFalse);
    });

    test('failures slow the reads down to one in 30 s, are told after three, and end with the next answer', (tester) async {
      call.say('one');
      await open(tester);
      call.failure = NetworkException();
      final start = call.asked.length;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect((call.asked.length - start, t.stalled), (2, false));
      await tester.pump(const Duration(seconds: 4));
      expect((call.asked.length - start, t.stalled), (3, true));
      expect(said(), ['one'], reason: 'what was read stays');
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(seconds: 30));
      expect(call.asked.length - start, 6);
      await tester.pump(const Duration(seconds: 29));
      expect(call.asked.length - start, 6);
      call
        ..failure = null
        ..say('two');
      await tester.pump(const Duration(seconds: 1));
      expect((said().length, t.stalled), (2, false));
    });

    test('after the call the final transcript replaces the lines, and nothing is asked any more', (tester) async {
      call
        ..say('helo everyone')
        ..over = true;
      await open(tester);
      expect((t.state, t.inCall, t.wasLive), (TranscriptState.live, false, true));
      await tester.pump(const Duration(seconds: 14));
      expect(links(), 1);
      await tester.pump(const Duration(seconds: 1));
      expect(links(), 2, reason: 'not final yet');
      call.finished = [
        {'startMs': 1000, 'endMs': 1900, 'speaker': 'Dana', 'text': 'Hello, everyone.'},
      ];
      await tester.pump(const Duration(seconds: 15));
      await tester.pump(_blink);
      expect((t.state, said().single), (TranscriptState.ready, 'Hello, everyone.'));
      final reads = (links(), call.asked.length, call.files);
      await tester.pump(const Duration(minutes: 5));
      expect((links(), call.asked.length, call.files), reads);
    });

    test('lines that gave way to the final transcript lead to it', (tester) async {
      call.say('one');
      await open(tester);
      call.finished = [
        {'startMs': 1000, 'text': 'One.'},
      ];
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(_blink);
      await tester.pump(_blink);
      expect((t.state, said().single), (TranscriptState.ready, 'One.'));
    });

    test('access taken away ends it', (tester) async {
      call.say('one');
      await open(tester);
      call.failure = SignedFetchException(403);
      api.transcript = [ApiException(404)];
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(_blink);
      await tester.pump(_blink);
      expect(t.state, TranscriptState.hidden);
    });
  });

  testWidgets('newer notes take the place of what is shown, where the reader is', (tester) async {
    api
      ..transcript = [ApiException(404)]
      ..entry = 'notes.md'
      ..entryType = 'text/markdown';
    await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(api), const ArtifactViewer(artifactId: id)));
    for (var i = 0; i < 8; i++) {
      await tester.pump(_blink);
    }
    final body = tester.element(find.byType(ArtifactBody));
    expect(tester.widget<ArtifactBody>(find.byType(ArtifactBody)).revision.summary.number, 3);
    api
      ..latest = 4
      ..kept = [4, 3, 2, 1];
    unawaited(ArtifactCache.of(api, 'org', null).refresh(id));
    for (var i = 0; i < 8; i++) {
      await tester.pump(_blink);
      expect(find.byType(ArtifactBody), findsOneWidget, reason: 'the notes never give way to a spinner');
    }
    expect(tester.widget<ArtifactBody>(find.byType(ArtifactBody)).revision.summary.number, 4);
    expect(tester.element(find.byType(ArtifactBody)), same(body));
    expect(find.textContaining('Updated to'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a text body shows its revision’s text until the next one is read', (tester) async {
    ArtifactRevision rev(int n) => ArtifactRevision.fromJson({
          ...revisionJson(n, entry: 'notes.md', type: 'text/markdown'),
          'artifactId': id,
          'manifest': {
            'entry': 'notes.md',
            'files': [{'path': 'notes.md', 'sha256': 'x', 'bytes': 9, 'mediaType': 'text/markdown'}],
          },
        })!;
    final files = _Files(api);
    Widget body(int n) => wrapArtifactApp(
        FakeArtifactApp(api),
        Scaffold(body: ArtifactBody(revision: rev(n), files: files, onDownload: () {}, onOpenInBrowser: () {})));
    // Reading and highlighting leave the tester's clock: however long they take, [until] is what they end in.
    Future<void> read({Finder? until}) async {
      for (var i = 0; i < (until == null ? 5 : 500); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (until != null && until.evaluate().isNotEmpty) return;
      }
    }

    files.answer.complete(_long('First'));
    await tester.pumpWidget(body(1));
    await read(until: find.byType(ListView));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump();
    final position = tester.state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable))).position;
    final at = position.pixels;
    expect(at, greaterThan(0));
    files.answer = Completer();
    await tester.pumpWidget(body(2));
    await read();
    expect(find.textContaining('First'), findsWidgets);
    files.answer.complete(_long('Second'));
    await read(until: find.textContaining('Second'));
    expect(find.textContaining('First'), findsNothing);
    expect(find.textContaining('Second'), findsWidgets);
    expect(position.pixels, at);

    // A revision that can't be read says so instead of leaving another one's text under its name.
    files.answer = Completer();
    await tester.pumpWidget(body(3));
    files.answer.completeError(SignedFetchException(404));
    await read(until: find.text('Artifact unavailable'));
    expect(find.textContaining('Second'), findsNothing);
    expect(find.text('Artifact unavailable'), findsOneWidget);

    // Nor does a late failure of a revision that was left count against the next one.
    final slow = files.answer = Completer();
    await tester.pumpWidget(body(4));
    await read();
    files.answer = Completer()..complete(_long('Fifth'));
    await tester.pumpWidget(body(5));
    await read(until: find.textContaining('Fifth'));
    slow.completeError(SignedFetchException(404));
    await read();
    expect(find.textContaining('Fifth'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the notes are read every ten seconds in the call and for half an hour after it, only in sight', (tester) async {
    var now = DateTime(2026, 12, 29, 10);
    var reads = 0;
    final f = NotesFollow(() => reads++, now: () => now);
    Future<void> pass(int seconds) async {
      for (var i = 0; i < seconds; i += 10) {
        now = now.add(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 10));
      }
    }

    f.active = true;
    await pass(60);
    expect(reads, 0, reason: 'a finished meeting');
    f.meeting(live: true);
    await pass(60);
    expect(reads, 6);
    f.active = false;
    await pass(60);
    expect(reads, 6);
    f.active = true;
    expect(reads, 7);
    f.meeting(live: false, endedAt: now);
    await pass(29 * 60);
    expect(reads, 7 + 29 * 6);
    await pass(5 * 60);
    expect(reads, lessThanOrEqualTo(7 + 30 * 6));
    f.dispose();
  });

  group('on the page', () {
    var notesRead = 0;
    Future<void> open(WidgetTester tester) async {
      notesRead = 0;
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapArtifactApp(
          FakeArtifactApp(api),
          Scaffold(
              body: MeetingNotes(
                  meetingId: meetingId, notes: const Text('THE NOTES'), fetch: call, onReadNotes: () => notesRead++))));
      for (var i = 0; i < 8; i++) {
        await tester.pump();
      }
      await tester.tap(find.text('Transcript'));
      await tester.pump();
      await tester.pump();
    }

    void test(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) async {
          await body(tester);
          await tester.pumpWidget(const SizedBox());
        });

    // Two seconds go by, and what they brought is laid out.
    Future<void> pass(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
    }

    test('it opens at the newest line and stays with it, unless the reader went up', (tester) async {
      for (var i = 1; i <= 300; i++) {
        call.say('This is line $i, ${'long enough to wrap on a phone, ' * (i % 4)}');
      }
      await open(tester);
      await pass(tester);
      expect(find.text('Meeting in progress'), findsOneWidget);
      expect(inTranscript(find.textContaining('This is line 300,')).hitTestable(), findsOneWidget);
      call.say('The newest one');
      await pass(tester);
      expect(inTranscript(find.text('The newest one')).hitTestable(), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, 1500));
      await tester.pump();
      final position = tester.state<ScrollableState>(find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable))).position;
      final at = position.pixels;
      call.say('Said while reading');
      await pass(tester);
      expect(position.pixels, at);
      expect(inTranscript(find.text('Said while reading')), findsNothing);

      // Back at the end it follows again.
      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await tester.pump();
      call.say('And one more');
      await pass(tester);
      expect(inTranscript(find.text('And one more')).hitTestable(), findsOneWidget);
    });

    test('it says when nothing was said yet and when lines can’t be loaded', (tester) async {
      await open(tester);
      expect(find.text('Nothing said yet'), findsOneWidget);
      call.failure = NetworkException();
      for (var i = 0; i < 5; i++) {
        await pass(tester);
      }
      expect(find.textContaining('Couldn’t load new transcript lines'), findsOneWidget);
    });

    test('in the background nothing is read; the notes are read again with the call and after it', (tester) async {
      call.say('one');
      await open(tester);
      await tester.pump(const Duration(seconds: 10));
      expect(notesRead, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final asked = call.asked.length;
      await tester.pump(const Duration(minutes: 3));
      expect((call.asked.length, notesRead), (asked, 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect((call.asked.length, notesRead), (asked + 1, 2));

      api.recording = {'state': 'ended', 'endedAt': DateTime.now().toUtc().toIso8601String()};
      call.finished = transcriptSegments;
      await pass(tester);
      expect(find.text('Meeting in progress'), findsNothing);
      final before = notesRead;
      await tester.pump(const Duration(seconds: 10));
      expect(notesRead, before + 1, reason: 'the agent goes over the notes once more');
    });

    test('a page covered by another reads nothing', (tester) async {
      call.say('one');
      await open(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(PageRouteBuilder<void>(
          transitionDuration: Duration.zero, pageBuilder: (_, _, _) => const Scaffold(body: Text('over it'))));
      await tester.pump();
      await tester.pump();
      final asked = call.asked.length;
      await tester.pump(const Duration(seconds: 30));
      expect((call.asked.length, notesRead), (asked, notesRead));
      nav.pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(call.asked.length, greaterThan(asked));
    });
  });
}
