// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart' show ApiException;
import '../api/computers.dart';
import '../api/models.dart';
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
  });
  final String mode;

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
    );
  }
}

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
  });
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
      );
}

/// Watches one desktop of a Computer over HTTP: a grant from the CP, status every 2 s, and frames at [frameInterval]
/// (mobile-computer-viewer.md §2.3, §3.1, §6.4). The port of web's `ComputerViewerSession` without WebRTC or input.
class ComputerViewerSession {
  ComputerViewerSession({
    required this.grant,
    required this.computerId,
    this.desktop,
    ViewerTransport? transport,
    Duration frameInterval = const Duration(seconds: 2),
    ViewerSurface surface = ViewerSurface.desktop,
    DateTime Function()? now,
  })  : _transport = transport ?? httpViewerTransport(),
        _frameInterval = frameInterval,
        _surface = surface,
        _now = now ?? DateTime.now;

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
  }

  /// Ends watching: timers stop, the frame is dropped, the token is forgotten.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _cancelTimers();
    _grant = null;
    state.value = state.value.copyWith(clearFrame: true);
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
    _grant = null;
    state.value = state.value.copyWith(phase: ViewerPhase.ended, error: error, clearFrame: true);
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

  // ---- frames ----

  void _restartFrames({bool now = false}) {
    _frameTimer?.cancel();
    if (_stopped || _framesPaused || _grant == null) return;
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
