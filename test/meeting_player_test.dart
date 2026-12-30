import 'dart:async';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/meetings/audio_engine.dart';
import 'package:agentconnect/core/meetings/playback_controls.dart';
import 'package:agentconnect/core/meetings/player.dart';
import 'package:agentconnect/core/meetings/recording.dart';
import 'package:agentconnect/core/meetings/transcript.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'meeting_fakes.dart';

Map<String, Object?> part(int n, {int? from, int? to, List<List<int>>? sound, String sig = 'a'}) => {
      'part': n,
      'startMs': from,
      'endMs': to,
      'contentType': 'audio/ogg',
      'bytes': 1000,
      'url': 'https://meet.example.test/f/p$n?sig=$sig',
      'expiresAt': '2026-12-29T10:15:00.000Z',
      if (sound != null) 'sound': [for (final s in sound) {'startMs': s[0], 'endMs': s[1]}],
    };

Map<String, Object?> rec(List<Object?> files, [Map<String, Object?> more = const {}]) =>
    {'meetingId': meetingId, 'state': 'ended', 'record': 'audio', 'audioKept': true, 'kept': true, 'partial': false, 'files': files, ...more};

/// Plays on the test's clock.
class FakeEngine implements AudioEngine {
  FakeEngine(this.now);
  final DateTime Function() now;
  final _changes = StreamController<void>.broadcast();
  final log = <String>[];
  Duration length = const Duration(minutes: 30);
  bool broken = false;
  File? file;
  Duration _at = Duration.zero;
  DateTime? _since;
  double _speed = 1;

  @override
  Duration get position {
    final since = _since;
    final at = since == null ? _at : _at + now().difference(since) * _speed;
    return at > length ? length : at;
  }

  void _hold(void Function() f) {
    _at = position;
    if (_since != null) _since = now();
    f();
  }

  @override
  bool get ended => file != null && position >= length;
  @override
  bool get playing => _since != null && !ended;
  @override
  Stream<void> get changes => _changes.stream;
  @override
  Future<Duration?> open(File file, {Duration at = Duration.zero}) async {
    log.add('open ${file.uri.pathSegments.last.split('-')[1]} ${at.inMilliseconds}');
    if (broken) throw Exception('no such sound');
    this.file = file;
    _since = null;
    _at = at;
    return length;
  }

  @override
  Future<void> play() async {
    log.add('play ${position.inMilliseconds}');
    _since = now();
    _changes.add(null);
  }

  @override
  Future<void> pause() async {
    if (_since == null) return;
    log.add('pause ${position.inMilliseconds}');
    _hold(() => _since = null);
    _changes.add(null);
  }

  @override
  Future<void> seek(Duration to) async {
    log.add('seek ${to.inMilliseconds}');
    _hold(() => _at = to);
  }

  @override
  Future<void> setSpeed(double speed) async => _hold(() => _speed = speed);

  /// It has played to the end by itself.
  void finish() => _changes.add(null);

  @override
  Future<void> dispose() async => log.add('dispose');
}

/// Files that arrive when the test says so.
class FakeFiles extends SignedFetch {
  final fetched = <String>[];
  Map<String, int> refuse = {};
  Completer<void>? hold;

  @override
  Future<int> toFile(Uri url, File dest, {void Function(int received, int? total)? onProgress, Future<void>? cancel}) async {
    fetched.add('${url.pathSegments.last}?${url.query}');
    if (refuse[url.query] case final status?) throw SignedFetchException(status);
    var cancelled = false;
    unawaited(cancel?.then((_) => cancelled = true));
    if (hold case final h?) await Future.any([h.future, ?cancel]);
    if (cancelled) throw const DownloadCancelled();
    dest.writeAsStringSync('sound');
    return 5;
  }
}

class FakeControls extends PlaybackControls {
  final shown = <NowPlaying>[];
  PlaybackCommands? owner;
  @override
  Future<void> show(PlaybackCommands owner, NowPlaying now) async {
    this.owner = owner;
    shown.add(now);
  }

  @override
  Future<void> hide(PlaybackCommands owner) async => this.owner = null;
}

TranscriptLine said(int from, int to, {bool chat = false}) =>
    TranscriptLine(DateTime(2026), text: 'x', startMs: from, endMs: to, chat: chat);

void main() {
  group('where a line is in the recording', () {
    MeetingRecording of(List<Object?> files, [Map<String, Object?> more = const {}]) =>
        MeetingRecording.fromJson(rec(files, more));
    (int, int, int)? span(MeetingRecording r, int from, int to) => switch (r.spanOf(from, to)) {
          null => null,
          final s => (s.part.part, s.from.inMilliseconds, s.to.inMilliseconds),
        };

    test('a little wider than it was said, and wider still late in a long part', () {
      final r = of([part(1, from: 0, to: 3600000)]);
      expect(span(r, 60000, 64000), (1, 59700, 64306));
      expect(span(r, 100, 900), (1, 0, 1200));
      expect(span(r, 3540000, 3545000), (1, 3539700, 3545654), reason: 'an hour in, the file has fallen behind');
    });

    test('each part counts from its own start; between two parts there is nothing', () {
      final r = of([part(1, from: 0, to: 60000), part(2, from: 90000, to: 200000)]);
      expect(span(r, 95000, 96000), (2, 4700, 6300));
      expect(span(r, 70000, 71000), isNull);
      expect(r.saidWhileOff(70000, 71000), isFalse, reason: 'not recorded is not switched off');
      expect(span(r, 200000, 201000), isNull);
    });

    test('where two parts overlap the later one has it, and only a sole part may leave its start out', () {
      expect(span(of([part(1, from: 0, to: 60000), part(2, from: 50000, to: 90000)]), 55000, 56000)?.$1, 2);
      expect(span(of([part(1)]), 5000, 6000), (1, 4700, 6300));
      expect(span(of([part(1), part(2, from: 60000)]), 5000, 6000), isNull);
    });

    test('what was said while audio was off has no sound, and says so', () {
      final r = of([part(1, from: 0, to: 60000, sound: [[10000, 20000], [40000, 60000]])]);
      expect(span(r, 25000, 26000), isNull);
      expect(r.saidWhileOff(25000, 26000), isTrue);
      expect(span(r, 19000, 26000), isNotNull);
      expect(r.saidWhileOff(19000, 26000), isFalse);
      expect(r.parts.single.silences(), [(startMs: 0, endMs: 10000), (startMs: 20000, endMs: 40000)]);
      expect(r.silent, isFalse);
      expect(of([part(1, from: 0, to: 60000, sound: [])]).silent, isTrue);
      expect(of([part(1, from: 0, to: 60000, sound: [[500, 60000]])]).parts.single.silences(), isEmpty);
    });

    test('transcribed only, told by audioKept or by an older service’s record', () {
      expect(of([], {'audioKept': false}).transcribedOnly, isTrue);
      expect(of([], {'audioKept': false, 'state': 'in_call'}).transcribedOnly, isFalse);
      expect(of([], {'audioKept': null, 'record': 'none'}).transcribedOnly, isTrue);
      expect(of([], {'audioKept': false, 'preparing': true}).transcribedOnly, isFalse);
      expect(of([part(1)], {'audioKept': false}).transcribedOnly, isFalse);
    });

    test('a file without a usable link is left out', () {
      expect(of([part(1), {...part(2), 'url': 'file:///etc'}, null, {'part': 3}]).parts.map((p) => p.part), [1]);
    });
  });

  group('playing', () {
    late FakeMeetingApi api;
    late FakeFiles files;
    late FakeEngine engine;
    late FakeControls controls;
    late MeetingPlayer player;

    void run(void Function(FakeAsync clock) body, {List<Object?>? parts}) => fakeAsync((clock) {
          api = FakeMeetingApi()..recording = rec(parts ?? [part(1, from: 0, to: 1800000), part(2, from: 1900000, to: 3700000)]);
          files = FakeFiles();
          engine = FakeEngine(() => clock.getClock(DateTime(2026)).now());
          controls = FakeControls();
          player = MeetingPlayer(
              client: api, org: 'org', meetingId: meetingId, fetch: files, engine: () => engine, controls: controls, caf: false,
              folder: () async => Directory.systemTemp.createTempSync('player-test-'));
          player.load();
          clock.flushMicrotasks();
          body(clock);
          player.dispose();
          clock.flushMicrotasks();
        });

    test('nothing is fetched until it is wanted; then it plays, pauses and goes on', () => run((clock) {
          expect((player.state, player.length), (RecordingState.ready, const Duration(minutes: 30)));
          expect(files.fetched, isEmpty);
          files.hold = Completer();
          player.toggle();
          clock.flushMicrotasks();
          expect((player.loading, player.playing), (true, false));
          files.hold!.complete();
          clock.flushMicrotasks();
          expect((player.loading, player.playing), (false, true));
          clock.elapse(const Duration(seconds: 90));
          player.toggle();
          clock.flushMicrotasks();
          expect((player.playing, player.position), (false, const Duration(seconds: 90)));
          player.toggle();
          clock.flushMicrotasks();
          expect(engine.log, ['open 1 0', 'play 0', 'pause 90000', 'play 90000']);
          expect(files.fetched, ['p1?sig=a'], reason: 'the file is fetched once');
        }));

    test('one line plays from its start to its end, also late in a long part and at double speed', () => run((clock) {
          final line = said(1700000, 1710000);
          player.setSpeed(2);
          player.toggleLine(line);
          clock.flushMicrotasks();
          expect(engine.log, ['open 1 1699700', 'play 1699700']);
          expect(player.line, same(line));
          clock.elapse(const Duration(seconds: 5));
          expect(player.playing, isTrue);
          clock.elapse(const Duration(milliseconds: 500));
          expect((player.playing, player.line), (false, null));
          expect(player.position.inMilliseconds, inInclusiveRange(1710471, 1710480));
          // The bar goes on from there.
          player.toggle();
          clock.elapse(const Duration(seconds: 20));
          expect(player.playing, isTrue);
        }));

    test('a paused line goes on to its end; another line, or a jump, ends it', () => run((clock) {
          final a = said(10000, 20000);
          final b = said(30000, 31000);
          player.toggleLine(a);
          clock.elapse(const Duration(seconds: 3));
          player.toggleLine(a);
          clock.elapse(const Duration(minutes: 1));
          expect((player.playing, identical(player.line, a), player.position.inMilliseconds), (false, true, 12700));
          player.toggleLine(a);
          clock.elapse(const Duration(seconds: 8));
          expect((player.playing, player.line), (false, null));
          player.toggleLine(a);
          clock.elapse(const Duration(seconds: 1));
          player.toggleLine(b);
          clock.flushMicrotasks();
          expect((identical(player.line, b), player.position.inMilliseconds), (true, 29700));
          player.seek(const Duration(minutes: 5));
          clock.elapse(const Duration(minutes: 1));
          expect((player.playing, player.line, player.position), (true, null, const Duration(minutes: 6)));
        }));

    test('a line in another part opens that one; each part keeps its place', () => run((clock) {
          player.toggle();
          clock.elapse(const Duration(seconds: 10));
          player.toggleLine(said(1910000, 1911000));
          clock.elapse(const Duration(seconds: 5));
          expect((player.part!.part, player.playing), (2, false));
          player.show(player.recording!.parts.first);
          expect(player.position, const Duration(seconds: 10));
          player.toggle();
          clock.flushMicrotasks();
          expect(engine.log.skip(2), ['pause 10000', 'open 2 9700', 'play 9700', 'pause 11301', 'open 1 10000', 'play 10000']);
        }));

    test('a tap while it loads takes it back, and the last thing asked for wins', () => run((clock) {
          files.hold = Completer();
          player.toggle();
          clock.flushMicrotasks();
          player.toggle();
          files.hold!.complete();
          clock.flushMicrotasks();
          expect((player.playing, player.loading), (false, false));

          files.hold = Completer();
          player.toggleLine(said(1910000, 1911000));
          clock.flushMicrotasks();
          player.show(player.recording!.parts.first);
          player.toggle();
          clock.flushMicrotasks();
          files.hold!.complete();
          clock.flushMicrotasks();
          expect((player.part!.part, player.playing), (1, true));
          expect(engine.log.where((l) => l.startsWith('open 2')), isEmpty);
        }));

    test('at its end it stops and starts over', () => run((clock) {
          player.toggle();
          clock.elapse(const Duration(minutes: 30));
          engine.finish();
          clock.flushMicrotasks();
          expect(player.playing, isFalse);
          player.toggle();
          clock.elapse(const Duration(seconds: 1));
          expect((player.playing, player.position), (true, const Duration(seconds: 1)));
        }));

    test('a part played to its end leaves the next one its place', () => run((clock) {
          player.toggle();
          clock.elapse(const Duration(minutes: 31));
          engine.finish();
          clock.flushMicrotasks();
          expect((engine.ended, player.playing), (true, false));
          player.show(player.recording!.parts.last);
          player.seek(const Duration(minutes: 1));
          player.toggle();
          clock.flushMicrotasks();
          expect(engine.log.last, 'play 60000');
        }, parts: [part(1, from: 0, to: 1800000), part(2, from: 1900000, to: 3700000)]));

    test('one in the making that was deleted is not asked for again', () => run((clock) {
          api.recording = rec([], {'preparing': true});
          player.load();
          player.active = true;
          clock.flushMicrotasks();
          api.recording = ApiException(410);
          clock.elapse(const Duration(seconds: 16));
          final asked = api.askedPaths.length;
          clock.elapse(const Duration(minutes: 2));
          expect((player.state, api.askedPaths.length), (RecordingState.deleted, asked));
        }));

    test('an expired link is renewed once, a deleted recording says so', () => run((clock) {
          files.refuse = {'sig=a': 403};
          api.recording = rec([part(1, from: 0, to: 1800000, sig: 'b')]);
          player.toggle();
          clock.flushMicrotasks();
          expect(files.fetched, ['p1?sig=a', 'p1?sig=b']);
          expect((player.playing, player.problem), (true, false));

          player.show(player.recording!.parts.first);
          files.refuse = {'sig=b': 410};
          api.recording = ApiException(410);
          player.load();
          clock.flushMicrotasks();
          expect((player.state, player.playing), (RecordingState.deleted, false));
          expect((player.recording, player.spanOf(said(1000, 2000))), (null, null), reason: 'no line offers it');
          expect(engine.log.last, 'dispose');
        }));

    test('a file that can’t be played says so and can be tried again', () => run((clock) {
          engine.broken = true;
          player.toggle();
          clock.flushMicrotasks();
          expect((player.problem, player.loading, player.playing), (true, false, false));
          engine.broken = false;
          player.toggle();
          clock.flushMicrotasks();
          expect((player.problem, player.playing), (false, true));
        }));

    test('the system’s controls show it and drive it', () => run((clock) {
          player.title = 'Launch review';
          player.toggle();
          clock.elapse(const Duration(seconds: 20));
          controls.owner!.onSkip(const Duration(seconds: 15));
          clock.flushMicrotasks();
          expect(player.position, const Duration(seconds: 35));
          controls.owner!.onSkip(const Duration(minutes: -5));
          clock.flushMicrotasks();
          expect(player.position, Duration.zero);
          controls.owner!.onPause();
          clock.flushMicrotasks();
          final now = controls.shown.last;
          expect((now.title, now.playing, now.length), ('Launch review', false, const Duration(minutes: 30)));
          controls.owner!.onPlay();
          clock.flushMicrotasks();
          expect(controls.shown.last.playing, isTrue);
          player.load();
          api.recording = ApiException(404);
          player.load();
          clock.flushMicrotasks();
        }));

    test('a second player silences the first', () => run((clock) {
          player.toggle();
          clock.flushMicrotasks();
          final other = FakeEngine(() => clock.getClock(DateTime(2026)).now());
          final second = MeetingPlayer(
              client: api, org: 'org', meetingId: meetingId, fetch: files, engine: () => other, controls: controls, caf: false,
              folder: () async => Directory.systemTemp.createTempSync('player-test-'))
            ..load();
          clock.flushMicrotasks();
          second.toggle();
          clock.flushMicrotasks();
          expect((player.playing, second.playing), (false, true));
          expect(controls.owner, same(second));
          second.dispose();
          clock.flushMicrotasks();
        }));

    test('one in the making is asked for every 15 seconds while in sight', () => run((clock) {
          api.recording = rec([], {'preparing': true});
          player.load();
          clock.flushMicrotasks();
          int reads() => api.askedPaths.where((p) => p.endsWith('/recording')).length;
          final before = reads();
          clock.elapse(const Duration(minutes: 1));
          expect(reads(), before);
          player.active = true;
          clock.elapse(const Duration(minutes: 1));
          expect(reads(), before + 4);
          api.recording = rec([part(1, from: 0, to: 1000)]);
          clock.elapse(const Duration(minutes: 1));
          expect(reads(), before + 5);
          expect(player.recording!.parts, hasLength(1));
        }));
  });

  test('the files go with the player, and what one left behind at the next start', () async {
    final api = FakeMeetingApi()..recording = rec([part(1, from: 0, to: 1000)]);
    final engine = FakeEngine(DateTime.now);
    MeetingPlayer make() => MeetingPlayer(
        client: api, org: 'org', meetingId: meetingId, fetch: FakeFiles(), engine: () => engine, controls: FakeControls(), caf: false);
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 100));
    final player = make();
    await player.load();
    player.toggle();
    await settle();
    final file = engine.file!;
    expect(file.existsSync(), isTrue);
    player.dispose();
    await settle();
    expect(file.existsSync(), isFalse);

    // Killed while it played.
    make()
      ..load()
      ..toggle();
    final left = Directory('${Directory.systemTemp.path}/meeting-audio')..createSync(recursive: true);
    File('${left.path}/old.caf').writeAsStringSync('x');
    await settle();
    await MeetingPlayer.clearFiles();
    expect(left.existsSync(), isFalse);
  });
}
