import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/meetings/player.dart';
import 'package:agentconnect/core/meetings/recording.dart';
import 'package:agentconnect/core/meetings/screen_player.dart';
import 'package:agentconnect/core/meetings/shared_screens.dart';
import 'package:agentconnect/features/meetings/meeting_notes.dart';
import 'package:agentconnect/features/meetings/screen_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'meeting_fakes.dart';
import 'meeting_player_test.dart' show FakeControls, FakeEngine, FakeFiles, part, rec;

Map<String, Object?> screen(int share, int from, int to, {String? by = 'Dana', int part = 1, String sig = 'a', String until = '2099-01-01T00:00:00.000Z'}) => {
      'part': part,
      'share': share,
      'presenter': by,
      'startMs': from,
      'endMs': to,
      'contentType': 'video/webm',
      'bytes': 24 * 1024 * 1024,
      'url': 'https://meet.example.test/f/s$part-$share-$from?sig=$sig',
      'expiresAt': until,
    };

Map<String, Object?> withScreens(List<Object?> parts, List<Object?> screens, {bool partial = false}) =>
    rec(parts, {'screens': {'partial': partial, 'files': screens}});

/// The page, played by the test.
class FakePage implements ScreenPage {
  FakePage(this.tell, this.plays);
  final void Function(ScreenEvent) tell;
  final bool Function(String type) plays;
  final log = <String>[];
  bool disposed = false;

  @override
  Future<bool> canPlay(String type) async {
    log.add('can ${type.split('"')[1]}');
    return plays(type);
  }

  @override
  Future<void> open(Uri url) async => log.add('open ${url.pathSegments.last} ${url.query}');
  @override
  Future<void> follow(Duration at, {required bool playing, required double speed}) async =>
      log.add('${playing ? 'play' : 'rest'} ${at.inMilliseconds} $speed');
  @override
  Future<void> clear() async => log.add('clear');
  @override
  Widget view() => const Text('PICTURE');
  @override
  void dispose() => disposed = true;
}

/// Files whose first bytes name their codec; [refuse] answers 403 to links with that signature.
class Codecs extends FakeSignedFetch {
  Codecs([this.codec = 'V_VP9']) : super(FakeSignedFetch.transcript().answers);
  String codec;
  String? refuse;
  int asked = 0;
  Completer<void>? hold;

  @override
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async {
    if (!url.pathSegments.last.startsWith('s')) return super.head(url, max);
    asked++;
    await hold?.future;
    if (url.query == refuse) throw SignedFetchException(403);
    return (bytes: utf8.encode('\u0001$codec\u0002'), truncated: true);
  }
}

void main() {
  group('what was shared', () {
    List<ScreenShare> of(List<Object?> files, [int part = 1]) =>
        sharesOf(MeetingRecording.fromJson(withScreens(const [], files)).screens, part);

    test('files of one share in time order, a short cut between them bridged and a long one not', () {
      final [s] = of([screen(1, 600400, 900000), screen(1, 0, 600000), screen(1, 950000, 960000)]);
      expect([s.startMs, s.endMs], [0, 960000]);
      expect([for (final t in [0, 599999, 600200, 600400, 899999, 920000, 950000, 960000]) s.fileAt(t)?.startMs],
          [0, 0, 0, 600400, 600400, null, 950000, null]);
    });

    test('a part has its own shares; those of one name are numbered only when two are on at once', () {
      final files = [screen(1, 0, 60000), screen(2, 30000, 90000), screen(3, 40000, 50000, by: 'Kim'), screen(1, 0, 9000, part: 2)];
      final shares = of(files);
      expect([for (final s in shares) (s.key, shareNumber(shares, s))], [('1:1', 1), ('1:2', 2), ('1:3', null)]);
      expect(of(files, 2), hasLength(1));
      final after = of([screen(1, 0, 60000), screen(2, 60000, 90000)]);
      expect(shareNumber(after, after.last), isNull);
    });

    test('an older server, and an entry that makes no sense, leave them out', () {
      expect(MeetingRecording.fromJson(rec([part(1)])).screens, isEmpty);
      expect(of([{...screen(1, 0, 9)}..remove('endMs'), {...screen(1, 0, 9), 'url': 'file:///x'}, null, 7]), isEmpty);
    });

    test('the format is read from the file’s first bytes', () {
      String? type(String s) => webmTypeOf(utf8.encode(s));
      expect(type('…V_AV1…'), contains('av01'));
      expect(type('…V_VP9…'), contains('vp9'));
      expect(type('…'), isNull);
    });
  });

  test('the page asks for nothing but the video, and says where from to nobody', () {
    expect(screenPageHtml, contains("default-src 'none'"));
    expect(screenPageHtml, contains('content="no-referrer"'));
    expect(screenPageHtml, contains('<video muted '));
  });

  late FakeMeetingApi api;
  late FakeEngine engine;
  late Codecs codecs;
  late Directory dir;
  late List<FakePage> pages;
  late bool Function(String) plays;

  setUp(() {
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    dir = Directory.systemTemp.createTempSync('screens-test-');
    codecs = Codecs();
    pages = [];
    plays = (_) => true;
    api = FakeMeetingApi()
      ..recording = withScreens([part(1, from: 0, to: 1800000)], [screen(1, 60000, 660000), screen(1, 660000, 900000)]);
  });
  tearDown(() => dir.existsSync() ? dir.deleteSync(recursive: true) : null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(375, 667), double text = 1}) async {
    engine = FakeEngine(tester.binding.clock.now);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(api, consoleOrigin: 'https://console.example.test'),
      Scaffold(
        body: MeetingNotes(
          meetingId: meetingId,
          fetch: codecs,
          notes: const Center(child: Text('THE NOTES')),
          newPlayer: (client, org, id) => MeetingPlayer(
            client: client,
            org: org,
            meetingId: id,
            fetch: FakeFiles(),
            engine: () => engine,
            controls: FakeControls(),
            caf: false,
            folder: () async => dir..createSync(recursive: true),
          ),
          newPage: (tell) {
            final p = FakePage(tell, plays);
            pages.add(p);
            return p;
          },
        ),
      ),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    expect(pages.every((p) => p.disposed), isTrue);
  }

  final picture = find.text('PICTURE');

  testWidgets('nothing is fetched before Show, which goes to the next one', (tester) async {
    await open(tester);
    expect(find.text('Shared screen 1:00 – 15:00'), findsOneWidget);
    expect(picture, findsNothing);
    expect([codecs.asked, pages.length], [0, 0]);

    await tester.tap(find.text('Show'));
    await settle(tester);
    expect(find.text('Dana’s screen · 24 MB'), findsOneWidget);
    expect(find.text('1:00 / 30:00'), findsOneWidget);
    expect(picture, findsOneWidget);
    expect(find.text('Loading…'), findsOneWidget);
    expect(pages.single.log.take(3), ['can vp9', 'open s1-1-60000 sig=a', 'rest 0 1.0']);
    pages.single.tell(ScreenEvent.shown);
    await settle(tester);
    expect(find.text('Loading…'), findsNothing);
    await close(tester);
  });

  testWidgets('it follows the sound, over to the next file and until the share ends', (tester) async {
    await open(tester);
    await tester.tap(find.text('Show'));
    await settle(tester);
    final page = pages.single;
    page.log.clear();
    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    expect(page.log.last, startsWith('play '));
    await tester.tap(find.text('1×'));
    await settle(tester);
    await tester.tap(find.text('2×').last);
    await settle(tester);
    expect(page.log.last, endsWith(' 2.0'));

    page.log.clear();
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(659000);
    await settle(tester);
    expect(int.parse(page.log.last.split(' ')[1]), inInclusiveRange(599000, 600000));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(page.log, contains('open s1-1-660000 sig=a'));
    expect(page.log.where((x) => x.startsWith('can')), isEmpty, reason: 'the format was asked about once');

    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(899500);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(picture, findsNothing);
    expect(page.disposed, isTrue);
    expect(engine.playing, isTrue, reason: 'the sound goes on');
    // Back in it, the picture comes by itself.
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(120000);
    await settle(tester);
    expect(picture, findsOneWidget);
    await tester.tap(find.byTooltip('Hide shared screen'));
    await settle(tester);
    expect(picture, findsNothing);
    expect(engine.playing, isTrue);
    await close(tester);
  });

  testWidgets('out of sight the picture rests and the sound goes on', (tester) async {
    await open(tester);
    await tester.tap(find.text('Show'));
    await settle(tester);
    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(pages.single.log.last, startsWith('rest '));
    expect(engine.playing, isTrue);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(pages.single.log.last, startsWith('play '));
    await tester.pump();
    await close(tester);
  });

  testWidgets('of two at once the newer shows, and the other can be chosen until it ends', (tester) async {
    api.recording = withScreens([part(1, from: 0, to: 1800000)], [screen(1, 0, 600000), screen(2, 0, 300000, by: 'Kim')]);
    await open(tester);
    expect(find.text('Kim’s screen · 24 MB'), findsOneWidget);
    await tester.tap(find.text('Kim’s screen · 24 MB'));
    await settle(tester);
    await tester.tap(find.text('Dana’s screen'));
    await settle(tester);
    expect(find.text('Dana’s screen · 24 MB'), findsOneWidget);

    // Kim's picture is gone as soon as Dana's is asked for, and isn't told Dana's time.
    await tester.tap(find.text('Show'));
    await settle(tester);
    pages.single.tell(ScreenEvent.shown);
    pages.single.log.clear();
    codecs.hold = Completer();
    await tester.tap(find.text('Dana’s screen · 24 MB'));
    await settle(tester);
    await tester.tap(find.text('Kim’s screen'));
    await settle(tester);
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(20000);
    await settle(tester);
    expect(find.text('Loading…'), findsOneWidget);
    expect(pages.single.log, ['clear']);
    codecs.hold!.complete();
    await settle(tester);
    expect(pages.single.log, ['clear', 'open s1-2-0 sig=a', 'rest 20000 1.0']);
    await close(tester);
  });

  for (final (platform, says, browser) in [
    (TargetPlatform.macOS, 'this Mac can’t play this video’s format (AV1)', true),
    (TargetPlatform.iOS, 'in the app or in a browser', false),
    (TargetPlatform.android, 'this device can’t play', true),
  ]) {
    testWidgets('${platform.name}: a format it can’t play is said, the sound goes on, the browser is offered where it may help',
        (tester) async {
      codecs.codec = 'V_AV1';
      plays = (type) => !type.contains('av01');
      debugDefaultTargetPlatformOverride = platform;
      try {
        await open(tester);
        await tester.tap(find.text('Show'));
        await settle(tester);
        expect(find.textContaining(says), findsOneWidget);
        expect(find.text('Watch in browser'), browser ? findsOneWidget : findsNothing);
        expect(find.byTooltip('Watch in browser'), findsNothing);
        expect(picture, findsNothing);
        expect(find.byTooltip('Enlarge'), findsNothing);
        expect(pages.single.log, ['can av01.0.08M.08'], reason: 'nothing is downloaded for it');
        await tester.tap(find.byTooltip('Play'));
        await settle(tester);
        expect(engine.playing, isTrue, reason: '${engine.log}');
        // The next file isn't tried either.
        tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(700000);
        await settle(tester);
        expect(find.textContaining(says), findsOneWidget);
        expect(pages, hasLength(1));
        await close(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('an expired link is renewed once; then it can be tried again', (tester) async {
    codecs.refuse = 'sig=a';
    await open(tester);
    api.recording = withScreens([part(1, from: 0, to: 1800000)], [screen(1, 60000, 660000, sig: 'b')]);
    await tester.tap(find.text('Show'));
    await settle(tester);
    expect(pages.single.log, contains('open s1-1-60000 sig=b'));
    pages.single.tell(ScreenEvent.shown);

    // It fails later: a new link, in a new page.
    api.recording = withScreens([part(1, from: 0, to: 1800000)], [screen(1, 60000, 660000, sig: 'c')]);
    pages.single.tell(ScreenEvent.failed);
    await settle(tester);
    expect([for (final p in pages) p.disposed], [true, false]);
    expect(pages.last.log, contains('open s1-1-60000 sig=c'));
    pages.last.tell(ScreenEvent.failed);
    await settle(tester);
    expect(find.text('Couldn’t play the shared screen recording.'), findsOneWidget);
    expect(picture, findsNothing);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(picture, findsOneWidget);
    expect(pages, hasLength(3));
    await close(tester);
  });

  testWidgets('Android reads as it plays, so its link is renewed in time; not while nobody looks', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      String soon(int minutes) => DateTime.now().add(Duration(minutes: minutes)).toUtc().toIso8601String();
      Object with_(String sig) =>
          withScreens([part(1, from: 0, to: 1800000)], [screen(1, 60000, 660000, sig: sig, until: soon(15))]);
      api.recording = with_('a');
      await open(tester);
      await tester.tap(find.text('Show'));
      await settle(tester);
      api.recording = with_('b');
      await tester.pump(const Duration(minutes: 13));
      expect(pages.single.log, isNot(contains('open s1-1-60000 sig=b')));
      await tester.pump(const Duration(minutes: 1, seconds: 5));
      await settle(tester);
      expect(pages.single.log, contains('open s1-1-60000 sig=b'));

      api.recording = with_('c');
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump(const Duration(minutes: 30));
      expect(pages.single.log, isNot(contains('open s1-1-60000 sig=c')));
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await settle(tester);
      expect(pages.single.log, contains('open s1-1-60000 sig=c'));
      await close(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('enlarged it covers the page with the same picture and sound; a tap puts the rest away', (tester) async {
    await open(tester);
    await tester.tap(find.text('Show'));
    await settle(tester);
    pages.single.tell(ScreenEvent.shown);
    await settle(tester);
    await tester.tap(find.byTooltip('Enlarge'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('THE NOTES'), findsNothing);
    expect(picture, findsOneWidget);
    expect(pages, hasLength(1));
    await tester.tap(find.byTooltip('Play'));
    await settle(tester);
    expect(pages.single.log.last, startsWith('play '));
    pages.single.tell(ScreenEvent.tapped);
    await settle(tester);
    expect(find.byTooltip('Close'), findsNothing);
    pages.single.tell(ScreenEvent.tapped);
    await settle(tester);
    // The share ends: it says so, and there is a way out.
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(1000000);
    await settle(tester);
    expect(find.text('No screen is shared at this moment.'), findsOneWidget);
    tester.widget<Slider>(find.byType(Slider)).onChangeEnd!(100000);
    await settle(tester);
    await tester.tap(find.byTooltip('Close'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('PICTURE', skipOffstage: false).evaluate().length, lessThan(2),
          reason: 'Android can’t have it in two places');
    }
    await tester.pump();
    expect(find.text('THE NOTES'), findsOneWidget);
    expect(picture, findsOneWidget);
    await close(tester);
  });

  testWidgets('a recording deleted while its picture is enlarged says so, with a way out', (tester) async {
    await open(tester);
    await tester.tap(find.text('Show'));
    await settle(tester);
    await tester.tap(find.byTooltip('Enlarge'));
    await settle(tester);
    api.recording = ApiException(410);
    pages.single.tell(ScreenEvent.failed);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('No recording available. It was deleted or wasn’t recorded.'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('THE NOTES'), findsOneWidget);
    await close(tester);
  });

  testWidgets('says that some of it is missing, or that there is no sound to go with it', (tester) async {
    api.recording = withScreens([part(1, from: 0, to: 1800000)], [screen(1, 0, 600000)], partial: true);
    await open(tester);
    expect(find.text('Part of a shared screen recording is missing.'), findsOneWidget);
    await close(tester);
    api.recording = withScreens([], [screen(1, 0, 600000)]);
    await open(tester);
    expect(find.textContaining('Audio for this meeting is missing.'), findsOneWidget);
    expect(find.text('Watch in browser'), findsOneWidget);
    await close(tester);
  });

  testWidgets('fits narrow, low and large-text windows', (tester) async {
    api.recording = withScreens([part(1, from: 0, to: 1800000), part(2, from: 1800000, to: 1900000)],
        [screen(1, 0, 600000, by: 'Somebody With A Very Long Name Indeed'), screen(2, 0, 600000)]);
    for (final (size, text) in [
      (const Size(375, 611), 1.0),
      (const Size(375, 611), 2.6),
      (const Size(667, 331), 1.0),
      (const Size(667, 331), 2.0),
      (const Size(1000, 600), 1.0),
    ]) {
      await open(tester, size: size, text: text);
      await tester.ensureVisible(find.text('Show'));
      await tester.tap(find.text('Show'));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: '$size $text');
      if (size.height < 480) {
        expect(find.byTooltip('Close'), findsOneWidget, reason: 'a phone on its side shows it enlarged');
      }
      await close(tester);
      pages.clear();
    }
  });
}
