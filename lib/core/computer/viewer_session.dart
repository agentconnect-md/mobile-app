// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart' show ApiException;
import '../api/computers.dart';
import '../api/models.dart';
import 'viewer_media.dart';
import 'viewer_protocol.dart';

/// One answer from a desktop's viewer API through a relay.
class ViewerResponse {
  const ViewerResponse(this.status, this.body, {this.contentType});
  final int status;
  final Uint8List body;
  final String? contentType;

  Map<String, dynamic> json() {
    try {
      return asMap(jsonDecode(utf8.decode(body)));
    } catch (_) {
      return const {};
    }
  }
}

/// A GET to the viewer API with the view token as its bearer; throws on a request that never reached a relay.
typedef ViewerTransport = Future<ViewerResponse> Function(Uri url, String token);

/// A POST of a JSON body to the viewer API (WebRTC signalling), with the view token as its bearer.
typedef ViewerPost = Future<ViewerResponse> Function(Uri url, String token, Map<String, dynamic> body);

/// Why a paused desktop is paused (`/view/api/status` `paused`).
class ViewerPause {
  const ViewerPause({this.reason, this.by});
  final String? reason;

  /// `console:<userId>` when a member took over; absent when the machine's own user paused it.
  final String? by;
}

/// The desktop's own status as a viewer sees it (`GET /view/api/status`).
class ViewerStatus {
  const ViewerStatus({
    this.mode = 'view',
    this.inControl = false,
    this.status,
    this.paused,
    this.unavailable,
    this.leaseHolder,
    this.webrtc,
  });
  final String mode;

  /// What the desktop's WebRTC offers this viewer.
  final ViewerWebrtc? webrtc;

  /// The desktop counts this viewer's member as in control: they took over, likely on another device.
  final bool inControl;
  final String? status;
  final ViewerPause? paused;

  /// The desktop's reason it cannot be watched now, shown as is.
  final String? unavailable;

  /// `<agentId>/<sessionId>` of the agent session holding the lease.
  final String? leaseHolder;

  /// The agent id in [leaseHolder].
  String? get leaseAgentId {
    final h = leaseHolder;
    if (h == null) return null;
    final i = h.indexOf('/');
    return i > 0 ? h.substring(0, i) : null;
  }

  static ViewerStatus fromJson(Map<String, dynamic> m) {
    final paused = m['paused'] is Map ? asMap(m['paused']) : null;
    return ViewerStatus(
      mode: asStr(m['mode']) ?? 'view',
      inControl: m['inControl'] == true,
      status: asStr(m['status']),
      paused: paused == null ? null : ViewerPause(reason: asStr(paused['reason']), by: asStr(paused['by'])),
      unavailable: asStr(m['unavailable']),
      leaseHolder: asStr(asMap(m['lease'])['holder']),
      webrtc: m['webrtc'] is Map
          ? ViewerWebrtc(
              unavailable: asStr(asMap(m['webrtc'])['unavailable']),
              stun: asMap(m['webrtc'])['stun'] == true,
              turn: asMap(m['webrtc'])['turn'] == true,
            )
          : null,
    );
  }
}

/// How live video reaches the phone: straight to the desktop, hole-punched, or through TURN.
enum MediaPath { direct, p2p, turn }

class BrowserPage {
  const BrowserPage({required this.id, required this.title, required this.url});
  final String id;
  final String title;
  final String url;
}

/// The desktop's Chrome as the Browser view sees it (`GET /view/api/browser`); titles and URLs come with secrets removed.
class BrowserStatus {
  const BrowserStatus({
    this.available = false,
    this.running = false,
    this.pages = const [],
    this.frontPageId,
    this.dialogMessage,
    this.dialogType,
  });
  final bool available;
  final bool running;
  final List<BrowserPage> pages;
  final String? frontPageId;

  /// A page dialog waiting for an answer, if any.
  final String? dialogMessage;
  final String? dialogType;

  bool get usable => available && running;
  BrowserPage? get front => pages.where((p) => p.id == frontPageId).firstOrNull;

  static BrowserStatus fromJson(Map<String, dynamic> m) {
    final dialog = m['dialog'] is Map ? asMap(m['dialog']) : null;
    return BrowserStatus(
      available: m['available'] == true,
      running: m['running'] == true,
      pages: asList(m['pages'])
          .map(asMap)
          .where((p) => asStr(p['id']) != null)
          .map((p) => BrowserPage(id: asStr(p['id'])!, title: asStr(p['title']) ?? '', url: asStr(p['url']) ?? ''))
          .toList(),
      frontPageId: asStr(m['frontPageId']),
      dialogMessage: dialog == null ? null : asStr(dialog['message']) ?? '',
      dialogType: dialog == null ? null : asStr(dialog['type']),
    );
  }
}

/// What the viewer shows: the whole desktop, or the front tab of its Chrome.
enum ViewerSurface { desktop, browser }

enum ViewerPhase { connecting, live, ended }

/// Why watching failed or ended, mapped to copy by the screen.
enum ViewerErrorKind {
  /// 403: not one of the Computer's allowed members.
  notAllowed,

  /// 409: revoked or offline.
  offline,

  /// 429: at a viewer quota.
  quota,

  /// 402 or 503: Cloud compute or every relay unavailable.
  unavailable,

  /// The device's sign-in ended.
  signedOut,

  /// The relays could not be reached.
  network,

  /// Anything else.
  other,
}

class ViewerError {
  const ViewerError(this.kind, {this.status});
  final ViewerErrorKind kind;
  final int? status;

  static ViewerError fromStatus(int? status) => ViewerError(
        switch (status) {
          401 => ViewerErrorKind.signedOut,
          403 => ViewerErrorKind.notAllowed,
          404 || 409 => ViewerErrorKind.offline,
          429 => ViewerErrorKind.quota,
          402 || 503 => ViewerErrorKind.unavailable,
          _ => ViewerErrorKind.other,
        },
        status: status,
      );
}

/// The last frame's numbers, for the status line.
class ViewerStats {
  const ViewerStats({this.frameMs, this.frameBytes, this.kbps});
  final int? frameMs;
  final int? frameBytes;
  final double? kbps;
}

@immutable
class ViewerState {
  const ViewerState({
    this.phase = ViewerPhase.connecting,
    this.status,
    this.browser,
    this.browserMissing = false,
    this.frame,
    this.frameSurface,
    this.stats = const ViewerStats(),
    this.error,
    this.relayError = false,
    this.media,
    this.mediaStats = const ViewerMediaStats(),
    this.video,
    this.connectingMedia = false,
    this.notes = const [],
  });

  /// Live video's path; null while the picture is screenshots.
  final MediaPath? media;
  final ViewerMediaStats mediaStats;

  /// The remote video stream (a flutter_webrtc `MediaStream`) while [media] is set.
  final Object? video;

  /// The WebRTC ladder is being tried.
  final bool connectingMedia;

  /// Why the ladder fell short, one line per step, for "Connection details".
  final List<String> notes;
  final ViewerPhase phase;
  final ViewerStatus? status;
  final BrowserStatus? browser;

  /// The desktop predates the Browser view (404 on `browser`): hide the switch.
  final bool browserMissing;

  /// The last frame, PNG for the desktop and JPEG for the browser; memory only.
  final Uint8List? frame;
  final ViewerSurface? frameSurface;
  final ViewerStats stats;

  /// Set when watching ended ([phase] `ended`), or the start failed.
  final ViewerError? error;

  /// The last poll reached no relay; the session keeps trying.
  final bool relayError;

  ViewerState copyWith({
    ViewerPhase? phase,
    ViewerStatus? status,
    BrowserStatus? browser,
    bool? browserMissing,
    Uint8List? frame,
    bool clearFrame = false,
    ViewerSurface? frameSurface,
    ViewerStats? stats,
    ViewerError? error,
    bool? relayError,
    MediaPath? media,
    bool clearMedia = false,
    ViewerMediaStats? mediaStats,
    Object? video,
    bool? connectingMedia,
    List<String>? notes,
  }) =>
      ViewerState(
        phase: phase ?? this.phase,
        status: status ?? this.status,
        browser: browser ?? this.browser,
        browserMissing: browserMissing ?? this.browserMissing,
        frame: clearFrame ? null : frame ?? this.frame,
        frameSurface: clearFrame ? null : frameSurface ?? this.frameSurface,
        stats: stats ?? this.stats,
        error: error ?? this.error,
        relayError: relayError ?? this.relayError,
        media: clearMedia ? null : media ?? this.media,
        mediaStats: clearMedia ? const ViewerMediaStats() : mediaStats ?? this.mediaStats,
        video: clearMedia ? null : video ?? this.video,
        connectingMedia: connectingMedia ?? this.connectingMedia,
        notes: notes ?? this.notes,
      );
}

/// Watches one desktop of a Computer: a grant from the CP, status every 2 s, and screenshots at [frameInterval] or, with
/// [video] and [peers], WebRTC video down web's ladder (mobile-computer-viewer.md §2.3, §3.1, §3.2, §6.4). The port of
/// web's `ComputerViewerSession` without input.
class ComputerViewerSession {
  ComputerViewerSession({
    required this.grant,
    required this.computerId,
    this.desktop,
    ViewerTransport? transport,
    ViewerPost? post,
    this.peers,
    bool video = false,
    Duration frameInterval = const Duration(seconds: 2),
    ViewerSurface surface = ViewerSurface.desktop,
    DateTime Function()? now,
  })  : _transport = transport ?? httpViewerTransport(),
        _post = post ?? httpViewerPost(),
        _video = video,
        _frameInterval = frameInterval,
        _surface = surface,
        _now = now ?? DateTime.now;

  /// Makes WebRTC peers; null keeps this session on screenshots.
  final ViewerPeerFactory? peers;
  final ViewerPost _post;

  /// Mints a fresh view token; throws [ApiException] when the CP refuses.
  final Future<ViewerGrant> Function() grant;
  final String computerId;

  /// The agent desktop to watch; null or `main` for the main one.
  final String? desktop;
  final ViewerTransport _transport;
  final DateTime Function() _now;

  static const statusInterval = Duration(seconds: 2);

  final ValueNotifier<ViewerState> state = ValueNotifier(const ViewerState());

  ViewerGrant? _grant;
  int _relayIndex = 0;
  bool _stopped = false;
  bool _framesPaused = false;
  Duration _frameInterval;
  ViewerSurface _surface;
  Timer? _renewTimer;
  Timer? _statusTimer;
  Timer? _frameTimer;
  bool _frameInFlight = false;
  final List<(DateTime, int)> _samples = [];

  bool get stopped => _stopped;
  ViewerSurface get surface => _surface;
  Duration get frameInterval => _frameInterval;
  bool get video => _video;
  bool _video;

  /// Video on or off; off (or no [peers]) is screenshots. Takes effect at once on a running session.
  set video(bool on) {
    if (on == _video) return;
    _video = on;
    if (_stopped || _grant == null) return;
    if (on) {
      unawaited(_connectMedia());
    } else {
      _cancelMedia();
      state.value = state.value.copyWith(clearMedia: true, connectingMedia: false);
      _restartFrames(now: true);
    }
  }

  /// How often frames are pulled; the next pull uses it.
  set frameInterval(Duration d) {
    if (d == _frameInterval) return;
    _frameInterval = d;
    _restartFrames();
  }

  /// Switches between the desktop and the browser's front tab; the last frame stays until the next one arrives.
  set surface(ViewerSurface s) {
    if (s == _surface) return;
    _surface = s;
    _samples.clear();
    // Each surface has its own peer: desktop video, or Browser frames over the DataChannel.
    if (_peer != null || state.value.connectingMedia) {
      _cancelMedia();
      state.value = state.value.copyWith(clearMedia: true, connectingMedia: false);
    }
    if (_video && peers != null && _grant != null && !_stopped) unawaited(_connectMedia());
    _restartFrames(now: true);
  }

  /// No frames while the picture is off screen; status keeps going.
  set framesPaused(bool paused) {
    if (paused == _framesPaused) return;
    _framesPaused = paused;
    if (paused) {
      _frameTimer?.cancel();
    } else {
      _restartFrames(now: true);
    }
  }

  Future<void> start() async {
    final ViewerGrant first;
    try {
      first = await grant();
    } on ApiException catch (e) {
      _end(ViewerError.fromStatus(e.status));
      return;
    } catch (_) {
      _end(const ViewerError(ViewerErrorKind.network));
      return;
    }
    // Stopped while the grant was out: the token is not kept.
    if (_stopped) return;
    _grant = first;
    if (_grant!.relays.isEmpty) {
      _end(const ViewerError(ViewerErrorKind.unavailable));
      return;
    }
    _scheduleRenewal();
    await _pollStatus();
    if (_stopped) return;
    _statusTimer = Timer.periodic(statusInterval, (_) => _pollStatus());
    _restartFrames(now: true);
    if (_video && peers != null) unawaited(_connectMedia());
  }

  /// Ends watching: timers stop, the frame is dropped, the token is forgotten.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _cancelTimers();
    _cancelMedia();
    _grant = null;
    state.value = state.value.copyWith(clearFrame: true, clearMedia: true, connectingMedia: false);
  }

  void dispose() {
    stop();
    state.dispose();
  }

  void _cancelTimers() {
    _renewTimer?.cancel();
    _statusTimer?.cancel();
    _frameTimer?.cancel();
  }

  void _end(ViewerError error) {
    // Already stopped (or disposed): nothing to report.
    if (_stopped) return;
    _stopped = true;
    _cancelTimers();
    _cancelMedia();
    _grant = null;
    state.value = state.value
        .copyWith(phase: ViewerPhase.ended, error: error, clearFrame: true, clearMedia: true, connectingMedia: false);
  }

  // ---- renewal ----

  void _scheduleRenewal([Duration? after]) {
    _renewTimer?.cancel();
    final delay = after ?? Duration(milliseconds: viewerRenewalDelayMs(_grant!.expiresInMs));
    _renewTimer = Timer(delay, () => _renew());
  }

  Future<bool> _renew() async {
    if (_stopped) return false;
    try {
      final fresh = await grant();
      if (_stopped) return false;
      _grant = fresh;
      _scheduleRenewal();
      // A live peer gets the new token too, or the desktop closes it when the old one lapses.
      final channel = _channel;
      if (channel != null && channel.open) channel.send(jsonEncode({'seq': ++_seq, 'type': 'auth', 'token': fresh.token}));
      return true;
    } on ApiException catch (e) {
      if (_stopped) return false;
      // A device signed out answers 401; revoked, removed or offline end the viewing too.
      if (e.status == 401 || viewerRenewalFailure(e.status) == RenewalFailure.terminate) {
        _end(ViewerError.fromStatus(e.status));
        return false;
      }
      _scheduleRenewal(const Duration(milliseconds: viewerRenewRetryMs));
      return false;
    } catch (_) {
      if (!_stopped) _scheduleRenewal(const Duration(milliseconds: viewerRenewRetryMs));
      return false;
    }
  }

  // ---- relay calls ----

  Uri _url(int index, String endpoint) =>
      Uri.parse('${computerViewerBase(_grant!.relays[index], computerId, desktop)}/$endpoint');

  /// One GET; the next relay is tried only when the desktop is not attached to this one or it cannot be reached.
  Future<ViewerResponse> api(String endpoint, {bool retried = false}) async {
    final g = _grant;
    if (g == null) throw StateError('viewer not started');
    final relays = g.relays.length;
    Object lastError = const SocketException('no relay reached the computer');
    var detached = 0;
    for (var attempt = 0; attempt < relays; attempt++) {
      final index = (_relayIndex + attempt) % relays;
      final ViewerResponse res;
      try {
        res = await _transport(_url(index, endpoint), g.token);
      } catch (e) {
        lastError = e;
        continue;
      }
      if (res.status == 503 && utf8.decode(res.body, allowMalformed: true).contains('computer_not_attached')) {
        detached++;
        lastError = const SocketException('the computer is not connected to any relay');
        continue;
      }
      _relayIndex = index;
      // The token lapsed between renewals: renew once and retry.
      if (res.status == 401 && !retried && await _renew()) return api(endpoint, retried: true);
      return res;
    }
    // No relay holds the desktop's link: ask the CP, which ends the viewing if it was revoked or went offline.
    if (detached == relays && !retried && await _renew()) return api(endpoint, retried: true);
    throw lastError;
  }

  // ---- status ----

  Future<void> _pollStatus() async {
    if (_stopped) return;
    try {
      final res = await api('status');
      if (_stopped) return;
      if (res.status == 200) {
        state.value = state.value.copyWith(
          phase: ViewerPhase.live,
          status: ViewerStatus.fromJson(res.json()),
          relayError: false,
        );
      }
    } catch (_) {
      if (!_stopped) state.value = state.value.copyWith(relayError: true);
    }
    if (!_stopped && !state.value.browserMissing) await _pollBrowser();
  }

  Future<void> _pollBrowser() async {
    try {
      final res = await api('browser');
      if (_stopped) return;
      if (res.status == 404) {
        state.value = state.value.copyWith(browserMissing: true);
        return;
      }
      if (res.status == 200) state.value = state.value.copyWith(browser: BrowserStatus.fromJson(res.json()));
    } catch (_) {
      // The browser status is optional; the next poll retries.
    }
  }


  // ---- media (WebRTC, §3.2) ----

  static const _timeouts = mediaLadderTimeouts;
  static const _labels = {MediaTransport.direct: 'Direct', MediaTransport.stun: 'Peer to peer', MediaTransport.turn: 'TURN'};

  ViewerPeer? _peer;
  ViewerChannel? _channel;
  Timer? _pingTimer;
  Timer? _statsTimer;
  int _seq = 0;
  int _ladderGen = 0;

  /// Walks web's ladder; the first transport that connects carries the desktop, else screenshots continue.
  Future<void> _connectMedia() async {
    final factory = peers;
    final g = _grant;
    if (factory == null || g == null || _stopped || !_video) return;
    final gen = ++_ladderGen;
    _mediaSurface = _surface;
    final notes = <String>[];
    final ladder = viewerLadder(
      stunUrls: g.stunUrls,
      iceServers: g.iceServers.length,
      directMedia: g.directMedia,
      webrtc: state.value.status?.webrtc,
      browser: _mediaSurface == ViewerSurface.browser,
    );
    if (ladder.unavailable != null) {
      state.value = state.value.copyWith(notes: ['WebRTC: ${ladder.unavailable}']);
      return;
    }
    state.value = state.value.copyWith(connectingMedia: true);
    for (final transport in ladder.transports) {
      try {
        await _connectPeer(factory, transport, gen);
        if (_stale(gen)) return;
        var path = switch (transport) {
          MediaTransport.direct => MediaPath.direct,
          MediaTransport.stun => MediaPath.p2p,
          MediaTransport.turn => MediaPath.turn,
        };
        // A full-ICE session that settled on host candidates on both ends is direct.
        if (transport == MediaTransport.stun) {
          final route = await _peer?.selectedRoute();
          if (route != null && route.$1 == 'host' && route.$2 == 'host') path = MediaPath.direct;
        }
        _frameTimer?.cancel();
        state.value = state.value.copyWith(media: path, connectingMedia: false, notes: notes);
        _statsTimer?.cancel();
        _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) => _sampleStats());
        return;
      } catch (e) {
        // A stale attempt says nothing: a newer one owns the peer and the state now.
        if (_stale(gen)) return;
        notes.add('${_labels[transport]}: $e');
      }
    }
    if (ladder.turnMissing) notes.add('TURN: not configured');
    state.value = state.value.copyWith(clearMedia: true, connectingMedia: false, notes: notes);
    _restartFrames(now: true);
  }

  bool _stale(int gen) => _stopped || gen != _ladderGen || !_video || _surface != _mediaSurface;

  /// The surface the peer under way is for.
  ViewerSurface? _mediaSurface;

  /// The Browser view's frame size in device pixels, which the desktop's screencast fits within (§6.4).
  ({int width, int height}) browserViewport = (width: 1280, height: 1024);
  final _assembler = BrowserFrameAssembler();
  DateTime? _pingAt;

  Future<void> _connectPeer(ViewerPeerFactory factory, MediaTransport transport, int gen) async {
    final g = _grant!;
    final browser = _mediaSurface == ViewerSurface.browser;
    final offerRes = await apiPost('rtc/offer', {
      'transport': transport.name,
      if (browser)
        'browser': {
          'maxWidth': browserViewport.width.clamp(64, 2048),
          'maxHeight': browserViewport.height.clamp(64, 2048),
        },
    });
    final offer = offerRes.json();
    if (offerRes.status != 200) throw StateError(asStr(offer['message']) ?? asStr(offer['error']) ?? 'HTTP ${offerRes.status}');
    if (_stale(gen)) throw StateError('viewer stopped');
    final config = switch (transport) {
      MediaTransport.turn => {'iceServers': g.iceServers, 'iceTransportPolicy': 'relay'},
      MediaTransport.stun => {
          'iceServers': [
            {'urls': g.stunUrls}
          ]
        },
      MediaTransport.direct => {'iceServers': <Object>[]},
    };
    final peer = await factory(config);
    if (_stale(gen)) {
      await peer.close();
      throw StateError('viewer stopped');
    }
    _peer = peer;
    try {
      await _negotiate(peer, transport, offer, gen);
    } catch (_) {
      // This attempt's peer only: a newer attempt may own `_peer` by now.
      if (_peer == peer) {
        _closePeer();
      } else {
        unawaited(peer.close().catchError((_) {}));
      }
      rethrow;
    }
  }

  Future<void> _negotiate(ViewerPeer peer, MediaTransport transport, Map<String, dynamic> offer, int gen) async {
    final id = asStr(offer['id']) ?? '';
    peer.channels.listen((c) => _peer == peer ? _attachChannel(c) : c.close());
    peer.videoStreams.listen((v) {
      if (_peer == peer) state.value = state.value.copyWith(video: v);
    });
    var established = false;
    final connected = Completer<void>();
    // Handled from the start: a deadline that passes during slow signalling must not surface as an unhandled error.
    unawaited(connected.future.catchError((_) {}));
    final timer = Timer(_timeouts[transport]!, () {
      if (!connected.isCompleted) connected.completeError(StateError('no connection within ${_timeouts[transport]!.inSeconds} s'));
    });
    peer.connectionStates.listen((s) {
      if (s == 'connected' && !connected.isCompleted) {
        established = true;
        timer.cancel();
        connected.complete();
      } else if (s == 'failed' && !connected.isCompleted) {
        timer.cancel();
        connected.completeError(StateError('ICE failed'));
      }
      // Once live, a dropped peer walks the ladder again instead of freezing.
      if (established && _peer == peer && (s == 'failed' || s == 'closed' || s == 'disconnected')) _mediaDropped();
    });
    try {
      await peer.setRemoteOffer(asStr(offer['sdp']) ?? '');
      if (transport == MediaTransport.stun) {
        await _trickle(peer, id, (offer['candidates'] as num?)?.toInt() ?? 0, connected.future);
        return;
      }
      await peer.answer();
      // No trickle: the answer carries every candidate, TURN relays included.
      await peer.gathered(transport == MediaTransport.turn ? const Duration(seconds: 8) : const Duration(seconds: 3));
      final answer = await apiPost('rtc/answer', {'id': id, 'sdp': await peer.localSdp() ?? ''});
      if (answer.status != 200) throw StateError(asStr(answer.json()['message']) ?? 'HTTP ${answer.status}');
      if (_stale(gen)) throw StateError('viewer stopped');
      await connected.future;
    } finally {
      timer.cancel();
    }
  }

  /// The punched path answers at once and trickles over the relay: ours up, the desktop's late ones polled down.
  Future<void> _trickle(ViewerPeer peer, String id, int inOffer, Future<void> connected) async {
    var settled = false;
    Future<void> sent = Future.value();
    peer.localCandidates.listen((c) {
      // In order and after the answer; a lost candidate costs only that pair.
      sent = sent.then((_) => apiPost('rtc/candidate', {'id': id, 'candidate': c}).then((_) {}, onError: (_) {}));
    });
    final sdp = await peer.answer();
    final answered = apiPost('rtc/answer', {'id': id, 'sdp': sdp});
    sent = answered.then((_) {}, onError: (_) {});
    final answer = await answered;
    if (answer.status != 200) throw StateError(asStr(answer.json()['message']) ?? 'HTTP ${answer.status}');
    Future<void> poll() async {
      var after = inOffer;
      while (!settled && !_stopped && _peer == peer) {
        try {
          final res = await apiPost('rtc/candidates', {'id': id, 'after': after});
          if (res.status != 200) return;
          final late = res.json();
          final list = asList(late['candidates']);
          after += list.length;
          for (final c in list) {
            await peer.addCandidate(asMap(c)).catchError((_) {});
          }
          if (late['done'] == true && list.isEmpty) return;
        } catch (_) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }

    unawaited(poll());
    try {
      await connected;
    } finally {
      settled = true;
    }
  }

  void _attachChannel(ViewerChannel channel) {
    if (_stopped) {
      unawaited(channel.close());
      return;
    }
    _channel = channel;
    _pingTimer?.cancel();
    // A ping every 2 s keeps the desktop's session; it closes one silent for 10 s.
    _lastPong = _now();
    _pingTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_channel != channel) return;
      // The desktop answers every ping; ten silent seconds mean it closed the session, which ICE may not notice.
      if (state.value.media != null && _now().difference(_lastPong) > pongTimeout) {
        _mediaDropped();
        return;
      }
      if (channel.open) {
        _pingAt = _now();
        channel.send('ping');
      }
    });
    channel.messages.listen((m) {
      if (_channel != channel || _stopped) return;
      final binary = m.binary;
      if (binary != null) {
        // Browser frames: reassembled from ACBF chunks, shown like a pulled one.
        if (_surface != ViewerSurface.browser || _mediaSurface != ViewerSurface.browser) return;
        final chunks = _assembler.push(binary);
        if (chunks != null) _showPushedFrame(BrowserFrameAssembler.join(chunks));
        return;
      }
      if (m.text == 'pong') _lastPong = _now();
      // The desktop closed this session (agentconnect #4730): replace the peer rather than sit on a frozen picture.
      if (m.text != null && m.text!.startsWith('{') && asMap(_tryJson(m.text!))['type'] == 'closed') {
        _mediaDropped();
        return;
      }
      if (m.text == 'pong' && _pingAt != null && _mediaSurface == ViewerSurface.browser) {
        final rtt = _now().difference(_pingAt!).inMilliseconds;
        state.value = state.value.copyWith(mediaStats: ViewerMediaStats(rttMs: rtt));
      }
    }, onDone: () {
      // The desktop closed the channel while the peer still looked up.
      if (_channel == channel) _mediaDropped();
    });
  }

  static Object? _tryJson(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  void _showPushedFrame(Uint8List jpeg) {
    final at = _now();
    _samples.add((at, jpeg.length));
    _samples.removeWhere((s) => at.difference(s.$1) > const Duration(seconds: 10));
    final span = at.difference(_samples.first.$1).inMilliseconds;
    final bytes = _samples.fold<int>(0, (sum, s) => sum + s.$2);
    state.value = state.value.copyWith(
      frame: jpeg,
      frameSurface: ViewerSurface.browser,
      relayError: false,
      stats: ViewerStats(frameBytes: jpeg.length, kbps: span >= 1000 ? bytes * 8 / span : null),
    );
  }

  Future<void> _sampleStats() async {
    final peer = _peer;
    if (peer == null || _stopped) return;
    try {
      final st = await peer.stats();
      // The Browser view's RTT comes from its pings; its frames carry the rest.
      if (st != null && _peer == peer && !_stopped && _mediaSurface == ViewerSurface.desktop) {
        state.value = state.value.copyWith(mediaStats: st);
        // Desktop video never pauses; no byte for 10 s means an older desktop dropped the session but still pongs.
        final now = _now();
        final bytes = st.bytesReceived;
        if (bytes != null && bytes > _videoBytes) {
          _videoBytes = bytes;
          _videoAt = now;
        } else {
          _videoAt ??= now;
          if (state.value.media != null && now.difference(_videoAt!) > stalledVideo) _mediaDropped();
        }
      }
    } catch (_) {
      // Stats are a nicety.
    }
  }

  /// How long a live peer may go without a pong before it counts as dropped.
  static const pongTimeout = Duration(seconds: 10);

  /// How long live desktop video may go without a received byte before it counts as dropped.
  static const stalledVideo = Duration(seconds: 10);
  int _videoBytes = -1;
  DateTime? _videoAt;
  DateTime _lastPong = DateTime.fromMillisecondsSinceEpoch(0);

  /// A live peer stopped: screenshots carry on and the ladder is walked again.
  void _mediaDropped() {
    if (state.value.media == null || _stopped) return;
    _closePeer();
    state.value = state.value.copyWith(clearMedia: true);
    _restartFrames(now: true);
    unawaited(_connectMedia());
  }

  /// Stops any ladder under way and closes the peer.
  void _cancelMedia() {
    _ladderGen++;
    _closePeer();
  }

  void _closePeer() {
    _videoBytes = -1;
    _videoAt = null;
    _pingTimer?.cancel();
    _statsTimer?.cancel();
    final peer = _peer;
    final channel = _channel;
    _peer = null;
    _channel = null;
    if (channel != null) unawaited(channel.close().catchError((_) {}));
    if (peer != null) unawaited(peer.close().catchError((_) {}));
  }

  /// One POST; only `rtc/offer` may go to another relay after a request that never left, as web does.
  Future<ViewerResponse> apiPost(String endpoint, Map<String, dynamic> body, {bool retried = false}) async {
    final g = _grant;
    if (g == null) throw StateError('viewer not started');
    final relays = g.relays.length;
    Object lastError = const SocketException('no relay reached the computer');
    var detached = 0;
    for (var attempt = 0; attempt < relays; attempt++) {
      final index = (_relayIndex + attempt) % relays;
      final ViewerResponse res;
      try {
        res = await _post(_url(index, endpoint), g.token, body);
      } catch (e) {
        if (endpoint != 'rtc/offer') rethrow;
        lastError = e;
        continue;
      }
      if (res.status == 503 && utf8.decode(res.body, allowMalformed: true).contains('computer_not_attached')) {
        detached++;
        lastError = const SocketException('the computer is not connected to any relay');
        continue;
      }
      _relayIndex = index;
      if (res.status == 401 && !retried && await _renew()) return apiPost(endpoint, body, retried: true);
      return res;
    }
    if (detached == relays && !retried && await _renew()) return apiPost(endpoint, body, retried: true);
    throw lastError;
  }

  // ---- frames ----

  void _restartFrames({bool now = false}) {
    _frameTimer?.cancel();
    // A live peer carries the picture (desktop video or pushed Browser frames); pulls stop meanwhile.
    final mediaLive = state.value.media != null && _mediaSurface == _surface;
    if (_stopped || _framesPaused || _grant == null || mediaLive) return;
    _frameTimer = Timer(now ? Duration.zero : _frameInterval, _pullFrame);
  }

  Future<void> _pullFrame() async {
    if (_stopped || _framesPaused || _frameInFlight) return;
    final surface = _surface;
    // A browser without a front tab has nothing to show.
    if (surface == ViewerSurface.browser && state.value.browser?.frontPageId == null) {
      _restartFrames();
      return;
    }
    _frameInFlight = true;
    final started = _now();
    try {
      final res = await api(surface == ViewerSurface.browser ? 'browser/frame' : 'frame');
      if (_stopped || surface != _surface) return;
      // A live peer took over while this pull was out: its frames are newer, so this one is dropped.
      if (state.value.media != null && _mediaSurface == surface) return;
      if (res.status == 200 && res.body.isNotEmpty) {
        final at = _now();
        _samples.add((at, res.body.length));
        _samples.removeWhere((s) => at.difference(s.$1) > const Duration(seconds: 10));
        final span = at.difference(_samples.first.$1).inMilliseconds;
        final bytes = _samples.fold<int>(0, (sum, s) => sum + s.$2);
        state.value = state.value.copyWith(
          frame: res.body,
          frameSurface: surface,
          relayError: false,
          stats: ViewerStats(
            frameMs: at.difference(started).inMilliseconds,
            frameBytes: res.body.length,
            kbps: span >= 1000 ? bytes * 8 / span : null,
          ),
        );
      }
    } catch (_) {
      if (!_stopped) state.value = state.value.copyWith(relayError: true);
    } finally {
      _frameInFlight = false;
      // A switch or a new rate while this pull was out fired a timer that found it busy: pull again now.
      if (!(_frameTimer?.isActive ?? false)) _restartFrames(now: surface != _surface);
    }
  }
}

/// The default POST: `dart:io`, JSON, a 20 s limit, and nothing logged.
ViewerPost httpViewerPost() {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  return (url, token, body) async {
    final req = await http.postUrl(url);
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
      ..set(HttpHeaders.userAgentHeader, 'AgentConnect-iOS/1.0')
      ..contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close().timeout(const Duration(seconds: 20));
    final builder = BytesBuilder(copy: false);
    await res.forEach(builder.add).timeout(const Duration(seconds: 20));
    return ViewerResponse(res.statusCode, builder.takeBytes());
  };
}

/// The default transport: `dart:io` with no cache, a 20 s limit, and nothing logged.
ViewerTransport httpViewerTransport() {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  return (url, token) async {
    final req = await http.getUrl(url);
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set(HttpHeaders.userAgentHeader, 'AgentConnect-iOS/1.0');
    final res = await req.close().timeout(const Duration(seconds: 20));
    final builder = BytesBuilder(copy: false);
    await res.forEach(builder.add).timeout(const Duration(seconds: 20));
    return ViewerResponse(res.statusCode, builder.takeBytes(), contentType: res.headers.contentType?.mimeType);
  };
}
