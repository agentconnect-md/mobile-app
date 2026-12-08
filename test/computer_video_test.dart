import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:agentconnect/core/api/computers.dart';
import 'package:agentconnect/core/computer/viewer_media.dart';
import 'package:agentconnect/core/computer/viewer_session.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'computer_fakes.dart';

const _cid = '00000000-0000-4000-8000-000000000001';

Map<String, dynamic> _vector(String name) =>
    jsonDecode(File('test/vectors/computer-viewer/$name').readAsStringSync()) as Map<String, dynamic>;

Uint8List _hex(String h) =>
    Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
String _toHex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

ViewerResponse _json(int status, Object body) => ViewerResponse(status, Uint8List.fromList(utf8.encode(jsonEncode(body))));

/// A desktop behind one relay: GETs for status and frames, POSTs for signalling, and the peers made for it.
class _Rig {
  _Rig({this.webrtc = const {'unavailable': null, 'stun': false, 'turn': true}, this.connectOn = const {'direct'}});
  Map<String, dynamic> webrtc;

  /// The transports whose peer connects; others stay silent until their timeout.
  Set<String> connectOn;
  final gets = <String>[];
  final posts = <(String, Map<String, dynamic>)>[];
  final peers = <FakePeer>[];
  String? lastTransport;

  /// The selected pair a connected peer reports.
  (String, String)? route;

  /// Holds the next `rtc/offer` answer until completed (one use).
  Completer<void>? holdOffer;

  /// How long `rtc/answer` takes.
  Duration answerDelay = Duration.zero;

  /// The desktop's Chrome; null for a desktop without the Browser view.
  Map<String, dynamic>? browser;

  /// Holds the next `browser/frame` answer until completed (one use).
  Completer<void>? holdBrowserFrame;

  Future<ViewerResponse> get(Uri url, String token) async {
    gets.add(url.path.split('/view/api/').last);
    if (url.path.endsWith('/browser/frame')) {
      final hold = holdBrowserFrame;
      holdBrowserFrame = null;
      if (hold != null) await hold.future;
      return ViewerResponse(200, Uint8List.fromList([9, 9, 9]));
    }
    if (url.path.endsWith('/status')) {
      return _json(200, {'mode': 'view', 'inControl': false, 'status': 'busy', 'paused': null, 'lease': null, 'webrtc': webrtc});
    }
    if (url.path.endsWith('/browser')) return browser == null ? _json(404, {'error': 'not found'}) : _json(200, browser!);
    return ViewerResponse(200, Uint8List.fromList(List.filled(1000, 1)));
  }

  Future<ViewerResponse> post(Uri url, String token, Map<String, dynamic> body) async {
    final endpoint = url.path.split('/view/api/').last;
    posts.add((endpoint, body));
    switch (endpoint) {
      case 'rtc/offer':
        final hold = holdOffer;
        holdOffer = null;
        if (hold != null) await hold.future;
        lastTransport = body['transport'] as String;
        return _json(200, {'id': 'rtc-1', 'sdp': 'offer-sdp', 'candidates': 1});
      case 'rtc/answer':
        await Future<void>.delayed(answerDelay);
        // The desktop accepts the answer; a peer on a transport that works connects right after.
        final peer = peers.last;
        if (connectOn.contains(lastTransport)) scheduleMicrotask(() => peer.states.add('connected'));
        return _json(200, {'ok': true});
      case 'rtc/candidates':
        return _json(200, {
          'candidates': [
            {'candidate': 'candidate:late', 'sdpMid': '0', 'sdpMLineIndex': 0}
          ],
          'done': true
        });
      default:
        return _json(200, {'ok': true});
    }
  }

  Future<ViewerPeer> make(Map<String, dynamic> config) async {
    final p = FakePeer(config)..route = route;
    peers.add(p);
    return p;
  }

  ComputerViewerSession session(
          {bool video = true,
          Future<ViewerGrant> Function()? grant,
          ViewerGrant? fixed,
          DateTime Function()? now,
          ViewerSurface surface = ViewerSurface.desktop}) =>
      ComputerViewerSession(
        now: now,
        surface: surface,
        grant: grant ??
            () async =>
                fixed ??
                const ViewerGrant(
                  token: 't1',
                  expiresInMs: 120000,
                  mode: 'view',
                  relays: ['https://r.example.test'],
                  iceServers: [
                    {'urls': ['turn:turn.example.test:3478'], 'username': 'u', 'credential': 'c'}
                  ],
                ),
        computerId: _cid,
        transport: get,
        post: post,
        peers: make,
        video: video,
      );

  int frames() => gets.where((g) => g == 'frame').length;
}

void main() {
  group('shared vectors', () {
    test('ladder.json', () {
      final timeouts = (_vector('ladder.json')['timeoutsMs'] as Map).cast<String, int>();
      expect({for (final e in mediaLadderTimeouts.entries) e.key.name: e.value.inMilliseconds}, timeouts);
      for (final c in (_vector('ladder.json')['cases'] as List).cast<Map<String, dynamic>>()) {
        final g = c['grant'] as Map<String, dynamic>;
        final w = c['webrtc'] as Map<String, dynamic>?;
        final ladder = viewerLadder(
          stunUrls: (g['stunUrls'] as List).cast<String>(),
          iceServers: (g['iceServers'] as List).length,
          directMedia: g['directMedia'] as bool,
          webrtc: w == null
              ? null
              : ViewerWebrtc(unavailable: w['unavailable'] as String?, stun: w['stun'] == true, turn: w['turn'] == true),
          browser: c['browser'] as bool,
        );
        expect(ladder.unavailable, c['unavailable'], reason: c['name'] as String);
        expect(ladder.transports.map((t) => t.name).toList(), c['transports'], reason: c['name'] as String);
        expect(ladder.turnMissing, c['turnMissing'], reason: c['name'] as String);
      }
    });

    test('browser-frame-chunks.json', () {
      final v = _vector('browser-frame-chunks.json');
      expect(browserFrameChunkBytes, v['chunkBytes']);
      for (final c in (v['cases'] as List).cast<Map<String, dynamic>>()) {
        final a = BrowserFrameAssembler();
        final frames = <String>[];
        for (final p in (c['packets'] as List).cast<String>()) {
          final chunks = a.push(_hex(p));
          if (chunks != null) frames.add(_toHex(BrowserFrameAssembler.join(chunks)));
        }
        expect(frames, c['frames'], reason: c['name'] as String);
      }
    });
  });

  group('video', () {
    test('connects directly, carries the desktop as video, and stops the screenshots', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.posts.first.$1, 'rtc/offer');
        expect(rig.posts.first.$2, {'transport': 'direct'});
        expect(rig.peers.single.config['iceServers'], isEmpty);
        expect(rig.peers.single.remoteOffer, 'offer-sdp');
        expect(rig.posts[1].$1, 'rtc/answer');
        expect(rig.posts[1].$2, {'id': 'rtc-1', 'sdp': 'answer-sdp+candidates'});
        expect(s.state.value.media, MediaPath.direct);
        rig.peers.single.videos.add('stream');
        async.elapse(const Duration(seconds: 1));
        expect(s.state.value.video, 'stream');
        expect(s.state.value.mediaStats.fps, 30);
        final frames = rig.frames();
        async.elapse(const Duration(seconds: 20));
        expect(rig.frames(), frames);
        s.dispose();
        expect(rig.peers.single.closed, isTrue);
      });
    });

    test('a direct attempt that times out after 6 s falls to TURN, relay only', () {
      fakeAsync((async) {
        final rig = _Rig(connectOn: {'turn'});
        final s = rig.session();
        s.start();
        async.elapse(const Duration(seconds: 5));
        expect(s.state.value.connectingMedia, isTrue);
        async.elapse(const Duration(seconds: 2));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers.last.config['iceTransportPolicy'], 'relay');
        expect(s.state.value.media, MediaPath.turn);
        expect(s.state.value.notes, ['Direct: Bad state: no connection within 6 s']);
        s.dispose();
      });
    });

    test('when nothing connects it stays on screenshots and says why', () {
      fakeAsync((async) {
        final rig = _Rig(webrtc: {'unavailable': null, 'stun': false, 'turn': false}, connectOn: {});
        final s = rig.session();
        s.start();
        async.elapse(const Duration(seconds: 7));
        expect(s.state.value.media, isNull);
        expect(s.state.value.connectingMedia, isFalse);
        expect(s.state.value.notes.last, 'TURN: not configured');
        final frames = rig.frames();
        async.elapse(const Duration(seconds: 6));
        expect(rig.frames(), greaterThan(frames));
        s.dispose();
      });
    });

    test('a desktop without WebRTC is not asked, and says why', () {
      fakeAsync((async) {
        final rig = _Rig(webrtc: {'unavailable': 'no ffmpeg', 'stun': false, 'turn': false});
        final s = rig.session();
        s.start();
        async.elapse(const Duration(seconds: 1));
        expect(rig.posts, isEmpty);
        expect(s.state.value.notes, ['WebRTC: no ffmpeg']);
        s.dispose();
      });
    });

    test('hole punching trickles candidates both ways, and reads host to host as direct', () {
      fakeAsync((async) {
        final rig = _Rig(webrtc: {'unavailable': null, 'stun': true, 'turn': true}, connectOn: {'stun'})
          ..route = ('host', 'host');
        final s = rig.session(
          fixed: const ViewerGrant(
              token: 't1',
              expiresInMs: 120000,
              mode: 'view',
              relays: ['https://r.example.test'],
              stunUrls: ['stun:stun.example.test:3478']),
        );
        s.start();
        async.elapse(const Duration(milliseconds: 10));
        final peer = rig.peers.single;
        expect(peer.config['iceServers'], [
          {
            'urls': ['stun:stun.example.test:3478']
          }
        ]);
        peer.candidates.add({'candidate': 'candidate:mine', 'sdpMid': '0', 'sdpMLineIndex': 0});
        async.elapse(const Duration(milliseconds: 400));
        expect(rig.posts.map((p) => p.$1), containsAll(['rtc/offer', 'rtc/answer', 'rtc/candidate', 'rtc/candidates']));
        expect(rig.posts.firstWhere((p) => p.$1 == 'rtc/candidates').$2, {'id': 'rtc-1', 'after': 1});
        expect(peer.added.single['candidate'], 'candidate:late');
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    test('a live peer that drops falls back to screenshots and walks the ladder again', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        expect(s.state.value.media, MediaPath.direct);
        rig.peers.single.states.add('disconnected');
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    test('a renewal reaches the live peer over its DataChannel, and pings keep it', () {
      fakeAsync((async) {
        var minted = 0;
        final rig = _Rig();
        final s = rig.session(
            grant: () async => ViewerGrant(
                token: 't${++minted}', expiresInMs: 120000, mode: 'view', relays: const ['https://r.example.test']));
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        final channel = FakeChannel();
        rig.peers.single.channels_.add(channel);
        async.elapse(const Duration(seconds: 61));
        expect(channel.sent.where((m) => m == 'ping').length, greaterThanOrEqualTo(29));
        final auth = channel.sent.where((m) => m.startsWith('{')).map((m) => jsonDecode(m) as Map).single;
        expect(auth['type'], 'auth');
        expect(auth['token'], 't2');
        s.dispose();
        expect(channel.closed, isTrue);
      });
    });

    test('turning video off closes the peer and brings the screenshots back; on again reconnects', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        s.video = false;
        async.elapse(const Duration(milliseconds: 10));
        expect(rig.peers.single.closed, isTrue);
        expect(s.state.value.media, isNull);
        final frames = rig.frames();
        async.elapse(const Duration(seconds: 4));
        expect(rig.frames(), greaterThan(frames));
        s.video = true;
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers, hasLength(2));
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    test('the Browser view gets its own peer, sized for the screen, and shows the frames pushed over its DataChannel', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session()..browserViewport = (width: 1170, height: 2532);
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        expect(s.state.value.media, MediaPath.direct);
        s.surface = ViewerSurface.browser;
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        final offer = rig.posts.where((p) => p.$1 == 'rtc/offer').last.$2;
        expect(offer['browser'], {'maxWidth': 1170, 'maxHeight': 2048});
        expect(s.state.value.media, MediaPath.direct);
        final channel = FakeChannel();
        rig.peers.last.channels_.add(channel);
        async.elapse(Duration.zero);
        // One frame in two chunks, with the ACBF header (frame id 7).
        Uint8List chunk(int index, List<int> payload) {
          final b = ByteData(12 + payload.length)
            ..setUint32(0, 0x41434246)
            ..setUint32(4, 7)
            ..setUint16(8, index)
            ..setUint16(10, 2);
          final out = b.buffer.asUint8List();
          out.setRange(12, out.length, payload);
          return out;
        }

        channel.push(ViewerChannelMessage.binary(chunk(0, [1, 2, 3])));
        channel.push(ViewerChannelMessage.binary(chunk(1, [4, 5])));
        async.elapse(Duration.zero);
        expect(s.state.value.frame, [1, 2, 3, 4, 5]);
        expect(s.state.value.frameSurface, ViewerSurface.browser);
        // Pings measure the round trip; the DataChannel answers pong.
        async.elapse(const Duration(seconds: 2));
        async.elapse(const Duration(milliseconds: 30));
        channel.push(const ViewerChannelMessage.text('pong'));
        async.elapse(Duration.zero);
        expect(s.state.value.mediaStats.rttMs, isNotNull);
        final pulls = rig.gets.where((g) => g == 'browser/frame').length;
        async.elapse(const Duration(seconds: 10));
        expect(rig.gets.where((g) => g == 'browser/frame').length, pulls);
        s.dispose();
      });
    });

    test('an attempt overtaken while its offer is out leaves the newer peer alone', () {
      fakeAsync((async) {
        final rig = _Rig();
        final first = Completer<void>();
        rig.holdOffer = first;
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 10));
        // Video off and on while the first offer is still out: a second attempt connects.
        s.video = false;
        s.video = true;
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers, hasLength(1));
        expect(s.state.value.media, MediaPath.direct);
        // The first offer comes back late; its attempt is stale and must not touch the live peer.
        first.complete();
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers.first.closed, isFalse);
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    test('a deadline that passes while the answer is out falls to the next step cleanly', () {
      fakeAsync((async) {
        final rig = _Rig(connectOn: {'turn'})..answerDelay = const Duration(seconds: 7);
        final s = rig.session();
        s.start();
        async.elapse(const Duration(seconds: 30));
        expect(rig.peers.first.closed, isTrue);
        expect(s.state.value.notes.first, contains('no connection within 6 s'));
        expect(s.state.value.media, MediaPath.turn);
        s.dispose();
      });
    });

    test('a pull still out when the Browser view goes live cannot overwrite a pushed frame', () {
      fakeAsync((async) {
        final rig = _Rig(connectOn: {});
        // The Browser view with a front tab, polled while no peer is live.
        rig.webrtc = {'unavailable': null, 'stun': false, 'turn': false};
        rig.browser = {
          'available': true,
          'running': true,
          'pages': [
            {'id': 'p1', 'title': 'Docs', 'url': 'https://docs.example.test/'}
          ],
          'frontPageId': 'p1',
          'dialog': null
        };
        final s = rig.session(video: false, surface: ViewerSurface.browser);
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        // A pull goes out and hangs; meanwhile video comes on and the peer connects and pushes a frame.
        final hold = Completer<void>();
        rig.holdBrowserFrame = hold;
        async.elapse(const Duration(seconds: 2));
        expect(rig.holdBrowserFrame, isNull, reason: 'the pull is out');
        rig.connectOn = {'direct'};
        s.video = true;
        async.elapse(const Duration(milliseconds: 50));
        expect(s.state.value.media, MediaPath.direct);
        final channel = FakeChannel();
        rig.peers.last.channels_.add(channel);
        async.elapse(Duration.zero);
        final b = ByteData(15)
          ..setUint32(0, 0x41434246)
          ..setUint32(4, 1)
          ..setUint16(8, 0)
          ..setUint16(10, 1);
        final packet = b.buffer.asUint8List()..setRange(12, 15, [1, 2, 3]);
        channel.push(ViewerChannelMessage.binary(packet));
        async.elapse(Duration.zero);
        expect(s.state.value.frame, [1, 2, 3]);
        // The old pull lands late: the pushed frame stays.
        hold.complete();
        async.elapse(const Duration(milliseconds: 50));
        expect(s.state.value.frame, [1, 2, 3]);
        s.dispose();
      });
    });

    test('a live peer whose desktop stops answering pings counts as dropped and reconnects', () {
      fakeAsync((async) {
        final rig = _Rig();
        final t0 = DateTime(2026, 12, 7);
        final s = rig.session(now: () => t0.add(async.elapsed));
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        final channel = FakeChannel();
        rig.peers.single.channels_.add(channel);
        async.elapse(Duration.zero);
        // Answered pings keep it.
        async.elapse(const Duration(seconds: 20));
        expect(rig.peers, hasLength(1));
        // Silence: ICE still says connected, but after 10 s the peer is replaced.
        channel.autoPong = false;
        async.elapse(const Duration(seconds: 13));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    // agentconnect #4730: a session the desktop closed must not leave the picture frozen.
    test('a closed notice from the desktop replaces the live peer', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        final channel = FakeChannel();
        rig.peers.single.channels_.add(channel);
        async.elapse(Duration.zero);
        channel.push(const ViewerChannelMessage.text('{"type":"closed","reason":"token"}'));
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        expect(s.state.value.media, MediaPath.direct);
        s.dispose();
      });
    });

    test('the desktop closing the DataChannel replaces the live peer', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session();
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        final channel = FakeChannel();
        rig.peers.single.channels_.add(channel);
        async.elapse(Duration.zero);
        channel.remoteClose();
        async.elapse(const Duration(milliseconds: 50));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        s.dispose();
      });
    });

    test('desktop video that stops arriving is replaced, though an older desktop still answers pings', () {
      fakeAsync((async) {
        final rig = _Rig();
        final t0 = DateTime(2026, 12, 8);
        final s = rig.session(now: () => t0.add(async.elapsed));
        s.start();
        async.elapse(const Duration(milliseconds: 50));
        final channel = FakeChannel();
        rig.peers.single.channels_.add(channel);
        async.elapse(const Duration(seconds: 20));
        expect(rig.peers, hasLength(1));
        rig.peers.single.stalled = true;
        async.elapse(const Duration(seconds: 8));
        expect(rig.peers, hasLength(1));
        async.elapse(const Duration(seconds: 4));
        expect(rig.peers.first.closed, isTrue);
        expect(rig.peers, hasLength(2));
        s.dispose();
      });
    });

    test('without video, or without peers, it never signals', () {
      fakeAsync((async) {
        final rig = _Rig();
        final s = rig.session(video: false);
        s.start();
        async.elapse(const Duration(seconds: 5));
        expect(rig.posts, isEmpty);
        expect(rig.frames(), greaterThan(0));
        s.dispose();
      });
    });
  });
}
