import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show MediaStream, RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit;

import '../../core/api/api_client.dart';
import '../../core/api/computers.dart';
import '../../core/artifacts/cellular.dart';
import '../../core/auth/app_state.dart';
import '../../core/computer/operator.dart';
import '../../core/computer/video_availability.dart';
import '../../core/computer/viewer_media.dart';
import '../../core/computer/viewer_session.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../files/workspace_files.dart';

/// Frame rates (mobile-computer-viewer.md §3.1): every 2 s on Wi-Fi, every 5 s on a mobile network, 1 s when "Faster".
const desktopFrameWifi = Duration(seconds: 2);
const desktopFrameCellular = Duration(seconds: 5);
const desktopFrameFaster = Duration(seconds: 1);

/// The Browser view's JPEGs are smaller (§6.4): every second on Wi-Fi or when "Faster", every 3 s on a mobile network.
const browserFrameWifi = Duration(seconds: 1);
const browserFrameCellular = Duration(seconds: 3);

/// Watching pauses after this long without a touch, so a phone left on a desk does not stream for hours.
const watchIdleLimit = Duration(minutes: 10);

/// Watching stops when the app stays inactive this long (Control Center, the app switcher).
const inactiveLimit = Duration(seconds: 5);

/// Forgets that video over mobile data was accepted (tests).
@visibleForTesting
void debugResetComputerVideoConsent() => _ComputerPaneState._cellularVideoAccepted = false;

/// The session's Computer tab: the focused agent's Computers, who operates each, and a watch-only viewer
/// (mobile-computer-viewer.md §6.1, §6.2). [active]: the tab is on screen; frames stop while it is not.
class ComputerPane extends StatefulWidget {
  const ComputerPane({
    super.key,
    required this.ws,
    this.active = true,
    this.openFullScreen,
    this.transport,
    this.post,
    this.peers,
    this.videoView,
  });
  final WorkspaceRef ws;
  final bool active;

  /// The viewer API transport; tests answer it from memory.
  @visibleForTesting
  final ViewerTransport? transport;

  /// The signalling POSTs; tests answer them from memory.
  @visibleForTesting
  final ViewerPost? post;

  /// Makes WebRTC peers; tests pass fakes. The default is flutter_webrtc.
  @visibleForTesting
  final ViewerPeerFactory? peers;

  /// Draws a remote video stream; tests pass a stand-in for the platform view.
  @visibleForTesting
  final Widget Function(Object stream)? videoView;

  /// Shows the full-screen viewer; the default pushes [ComputerFullScreen] on the window's navigator. [onActivity] is
  /// called for each touch there, so the idle pause counts it.
  final void Function(BuildContext context, ComputerViewerSession session, String title, VoidCallback onActivity)?
      openFullScreen;

  /// Whether [ws]'s agent has Computers, which is when the tab is offered.
  static bool offered(WorkspaceRef ws) => ws.agent?.computers?.any ?? false;

  @override
  State<ComputerPane> createState() => _ComputerPaneState();
}

enum _Paused { background, idle }

class _ComputerPaneState extends State<ComputerPane> with WidgetsBindingObserver {
  /// Video over mobile data was accepted once in this run of the app (§3.3: remembered for the session).
  static bool _cellularVideoAccepted = false;


  /// The deployment lets the app play video (`computerViewer.appVideo`).
  bool _appVideo = false;

  static const _refresh = Duration(seconds: 15);
  List<Computer>? _computers;
  Object? _loadError;
  String? _selected;
  String? _chosenDesktop;
  Map<String, String> _members = const {};
  Timer? _refreshTimer;

  ComputerViewerSession? _session;
  _Paused? _paused;
  bool _cellular = false;
  bool _faster = false;
  bool _covered = false;

  /// The surface the member picked; null follows the browser while it runs, as the console's dock does.
  ViewerSurface? _chosenSurface;
  Timer? _idleTimer;
  Timer? _inactiveTimer;

  ApiClient get _client => AppScope.read(context).client;
  String? get _org => AppScope.read(context).current?.orgId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
      _loadMembers();
      _syncActive();
      ComputerVideoAvailability.of(_client).then((on) {
        if (mounted && on != _appVideo) setState(() => _appVideo = on);
      });

    });
  }

  @override
  void didUpdateWidget(ComputerPane old) {
    super.didUpdateWidget(old);
    if (old.ws.agentId != widget.ws.agentId) {
      _stopWatching();
      _chosenDesktop = null;
      _selected = null;
      _computers = null;
      _load();
    }
    if (old.active != widget.active) _syncActive();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _idleTimer?.cancel();
    _inactiveTimer?.cancel();
    _session?.dispose();
    super.dispose();
  }

  // ---- data ----

  void _syncActive() {
    _refreshTimer?.cancel();
    if (widget.active) _refreshTimer = Timer.periodic(_refresh, (_) => _load());
    _session?.framesPaused = !widget.active || _covered;
  }

  Future<void> _load() async {
    final org = _org;
    final agent = widget.ws.agent?.computers;
    if (org == null || agent == null) {
      if (mounted) setState(() => _computers = const []);
      return;
    }
    try {
      final found = await Future.wait(agent.computerIds.map((id) async {
        try {
          return await _client.computer(org, id);
        } on ApiException catch (e) {
          // One this member cannot see drops out.
          if (e.status == 404 || e.status == 403) return null;
          rethrow;
        }
      }));
      final pooled = agent.managed
          ? Computer.managedOf(await _client.computers(org), widget.ws.agentId, widget.ws.sessionId)
          : const <Computer>[];
      if (!mounted) return;
      setState(() {
        _computers = [...found.whereType<Computer>(), ...pooled];
        _loadError = null;
      });
    } catch (e) {
      // A failed read keeps what the last good one saw.
      if (mounted) setState(() => _loadError = _computers == null ? e : null);
    }
  }

  Future<void> _loadMembers() async {
    final org = _org;
    if (org == null) return;
    try {
      final list = await _client.members(org);
      if (!mounted) return;
      setState(() => _members = {for (final m in list) if (m.label != null) m.userId: m.label!});
    } catch (_) {
      // Names are a nicety: a member shows as "a member".
    }
  }

  Computer? get _computer {
    final list = _computers;
    if (list == null || list.isEmpty) return null;
    return list.where((c) => c.id == _selected).firstOrNull ?? list.first;
  }

  /// The desktop to show: the one chosen, else the focused agent's own, else the main one.
  String _desktopOf(Computer c) {
    final chosen = _chosenDesktop;
    if (chosen != null && (chosen == 'main' || (c.desktops?.any((d) => d.id == chosen) ?? false))) return chosen;
    return c.desktopOf(widget.ws.agentId)?.id ?? 'main';
  }

  Map<String, String> get _agentNames => {
        for (final a in AppScope.read(context).orgData?.agents ?? const []) a.id: a.label,
      };

  // ---- watching ----

  Duration _rateFor(ViewerSurface surface) => surface == ViewerSurface.browser
      ? (_faster || !_cellular ? browserFrameWifi : browserFrameCellular)
      : (_faster ? desktopFrameFaster : (_cellular ? desktopFrameCellular : desktopFrameWifi));

  /// The browser while it runs unless the member chose the desktop; the desktop when it is not running.
  ViewerSurface _surfaceFor(ViewerState st) {
    final usable = !st.browserMissing && (st.browser?.usable ?? false);
    if (!usable) return ViewerSurface.desktop;
    return _chosenSurface ?? ViewerSurface.browser;
  }

  void _followSurface() {
    final s = _session;
    if (s == null || s.stopped) return;
    final want = _surfaceFor(s.state.value);
    if (want == s.surface) return;
    s.surface = want;
    s.frameInterval = _rateFor(want);
    if (mounted) setState(() {});
  }

  void _pickSurface(ViewerSurface surface) {
    _chosenSurface = surface;
    _followSurface();
    _touch();
  }

  Future<void> _watch() async {
    final c = _computer;
    final org = _org;
    if (c == null || org == null) return;
    _stopWatching();
    _cellular = await CellularAsk.onCellular();
    // The deployment's switch, read again at each Watch (§7.1).
    final appVideo = await ComputerVideoAvailability.of(_client);
    if (!mounted) return;
    if (appVideo != _appVideo) setState(() => _appVideo = appVideo);
    final desktop = _desktopOf(c);
    final session = ComputerViewerSession(
      grant: () => _client.computerViewer(org, c.id, desktop: desktop == 'main' ? null : desktop),
      computerId: c.id,
      desktop: desktop,
      frameInterval: _rateFor(ViewerSurface.desktop),
      transport: widget.transport,
      post: widget.post,
      peers: widget.peers ?? webRtcPeer,
      // Video by default on Wi-Fi; on a mobile network only once the member accepted the data notice (§3.3).
      video: _appVideo && (!_cellular || _cellularVideoAccepted),
    );
    session.framesPaused = !widget.active || _covered;
    // Pushed Browser frames are sized for this screen (§6.4).
    final mq = MediaQuery.of(context);
    session.browserViewport = (
      width: (mq.size.width * mq.devicePixelRatio).round(),
      height: (mq.size.height * mq.devicePixelRatio).round(),
    );
    session.state.addListener(_followSurface);
    setState(() {
      _session = session;
      _paused = null;
    });
    _touch();
    await session.start();
  }

  void _stopWatching({_Paused? paused}) {
    _idleTimer?.cancel();
    final s = _session;
    if (s == null) return;
    _session = null;
    s.state.removeListener(_followSurface);
    s.dispose();
    if (mounted) setState(() => _paused = paused);
  }

  /// A touch on the viewer keeps watching going; ten idle minutes pause it.
  void _touch() {
    _idleTimer?.cancel();
    if (_session == null) return;
    _idleTimer = Timer(watchIdleLimit, () => _stopWatching(paused: _Paused.idle));
  }

  Future<void> _toggleVideo() async {
    final s = _session;
    if (s == null) return;
    _touch();
    if (s.video) {
      s.video = false;
      setState(() {});
      return;
    }
    if (_cellular && !_cellularVideoAccepted) {
      final l = AppLocalizations.of(context);
      final browser = s.surface == ViewerSurface.browser;
      final ok = await confirmDialog(context,
          title: browser ? l.computerLiveTitle : l.computerVideoTitle,
          body: browser ? l.computerLiveBody : l.computerVideoBody,
          cancel: l.computerCancel,
          confirm: browser ? l.computerLiveConfirm : l.computerVideoConfirm);
      if (ok != true || !mounted || _session != s) return;
      _cellularVideoAccepted = true;
    }
    s.video = true;
    setState(() {});
  }

  Future<void> _toggleFaster() async {
    final l = AppLocalizations.of(context);
    if (!_faster && _cellular) {
      final ok = await confirmDialog(context,
          title: l.computerFasterTitle, body: l.computerFasterBody, cancel: l.computerCancel, confirm: l.computerFasterConfirm);
      if (ok != true || !mounted) return;
    }
    setState(() => _faster = !_faster);
    final s = _session;
    if (s != null) s.frameInterval = _rateFor(s.surface);
    _touch();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        // Cover first, so the system's app-switcher snapshot does not hold the screen.
        setState(() => _covered = true);
        _session?.framesPaused = true;
        _inactiveTimer?.cancel();
        _inactiveTimer = Timer(inactiveLimit, () => _stopWatching(paused: _Paused.background));
      case AppLifecycleState.paused || AppLifecycleState.hidden || AppLifecycleState.detached:
        _inactiveTimer?.cancel();
        if (!_covered) setState(() => _covered = true);
        _stopWatching(paused: _Paused.background);
      case AppLifecycleState.resumed:
        _inactiveTimer?.cancel();
        setState(() => _covered = false);
        _session?.framesPaused = !widget.active;
    }
  }

  // ---- view ----

  String _statusWord(AppLocalizations l, String status) => switch (status) {
        'online' => l.computerStatusOnline,
        'busy' => l.computerStatusBusy,
        'paused' => l.computerStatusPaused,
        'human_in_control' => l.computerStatusTakenOver,
        'locked' => l.computerStatusLocked,
        'sleeping' => l.computerStatusAsleep,
        'revoked' => l.computerStatusRevoked,
        _ => l.computerStatusOffline,
      };

  Color _statusColor(Palette p, String status) => switch (status) {
        'online' => p.online,
        'busy' || 'human_in_control' || 'paused' || 'locked' => p.paused,
        _ => p.tertiary,
      };

  String _operatorText(AppLocalizations l, ComputerOperator o) => switch (o.kind) {
        OperatorKind.agent => o.name != null ? l.computerOperatorAgent(o.name!) : l.computerOperatorSomeAgent,
        OperatorKind.member => o.name != null ? l.computerOperatorMember(o.name!) : l.computerOperatorSomeMember,
        OperatorKind.youElsewhere => l.computerOperatorYouElsewhere,
        OperatorKind.local => l.computerOperatorLocal,
        OperatorKind.stopped => o.name != null ? l.computerOperatorStoppedBy(o.name!) : l.computerOperatorStopped,
        OperatorKind.idle => l.computerOperatorIdle,
      };

  Future<void> _pickComputer(List<Computer> list) async {
    final l = AppLocalizations.of(context);
    final picked = await showActionMenu<String>(context, note: l.computerPick, cancel: l.computerCancel, actions: [
      for (final c in list) MenuAction(c.id, AppIcons.monitor, c.name),
    ]);
    if (picked == null || picked == _computer?.id || !mounted) return;
    _stopWatching();
    setState(() {
      _selected = picked;
      _chosenDesktop = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final list = _computers;
    if (list == null) {
      if (_loadError != null) {
        return StateView(
            icon: AppIcons.monitor, title: l.computerLoadFailed, actionLabel: l.computerRetry, onAction: _load);
      }
      return const Center(child: Spinner());
    }
    final c = _computer;
    if (c == null) {
      final managed = widget.ws.agent?.computers?.managed ?? false;
      return StateView(icon: AppIcons.monitor, title: managed ? l.computerOnDemand : l.computerNone);
    }
    final desktop = _desktopOf(c);
    final session = _session;
    return Listener(
      onPointerDown: (_) => _touch(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(children: [
            Icon(AppIcons.monitor, size: 20, color: p.secondary),
            const SizedBox(width: 8),
            Expanded(
              child: list.length > 1
                  ? InkWell(
                      onTap: () => _pickComputer(list),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(children: [
                          Flexible(
                              child: Text(c.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                          Icon(AppIcons.expandMore, size: 18, color: p.secondary),
                        ]),
                      ),
                    )
                  : Text(c.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            StatusDot(color: _statusColor(p, c.status), size: 8),
            const SizedBox(width: 6),
            Text(_statusWord(l, c.status), style: TextStyle(fontSize: 13, color: p.secondary)),
          ]),
          if (c.desktops != null && c.desktops!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Segmented<String>(
              items: [
                ('main', l.computerMainDesktop),
                for (final d in c.desktops!) (d.id, l.computerAgentDesktop(_agentNames[d.agentId] ?? d.id)),
              ],
              value: desktop,
              onChanged: (v) {
                _stopWatching();
                setState(() => _chosenDesktop = v);
              },
            ),
          ],
          const SizedBox(height: 8),
          session == null
              ? Text(
                  _operatorText(
                      l,
                      resolveOperator(
                          computer: c,
                          desktop: desktop,
                          agentNames: _agentNames,
                          memberNames: _members,
                          selfUserId: AppScope.read(context).current?.userId)),
                  style: TextStyle(fontSize: 14, color: p.secondary))
              : ValueListenableBuilder<ViewerState>(
                  valueListenable: session.state,
                  builder: (_, st, _) => Text(
                      _operatorText(
                          l,
                          resolveOperator(
                              status: st.status,
                              computer: c,
                              desktop: desktop,
                              agentNames: _agentNames,
                              memberNames: _members,
                              selfUserId: AppScope.read(context).current?.userId)),
                      style: TextStyle(fontSize: 14, color: p.secondary)),
                ),
          const SizedBox(height: 12),
          if (session == null)
            _Idle(
              computer: c,
              paused: _paused,
              statusWord: _statusWord(l, c.status),
              onWatch: _watch,
            )
          else
            _Watching(
              session: session,
              covered: _covered,
              cellular: _cellular,
              faster: _faster,
              onFaster: _toggleFaster,
              onSurface: _pickSurface,
              canVideo: _appVideo,
              onVideo: _toggleVideo,
              videoView: widget.videoView ?? _defaultVideoView,
              onStop: () => _stopWatching(),
              onRetry: _watch,
              onFullScreen: () {
                _touch();
                final open = widget.openFullScreen ??
                    (ctx, s, title, act) => showComputerFullScreen(ctx, s, title, act,
                        videoView: widget.videoView ?? _defaultVideoView);
                open(context, session, c.name, _touch);
              },
            ),
        ],
      ),
    );
  }
}

/// Before watching: the reason there is nothing to watch, or a Watch button (and why watching paused).
class _Idle extends StatelessWidget {
  const _Idle({required this.computer, required this.paused, required this.statusWord, required this.onWatch});
  final Computer computer;
  final _Paused? paused;
  final String statusWord;
  final VoidCallback onWatch;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final watchable = computer.watchable;
    return AspectRatio(
      aspectRatio: 16 / 10,
      child: Container(
        decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.hairline)),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: watchable
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                if (paused != null) ...[
                  Text(l.computerResume, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: p.secondary)),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(onPressed: onWatch, icon: Icon(AppIcons.visibilityOutlined, size: 18), label: Text(l.computerWatch)),
                const SizedBox(height: 8),
                Text(l.computerViewOnly, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: p.tertiary)),
              ])
            : Text(l.computerNotWatchable(statusWord.toLowerCase()),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.secondary)),
      ),
    );
  }
}

String viewerErrorText(AppLocalizations l, ViewerError e) => switch (e.kind) {
      ViewerErrorKind.notAllowed => l.computerErrorNotAllowed,
      ViewerErrorKind.offline => l.computerErrorOffline,
      ViewerErrorKind.quota => l.computerErrorQuota,
      ViewerErrorKind.unavailable => l.computerErrorUnavailable,
      ViewerErrorKind.signedOut => l.computerErrorSignedOut,
      ViewerErrorKind.network => l.computerErrorNetwork,
      ViewerErrorKind.other => l.computerErrorOther,
    };

String _size(int bytes) => bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).round()} KB';

/// The status line under the picture (§6.1): connecting, the rate and the last frame's numbers, or why it failed.
String viewerStatusLine(AppLocalizations l, ViewerState st, Duration rate, {ViewerSurface? surface}) {
  if (st.error != null) return viewerErrorText(l, st.error!);
  if (st.status?.unavailable != null) return st.status!.unavailable!;
  final media = st.media;
  if (media != null) {
    final m = st.mediaStats;
    final path = switch (media) {
      MediaPath.direct => l.computerPathDirect,
      MediaPath.p2p => l.computerPathP2p,
      MediaPath.turn => l.computerPathTurn,
    };
    // Pushed Browser frames: the path, the last frame's size and the DataChannel's round trip.
    if (surface == ViewerSurface.browser) {
      final bytes = st.stats.frameBytes;
      return [
        l.computerBrowserLiveLine(path),
        if (bytes != null && st.frameSurface == ViewerSurface.browser) l.computerFrameStats(_size(bytes), m.rttMs ?? 0),
      ].join(' · ');
    }
    return [
      l.computerVideoLine(path),
      if (m.fps != null) l.computerVideoFps(m.fps!.round()),
      if (m.kbps != null) l.computerVideoMbps((m.kbps! / 1000).toStringAsFixed(1)),
      if (m.rttMs != null) l.computerVideoRtt(m.rttMs!),
    ].join(' · ');
  }
  if (st.connectingMedia && st.frame == null) return l.computerVideoConnecting;
  if (st.phase == ViewerPhase.connecting || st.frame == null) return l.computerConnecting;
  if (st.relayError) return l.computerReconnecting;
  final parts = [
    st.frameSurface == ViewerSurface.browser ? l.computerBrowserRateLine(rate.inSeconds) : l.computerRateLine(rate.inSeconds)
  ];
  final bytes = st.stats.frameBytes, ms = st.stats.frameMs;
  if (bytes != null && ms != null) parts.add(l.computerFrameStats(_size(bytes), ms));
  return parts.join(' · ');
}

class _Watching extends StatelessWidget {
  const _Watching({
    required this.session,
    required this.covered,
    required this.cellular,
    required this.faster,
    required this.onFaster,
    required this.onSurface,
    required this.onStop,
    required this.onRetry,
    required this.onFullScreen,
    this.canVideo = false,
    this.onVideo,
    required this.videoView,
  });
  final ComputerViewerSession session;
  final bool covered;
  final bool cellular;
  final bool faster;
  final VoidCallback onFaster;
  final ValueChanged<ViewerSurface> onSurface;

  /// The deployment allows video; the Video / Screenshots switch shows for the desktop.
  final bool canVideo;
  final VoidCallback? onVideo;
  final Widget Function(Object stream) videoView;
  final VoidCallback onStop;
  final VoidCallback onRetry;
  final VoidCallback onFullScreen;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ValueListenableBuilder<ViewerState>(
      valueListenable: session.state,
      builder: (context, st, _) {
        final ended = st.phase == ViewerPhase.ended;
        final browser = st.browser;
        final showSwitch = !ended && !st.browserMissing && browser != null && browser.available;
        final onBrowser = session.surface == ViewerSurface.browser;
        final noTab = onBrowser && browser?.front == null;
        final live = !onBrowser && st.media != null && st.video != null;
        // "Faster" only where it changes something: not over video, and the Browser view on Wi-Fi is already at 1/s.
        final canFaster = st.media == null && (faster || session.frameInterval > desktopFrameFaster);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (showSwitch) ...[
            Segmented<ViewerSurface>(
              items: [
                (ViewerSurface.desktop, l.computerSurfaceDesktop),
                (ViewerSurface.browser, l.computerSurfaceBrowser),
              ],
              value: session.surface,
              disabled: browser.usable ? const {} : const {ViewerSurface.browser},
              onChanged: onSurface,
            ),
            if (!browser.usable)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(l.computerBrowserNotRunning, style: TextStyle(fontSize: 12, color: p.tertiary)),
              ),
            const SizedBox(height: 8),
          ],
          if (onBrowser && browser != null) ...[
            BrowserChrome(browser: browser),
            const SizedBox(height: 8),
          ],
          GestureDetector(
            onTap: ended || (st.frame == null && !live) ? null : onFullScreen,
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: noTab && !ended && !covered
                    ? Text(l.computerBrowserNoTabs, style: const TextStyle(color: Colors.white70, fontSize: 14))
                    : covered
                        ? const SizedBox.shrink()
                        : live
                            ? videoView(st.video!)
                            : st.frame == null
                                ? (ended ? const SizedBox.shrink() : const Spinner())
                                : FrameImage(bytes: st.frame!),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: Text(viewerStatusLine(l, st, session.frameInterval, surface: session.surface),
                  style: TextStyle(fontSize: 12, color: st.error != null ? p.error : p.secondary)),
            ),
            if (!ended && cellular && !faster && st.media == null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(l.computerDataSaver, style: TextStyle(fontSize: 12, color: p.tertiary)),
              ),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (ended)
              TextButton(onPressed: onRetry, child: Text(l.computerRetry))
            else ...[
              TextButton.icon(
                  onPressed: st.frame == null && !live ? null : onFullScreen,
                  icon: Icon(AppIcons.openInFull, size: 16),
                  label: Text(l.computerFullScreen)),
              if (canVideo)
                TextButton(
                  onPressed: onVideo,
                  child: Text(session.video ? l.computerScreenshots : (onBrowser ? l.computerLive : l.computerVideo)),
                ),
              if (canFaster)
                TextButton(
                  onPressed: onFaster,
                  child: Text(faster ? l.computerDataSaver : l.computerFaster),
                ),
            ],
            TextButton(onPressed: onStop, child: Text(l.computerStopWatching)),
            if (st.notes.isNotEmpty && !ended)
              TextButton(
                onPressed: () => _showNotes(context, st.notes),
                child: Text(l.computerConnectionDetails),
              ),
          ]),
          if (!ended)
            Text(l.computerViewOnly, style: TextStyle(fontSize: 12, color: p.tertiary)),
        ]);
      },
    );
  }
}

/// The Browser view's read-only chrome (§6.4): the tabs, the front tab's address, and a waiting page dialog.
class BrowserChrome extends StatelessWidget {
  const BrowserChrome({super.key, required this.browser});
  final BrowserStatus browser;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final front = browser.front;
    final uri = front == null ? null : Uri.tryParse(front.url);
    final secure = uri?.scheme == 'https';
    final address = uri == null || uri.host.isEmpty ? (front?.url ?? '') : '${uri.host}${uri.path == '/' ? '' : uri.path}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (browser.pages.isNotEmpty)
        Semantics(
          label: l.computerBrowserTabs,
          // 44 pt rows of touch for 34 pt chips (AGENTS.md: every tappable thing is at least 44 × 44).
          child: SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: browser.pages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final page = browser.pages[i];
                final sel = page.id == browser.frontPageId;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: sel
                      ? null
                      : () => ScaffoldMessenger.maybeOf(context)
                          ?.showSnackBar(SnackBar(content: Text(l.computerTabViewOnly), duration: const Duration(seconds: 2))),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 180, minWidth: 44),
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sel ? p.surface : p.sunken,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: sel ? p.borderStrong : p.hairline),
                    ),
                    child: Text(page.title.isEmpty ? page.url : page.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12, fontWeight: sel ? FontWeight.w600 : FontWeight.w500, color: sel ? p.ink : p.secondary)),
                  ),
                );
              },
            ),
          ),
        ),
      if (front != null) ...[
        const SizedBox(height: 6),
        Semantics(
          label: l.computerBrowserAddress,
          child: GestureDetector(
            onLongPress: () async {
              await Clipboard.setData(ClipboardData(text: front.url));
              if (context.mounted) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l.copied)));
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: p.sunken, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(secure ? AppIcons.lockOutline : AppIcons.language, size: 14, color: p.tertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(address,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: p.secondary)),
                ),
              ]),
            ),
          ),
        ),
      ],
      if (browser.dialogMessage != null) ...[
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: p.pausedSoft, borderRadius: BorderRadius.circular(8)),
          child: Text(l.computerBrowserDialog(browser.dialogMessage!), style: TextStyle(fontSize: 13, color: p.ink)),
        ),
      ],
    ]);
  }
}

/// A frame decoded off the image cache, so nothing of the screen lingers after watching ends (§5).
class FrameImage extends StatefulWidget {
  const FrameImage({super.key, required this.bytes, this.fit = BoxFit.contain});
  final Uint8List bytes;
  final BoxFit fit;
  @override
  State<FrameImage> createState() => _FrameImageState();
}

class _FrameImageState extends State<FrameImage> {
  ui.Image? _image;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _decode(widget.bytes);
  }

  @override
  void didUpdateWidget(FrameImage old) {
    super.didUpdateWidget(old);
    if (!identical(old.bytes, widget.bytes)) _decode(widget.bytes);
  }

  Future<void> _decode(Uint8List bytes) async {
    final gen = ++_gen;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || gen != _gen) {
        frame.image.dispose();
        return;
      }
      // The last frame stays until the next is ready (no flicker).
      final old = _image;
      setState(() => _image = frame.image);
      old?.dispose();
    } catch (_) {
      // A frame that does not decode is skipped; the next one replaces it.
    }
  }

  @override
  void dispose() {
    _gen++;
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      // Fills the space it is given and fits the frame inside, centred; a bare RawImage would size itself to the frame.
      SizedBox.expand(
        child: _image == null ? null : RawImage(image: _image, fit: widget.fit, filterQuality: FilterQuality.medium),
      );
}

/// Opens the full-screen viewer over the whole window (on the Mac too, not only the side panel's column).
void showComputerFullScreen(BuildContext context, ComputerViewerSession session, String title, VoidCallback onActivity,
    {Widget Function(Object stream)? videoView}) {
  final app = AppScope.read(context);
  Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => AppScope(
      state: app,
      child: ComputerFullScreen(
        session: session,
        title: title,
        onActivity: onActivity,
        videoView: videoView ?? _defaultVideoView,
      ),
    ),
  ));
}

/// The picture on its own (§6.1): pinch to zoom and pan, double-tap to reset, a status bar that hides after a few
/// seconds and returns on a tap. It shares the tab's session; closing it keeps watching in the tab.
class ComputerFullScreen extends StatefulWidget {
  const ComputerFullScreen({
    super.key,
    required this.session,
    required this.title,
    this.onActivity,
    this.videoView = _defaultVideoView,
  });
  final ComputerViewerSession session;
  final String title;

  /// Draws the remote video when the session has it.
  final Widget Function(Object stream) videoView;

  /// A touch here: the tab's idle pause starts over.
  final VoidCallback? onActivity;
  @override
  State<ComputerFullScreen> createState() => _ComputerFullScreenState();
}

class _ComputerFullScreenState extends State<ComputerFullScreen> with WidgetsBindingObserver {
  final _zoom = TransformationController();
  bool _chrome = true;

  /// The app is not in front: the picture is hidden at once, so an app-switcher snapshot holds none of it (§5).
  bool _covered = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleHide();
    widget.session.state.addListener(_ended);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final covered = state != AppLifecycleState.resumed;
    if (covered != _covered && mounted) setState(() => _covered = covered);
  }

  NavigatorState? _nav;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _nav = Navigator.maybeOf(context);
  }

  /// Watching stopped in the tab (background, idle, Stop): leave full screen after this frame, as the tree may be tearing down.
  void _ended() {
    if (!widget.session.stopped || widget.session.state.value.phase == ViewerPhase.ended) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nav?.maybePop();
    });
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _chrome = false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hide?.cancel();
    _zoom.dispose();
    widget.session.state.removeListener(_ended);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      // Any touch here counts as activity for the tab's idle pause.
      body: Listener(
        onPointerDown: (_) => widget.onActivity?.call(),
        onPointerSignal: (_) => widget.onActivity?.call(),
        child: GestureDetector(
        onTap: () {
          setState(() => _chrome = !_chrome);
          if (_chrome) _scheduleHide();
        },
        onDoubleTap: () => _zoom.value = Matrix4.identity(),
        // Expanded: a Stack sized by its loose constraints would shrink to the bar and squeeze the picture into it.
        child: Stack(fit: StackFit.expand, children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _zoom,
              minScale: 1,
              maxScale: 6,
              child: Center(
                child: ValueListenableBuilder<ViewerState>(
                  valueListenable: widget.session.state,
                  builder: (_, st, _) => _covered
                      ? const SizedBox.shrink()
                      : st.media != null && st.video != null && widget.session.surface == ViewerSurface.desktop
                          ? widget.videoView(st.video!)
                          : st.frame == null
                              ? const Spinner()
                              : FrameImage(bytes: st.frame!),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
            opacity: _chrome ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: !_chrome,
              child: Container(
                color: Colors.black54,
                child: SafeArea(
                  bottom: false,
                  child: Row(children: [
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(AppIcons.close, color: Colors.white),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                        ValueListenableBuilder<ViewerState>(
                          valueListenable: widget.session.state,
                          builder: (_, st, _) => Text(
                              viewerStatusLine(l, st, widget.session.frameInterval, surface: widget.session.surface),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 12),
                  ]),
                ),
              ),
            ),
          ),
          ),
        ]),
        ),
      ),
    );
  }
}

Widget _defaultVideoView(Object stream) => ComputerVideoView(stream: stream);

void _showNotes(BuildContext context, List<String> notes) {
  final l = AppLocalizations.of(context);
  showAppSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.computerConnectionDetails, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SelectableText(n, style: mono(c, size: 12)),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: () => Navigator.of(c).pop(), child: Text(l.computerClose)),
        ),
      ]),
    ),
  );
}

/// The desktop's live video (flutter_webrtc), fitted and centred in the space it is given.
class ComputerVideoView extends StatefulWidget {
  const ComputerVideoView({super.key, required this.stream});
  final Object stream;
  @override
  State<ComputerVideoView> createState() => _ComputerVideoViewState();
}

class _ComputerVideoViewState extends State<ComputerVideoView> {
  final _renderer = RTCVideoRenderer();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _renderer.initialize().then((_) {
      if (!mounted) return;
      _renderer.srcObject = widget.stream as MediaStream;
      setState(() => _ready = true);
    });
  }

  @override
  void didUpdateWidget(ComputerVideoView old) {
    super.didUpdateWidget(old);
    if (_ready && !identical(old.stream, widget.stream)) _renderer.srcObject = widget.stream as MediaStream;
  }

  @override
  void dispose() {
    _renderer.srcObject = null;
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.expand(
        child: _ready
            ? RTCVideoView(_renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain)
            : const SizedBox.shrink(),
      );
}
