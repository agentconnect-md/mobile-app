import 'dart:async';

import 'package:agentconnect/core/computer/viewer_media.dart';

// Fakes for the Computer viewer's WebRTC: a DataChannel and a peer the test scripts.

class FakeChannel implements ViewerChannel {
  final sent = <String>[];
  final _messages = StreamController<ViewerChannelMessage>.broadcast();
  bool closed = false;
  @override
  bool get open => !closed;
  /// Answers each ping as the desktop does; false plays a desktop that stopped answering.
  bool autoPong = true;
  @override
  void send(String text) {
    sent.add(text);
    if (text == 'ping' && autoPong) scheduleMicrotask(() => _messages.add(const ViewerChannelMessage.text('pong')));
  }
  @override
  Stream<ViewerChannelMessage> get messages => _messages.stream;

  /// A message from the desktop.
  void push(ViewerChannelMessage m) => _messages.add(m);
  @override
  Future<void> close() async {
    closed = true;
    if (!_messages.isClosed) await _messages.close();
  }

  /// The desktop closes the channel: its messages end.
  Future<void> remoteClose() async {
    if (!_messages.isClosed) await _messages.close();
  }
}

/// A peer scripted by the test: it connects, fails or stays silent as told.
class FakePeer implements ViewerPeer {
  FakePeer(this.config);
  final Map<String, dynamic> config;
  final states = StreamController<String>.broadcast();
  final candidates = StreamController<Map<String, dynamic>?>.broadcast();
  final channels_ = StreamController<ViewerChannel>.broadcast();
  final videos = StreamController<Object>.broadcast();
  String? remoteOffer;
  final added = <Map<String, dynamic>>[];
  bool closed = false;
  (String, String)? route;
  ViewerMediaStats stats_ = const ViewerMediaStats(fps: 30, kbps: 2400, rttMs: 45);

  @override
  Future<void> setRemoteOffer(String sdp) async => remoteOffer = sdp;
  @override
  Future<String> answer() async => 'answer-sdp';
  @override
  Future<String?> localSdp() async => 'answer-sdp+candidates';
  @override
  Future<void> addCandidate(Map<String, dynamic> c) async => added.add(c);
  @override
  Stream<String> get connectionStates => states.stream;
  @override
  Stream<Map<String, dynamic>?> get localCandidates => candidates.stream;
  @override
  Future<void> gathered(Duration timeout) async {}
  @override
  Stream<ViewerChannel> get channels => channels_.stream;
  @override
  Stream<Object> get videoStreams => videos.stream;
  @override
  Future<ViewerMediaStats?> stats() async {
    if (!stalled) bytes += 1000;
    return ViewerMediaStats(fps: stats_.fps, kbps: stats_.kbps, rttMs: stats_.rttMs, bytesReceived: bytes);
  }

  /// The video's received bytes, growing with each stats read unless the stream [stalled].
  int bytes = 0;
  bool stalled = false;
  @override
  Future<(String, String)?> selectedRoute() async => route;
  @override
  Future<void> close() async => closed = true;
}
