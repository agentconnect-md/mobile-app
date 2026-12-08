import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';

// Mirrors agentconnect `packages/protocol/src/computer-viewer.ts` (`viewerLadder`, `BrowserFrameAssembler`); checked
// against its vectors in test/vectors/computer-viewer (SOURCE.json names the commit).

/// A WebRTC transport: direct (ICE-lite), hole-punched through the relays' STUN, or TURN.
enum MediaTransport { direct, stun, turn }

/// How long each ladder step may take to connect before the next is tried (`COMPUTER_VIEWER_LADDER_TIMEOUTS_MS`).
const mediaLadderTimeouts = {
  MediaTransport.direct: Duration(seconds: 6),
  MediaTransport.stun: Duration(seconds: 8),
  MediaTransport.turn: Duration(seconds: 12),
};

/// The transports to try in order, or why there is no WebRTC; [turnMissing] notes a ladder cut short for want of TURN.
class ViewerLadder {
  const ViewerLadder({this.unavailable, this.transports = const [], this.turnMissing = false});
  final String? unavailable;
  final List<MediaTransport> transports;
  final bool turnMissing;
}

/// The media ladder (mobile-computer-viewer.md §3.2): hole punching or direct first, then TURN, then screenshots.
ViewerLadder viewerLadder({
  required List<String> stunUrls,
  required int iceServers,
  required bool directMedia,
  required ViewerWebrtc? webrtc,
  bool browser = false,
}) {
  final unavailable = browser && webrtc?.unavailable != 'disabled' ? null : webrtc?.unavailable;
  if (unavailable != null) return ViewerLadder(unavailable: unavailable);
  // With relay STUN, one full-ICE attempt covers both: ICE checks host pairs first, then punched ones.
  final punch = stunUrls.isNotEmpty && webrtc?.stun == true;
  final turn = iceServers > 0 && webrtc?.turn == true;
  // A desktop without reachable UDP (a managed computer's pod) skips the direct attempt when TURN can carry it.
  final first = punch ? MediaTransport.stun : (!directMedia && turn ? null : MediaTransport.direct);
  return ViewerLadder(transports: [?first, if (turn) MediaTransport.turn], turnMissing: !turn);
}

/// What the desktop says about its WebRTC (`status.webrtc`).
class ViewerWebrtc {
  const ViewerWebrtc({this.unavailable, this.stun = false, this.turn = false});
  final String? unavailable;
  final bool stun;
  final bool turn;
}

const browserFrameHeaderBytes = 12;
const browserFrameChunkBytes = 16 * 1024;
const _browserFrameMagic = 0x41434246;
const _browserFrameMaxChunks = 1024;

/// Reassembles Browser view frames from DataChannel packets: an `ACBF` header (frame id, chunk index, chunk count) and
/// a JPEG slice. Out-of-order or malformed packets are dropped.
class BrowserFrameAssembler {
  ({int id, int count, List<Uint8List> chunks})? _frame;

  /// One binary packet; the frame's chunks once its last one arrives, else null.
  List<Uint8List>? push(Uint8List packet) {
    if (packet.lengthInBytes <= browserFrameHeaderBytes || packet.lengthInBytes > browserFrameChunkBytes) return null;
    final header = ByteData.sublistView(packet);
    if (header.getUint32(0) != _browserFrameMagic) return null;
    final id = header.getUint32(4);
    final index = header.getUint16(8);
    final count = header.getUint16(10);
    if (count == 0 || count > _browserFrameMaxChunks) return null;
    if (index == 0) _frame = (id: id, count: count, chunks: <Uint8List>[]);
    final frame = _frame;
    if (frame == null || frame.id != id || frame.count != count || index != frame.chunks.length) return null;
    frame.chunks.add(Uint8List.fromList(packet.sublist(browserFrameHeaderBytes)));
    if (frame.chunks.length < count) return null;
    _frame = null;
    return frame.chunks;
  }

  /// The frame's chunks as one JPEG.
  static Uint8List join(List<Uint8List> chunks) {
    final b = BytesBuilder(copy: false);
    for (final c in chunks) {
      b.add(c);
    }
    return b.takeBytes();
  }
}

/// The numbers the status line shows for live media.
class ViewerMediaStats {
  const ViewerMediaStats({this.fps, this.kbps, this.rttMs, this.bytesReceived});
  final double? fps;
  final double? kbps;
  final int? rttMs;

  /// The video's received bytes so far, to tell a stalled stream from a live one.
  final int? bytesReceived;
}

/// A message on the viewer DataChannel: text (`pong`, replies) or a binary Browser frame chunk.
class ViewerChannelMessage {
  const ViewerChannelMessage.text(String this.text) : binary = null;
  const ViewerChannelMessage.binary(Uint8List this.binary) : text = null;
  final String? text;
  final Uint8List? binary;
}

/// The viewer DataChannel the desktop opens.
abstract class ViewerChannel {
  bool get open;
  void send(String text);

  /// Its messages; the stream ends when the channel closes, the desktop's close included.
  Stream<ViewerChannelMessage> get messages;
  Future<void> close();
}

/// One peer connection to the desktop, behind an interface so the session runs on fakes in tests.
abstract class ViewerPeer {
  Future<void> setRemoteOffer(String sdp);

  /// Creates the answer, sets it as the local description and returns its SDP.
  Future<String> answer();

  /// The local description now (after gathering it carries every candidate).
  Future<String?> localSdp();
  Future<void> addCandidate(Map<String, dynamic> candidate);

  /// `connected`, `failed`, `disconnected`, `closed`, … as WebRTC names them.
  Stream<String> get connectionStates;

  /// Local ICE candidates as JSON, then null when gathering ends.
  Stream<Map<String, dynamic>?> get localCandidates;

  /// Completes when gathering is complete, or after [timeout].
  Future<void> gathered(Duration timeout);
  Stream<ViewerChannel> get channels;

  /// The remote video stream (a flutter_webrtc `MediaStream`), once a track arrives.
  Stream<Object> get videoStreams;
  Future<ViewerMediaStats?> stats();

  /// The selected pair's candidate types (`host`, `srflx`, `relay`…), when known.
  Future<(String, String)?> selectedRoute();
  Future<void> close();
}

typedef ViewerPeerFactory = Future<ViewerPeer> Function(Map<String, dynamic> configuration);

/// The real peers: flutter_webrtc's libwebrtc, receive only.
Future<ViewerPeer> webRtcPeer(Map<String, dynamic> configuration) async =>
    _WebRtcPeer(await createPeerConnection({...configuration, 'sdpSemantics': 'unified-plan'}));

class _WebRtcPeer implements ViewerPeer {
  _WebRtcPeer(this._pc) {
    _pc.onConnectionState = (s) => _states.add(switch (s) {
          RTCPeerConnectionState.RTCPeerConnectionStateConnected => 'connected',
          RTCPeerConnectionState.RTCPeerConnectionStateFailed => 'failed',
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected => 'disconnected',
          RTCPeerConnectionState.RTCPeerConnectionStateClosed => 'closed',
          RTCPeerConnectionState.RTCPeerConnectionStateConnecting => 'connecting',
          RTCPeerConnectionState.RTCPeerConnectionStateNew => 'new',
        });
    _pc.onIceCandidate = (c) => _candidates.add(c.candidate == null ? null : c.toMap() as Map<String, dynamic>);
    _pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete) {
        if (!_gathered.isCompleted) _gathered.complete();
        _candidates.add(null);
      }
    };
    _pc.onDataChannel = (c) => _channels.add(_WebRtcChannel(c));
    _pc.onTrack = (e) {
      if (e.streams.isNotEmpty) _videos.add(e.streams.first);
    };
  }
  final RTCPeerConnection _pc;
  final _states = StreamController<String>.broadcast();
  final _candidates = StreamController<Map<String, dynamic>?>.broadcast();
  final _channels = StreamController<ViewerChannel>.broadcast();
  final _videos = StreamController<Object>.broadcast();
  final _gathered = Completer<void>();
  final Map<String, (int, DateTime)> _lastBytes = {};

  @override
  Future<void> setRemoteOffer(String sdp) => _pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
  @override
  Future<String> answer() async {
    final a = await _pc.createAnswer({});
    await _pc.setLocalDescription(a);
    return a.sdp ?? '';
  }

  @override
  Future<String?> localSdp() async => (await _pc.getLocalDescription())?.sdp;
  @override
  Future<void> addCandidate(Map<String, dynamic> c) => _pc.addCandidate(
      RTCIceCandidate(c['candidate'] as String?, c['sdpMid'] as String?, (c['sdpMLineIndex'] as num?)?.toInt()));
  @override
  Stream<String> get connectionStates => _states.stream;
  @override
  Stream<Map<String, dynamic>?> get localCandidates => _candidates.stream;
  @override
  Future<void> gathered(Duration timeout) => _gathered.future.timeout(timeout, onTimeout: () {});
  @override
  Stream<ViewerChannel> get channels => _channels.stream;
  @override
  Stream<Object> get videoStreams => _videos.stream;

  @override
  Future<ViewerMediaStats?> stats() async {
    final reports = await _pc.getStats();
    double? fps, kbps;
    int? rtt, received;
    for (final r in reports) {
      final v = r.values;
      if (r.type == 'inbound-rtp' && (v['kind'] == 'video' || v['mediaType'] == 'video')) {
        fps = (v['framesPerSecond'] as num?)?.toDouble();
        final bytes = (v['bytesReceived'] as num?)?.toInt();
        received = bytes;
        if (bytes != null) {
          final now = DateTime.now();
          final last = _lastBytes[r.id];
          if (last != null) {
            final ms = now.difference(last.$2).inMilliseconds;
            if (ms > 0) kbps = (bytes - last.$1) * 8 / ms;
          }
          _lastBytes[r.id] = (bytes, now);
        }
      }
      if (r.type == 'candidate-pair' && (v['nominated'] == true || v['selected'] == true) && v['state'] == 'succeeded') {
        final t = (v['currentRoundTripTime'] as num?)?.toDouble();
        if (t != null) rtt = (t * 1000).round();
      }
    }
    return ViewerMediaStats(fps: fps, kbps: kbps, rttMs: rtt, bytesReceived: received);
  }

  @override
  Future<(String, String)?> selectedRoute() async {
    final reports = await _pc.getStats();
    final byId = {for (final r in reports) r.id: r};
    for (final r in reports) {
      final v = r.values;
      if (r.type == 'candidate-pair' && (v['nominated'] == true || v['selected'] == true) && v['state'] == 'succeeded') {
        final local = byId[v['localCandidateId']]?.values['candidateType'] as String?;
        final remote = byId[v['remoteCandidateId']]?.values['candidateType'] as String?;
        if (local != null && remote != null) return (local, remote);
      }
    }
    return null;
  }

  @override
  Future<void> close() async {
    await _pc.close();
    await _states.close();
    await _candidates.close();
    await _channels.close();
    await _videos.close();
  }
}

class _WebRtcChannel implements ViewerChannel {
  _WebRtcChannel(this._c) {
    _c.onMessage = (m) => _messages
        .add(m.isBinary ? ViewerChannelMessage.binary(m.binary) : ViewerChannelMessage.text(m.text));
    _c.onDataChannelState = (s) {
      _state = s;
      // The desktop closed the channel: the messages end, which the session reads as the session ending.
      if (s == RTCDataChannelState.RTCDataChannelClosed && !_messages.isClosed) unawaited(_messages.close());
    };
    _state = _c.state;
  }
  final RTCDataChannel _c;
  RTCDataChannelState? _state;
  final _messages = StreamController<ViewerChannelMessage>.broadcast();
  @override
  bool get open => _state == RTCDataChannelState.RTCDataChannelOpen;
  @override
  void send(String text) => _c.send(RTCDataChannelMessage(text));
  @override
  Stream<ViewerChannelMessage> get messages => _messages.stream;
  @override
  Future<void> close() async {
    await _c.close();
    if (!_messages.isClosed) await _messages.close();
  }
}
