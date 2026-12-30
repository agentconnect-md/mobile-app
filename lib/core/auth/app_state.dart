import 'dart:async';

import 'package:flutter/material.dart' show ThemeMode, Brightness;
import 'package:flutter/foundation.dart' show listEquals, setEquals, visibleForTesting;
import 'package:flutter/widgets.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../../ui/platform.dart';
import '../approvals_controller.dart';
import '../artifacts/revision_cache.dart';
import '../artifacts/upload.dart';
import '../artifacts/web_host.dart';
import '../artifacts/web_host_native.dart';
import '../desktop/attention.dart';
import '../desktop/presence.dart';
import '../draft_store.dart';
import '../last_read_store.dart';
import '../meetings/player.dart';
import '../org_data.dart';
import '../push/fallback.dart';
import '../push/push.dart';
import '../read_state.dart';
import '../streaming/live_updates.dart';
import 'account.dart';
import 'account_store.dart';
import 'biometrics.dart';
import 'device.dart';
import 'device_link.dart';
import 'http_fetch.dart';
import 'native.dart';
import 'oauth.dart';
import 'oauth_session.dart';
import 'org_switch.dart';
import 'qr_link.dart';
import 'sign_in_flow.dart';
import 'token_store.dart';

enum SignInFailure {
  network,
  cancelled,
  other,

  /// Signed in, but the organization chosen in the browser couldn't be found.
  noOrg,
}

/// Root application state: accounts, the active API client and live updates.
class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState({
    SecretStore? secrets,
    AccountStore? store,
    Biometrics? biometrics,
    AppEnv? env,
    BuildConfig? build,
    SignInFlow Function(AppEnv env, ClientStore clients)? flow,
    QrSignInFlow Function(String redirectUri, ClientStore clients, Devices devices)? qrFlow,
    Future<DeviceInfo?> Function()? deviceInfo,
    Fetch? fetch,
  }) : secrets = secrets ?? KeychainStore(),
       biometrics = biometrics ?? Biometrics(),
       _buildOverride = build ?? (env == null ? null : BuildConfig(env: env)),
       _flowFactory = flow,
       _qrFlowFactory = qrFlow,
       _fetch = fetch ?? defaultFetch {
    this.store = store ?? AccountStore(this.secrets);
    tokens = TokenStore(this.secrets);
    clients = ClientStore(this.secrets);
    devices = Devices(secrets: this.secrets, describe: deviceInfo);
  }

  final SecretStore secrets;
  late final AccountStore store;
  late final TokenStore tokens;
  late final ClientStore clients;

  /// This install as a device of each server: installation ids, check-in, sign-out.
  late final Devices devices;
  final Biometrics biometrics;
  final BuildConfig? _buildOverride;
  final SignInFlow Function(AppEnv env, ClientStore clients)? _flowFactory;
  final QrSignInFlow Function(String redirectUri, ClientStore clients, Devices devices)? _qrFlowFactory;

  /// The organization switch's OAuth requests (metadata, token exchange).
  final Fetch _fetch;
  final Map<String, OAuthSession> _sessions = {};

  /// The server the next sign-in uses: the package's own, unless another was
  /// chosen on the sign-in page (or in the developer menu).
  AppEnv env = AppEnv.placeholder;

  /// The package's own server (xcconfig).
  AppEnv buildEnv = AppEnv.placeholder;

  /// The package has the developer menu (packages for testers only).
  bool debugMenu = false;
  AppEnv? _altEnv;

  /// The custom server last typed in (sign-in page or developer menu).
  AppEnv? customEnv;

  /// Servers first reached with a QR code (agentconnect
  /// `mobile-devices-qr-login.md` §4.2 step 5), offered at sign-in after the others.
  List<AppEnv> qrEnvs = [];
  bool ready = false;
  List<Account> accounts = [];
  Account? current;

  /// The current account's sign-in ended (revoked in the web console, or the
  /// refresh token expired). Shows the "You were signed out" screen.
  bool signInEnded = false;

  /// The system's notification permission for this app: `granted`, `denied`
  /// or `undetermined` (never asked). Notifications follow it alone (owner
  /// decision 2026-12-04): the app has no switch of its own; a person who
  /// doesn't want them turns them off in the system settings.
  String notificationStatus = 'undetermined';

  /// How long launch waits for the system's notification permission before
  /// going on without it (tests shorten it).
  static Duration notificationStatusWait = const Duration(seconds: 2);

  /// The system lets the app post notifications: they are posted, the
  /// servers push here and (Android) the background check runs.
  bool get notificationsAllowed => notificationStatus == 'granted';

  ApiClient? _client;
  LiveUpdates? _live;

  /// Per-organization state, recreated when the current account changes.
  OrgData? orgData;
  ApprovalsController? approvals;
  PreviewCache? previews;

  /// The member's read / unread state of web chats, shared with the console.
  ReadState? reads;

  /// Notifications and the app icon's badge (every platform), and on the Mac
  /// the menu bar item.
  Presence? presence;

  /// Server push registrations of every account (see `core/push`).
  PushClient? push;

  /// The notification kinds wanted on this device, for every account (Settings > Notifications).
  PushEvents pushEvents = const PushEvents();

  /// This build can receive server push (Android with Firebase set up and
  /// Google Play services; iOS). False on the Mac.
  bool pushSupported = false;
  final List<StreamSubscription<void>> _pushSubs = [];
  Set<String> _pushReadingSent = const {};
  Timer? _attentionTimer;

  /// Android: the accounts checked in the background about every 15 minutes
  /// because server push can't reach them here (see `core/push/fallback.dart`).
  /// Empty elsewhere, and while notifications are off or not allowed.
  List<String> polledAccounts = const [];

  /// What the background checks announced or saw, per account.
  final PollLedgers pollLedgers = PollLedgers();

  /// Home's Recent sessions: My chats (the default, as the console's) or All.
  RecentScope recentScope = RecentScope.mine;

  /// A phone keeps listening for a while after it goes to the back, so a
  /// reply that lands meanwhile can still be announced.
  static const backgroundListening = Duration(minutes: 3);
  Timer? _backgroundStop;
  DateTime? _pausedAt;

  /// Light / dark / system, chosen with the header toggle.
  ThemeMode themeMode = ThemeMode.system;

  ApiClient get client => _client!;

  final Map<String, ArtifactUploads> _uploads = {};
  static String _uploadsKey(Account a) => '${a.apiBase}|${a.orgId}|${a.userId}';

  /// The current account's uploads. They go on while another organization is open, and end when it signs out.
  ArtifactUploads? get artifactUploads {
    final a = current;
    if (a == null) return null;
    final session = _sessions[a.id];
    return _uploads[_uploadsKey(a)] ??
        (session == null ? null : _uploads[_uploadsKey(a)] = ArtifactUploads(ApiClient(a.apiBase, session), a.orgId));
  }

  LiveUpdates? get live => _live;
  bool get signedIn => current != null;

  /// False when the current sign-in was granted without write access.
  bool get canWrite => _sessions[current?.id]?.canWrite ?? true;

  ({String accountId, String? role})? _orgRole;

  /// The person is known to be a Viewer in the open organization, who is read-only there whatever the sign-in allows.
  /// False until [refreshOrgRole] has read the role; the server decides meanwhile.
  bool get orgViewer => _orgRole != null && _orgRole!.accountId == current?.id && _orgRole!.role == 'viewer';

  /// Reads the person's role in the open organization; a failed read keeps what was known.
  Future<void> refreshOrgRole() async {
    final a = current;
    if (a == null) return;
    final List<Org> orgs;
    try {
      orgs = await client.orgs();
    } catch (_) {
      return;
    }
    if (current?.id != a.id) return;
    final before = orgViewer;
    _orgRole = (accountId: a.id, role: orgs.where((o) => o.id == a.orgId).firstOrNull?.role);
    if (orgViewer != before) notifyListeners();
  }

  /// The servers on offer at sign-in, the package's own first.
  List<AppEnv> get environments {
    final l = [buildEnv, ?_altEnv, ?customEnv];
    for (final q in qrEnvs) {
      if (!l.any((e) => _sameServer(e, q.apiBase))) l.add(q);
    }
    return l;
  }

  static bool _sameServer(AppEnv e, String apiBase) =>
      (normalizeApiBase(e.apiBase) ?? e.apiBase) == (normalizeApiBase(apiBase) ?? apiBase);

  /// Servers a QR code may name without a confirmation (§4.2 step 2): the
  /// package's own, its second built-in one and those accounts here use.
  bool isKnownServer(String apiBase) =>
      isKnownQrServer(apiBase, [buildEnv.apiBase, ?_altEnv?.apiBase, for (final a in accounts) a.apiBase]);

  /// The server [a] is signed in to, when it is one the app knows: its console
  /// host is what links are built from and matched against.
  AppEnv? envOf(Account a) {
    for (final e in environments) {
      if (normalizeApiBase(e.apiBase) == a.apiBase) return e;
    }
    return null;
  }

  /// The current organization's server when known, else the one the next sign-in uses.
  AppEnv get currentEnv {
    final a = current;
    return (a == null ? null : envOf(a)) ?? env;
  }

  /// Sign in to [e] from now on (every package: one Android app serves Test
  /// and Production). Organizations already signed in keep their own server.
  Future<void> useEnvironment(AppEnv e) async {
    if (env.sameAs(e)) return;
    env = e;
    notifyListeners();
    await store.setDeveloperEnv(e.sameAs(buildEnv) ? null : e);
  }

  /// Keep [e] as the custom server and sign in to it from now on.
  Future<void> useCustomEnvironment(AppEnv e) async {
    customEnv = e;
    env = e;
    notifyListeners();
    await store.setDeveloperCustomEnv(e);
    await store.setDeveloperEnv(e);
  }

  Future<void> _initEnv() async {
    final build = _buildOverride ?? await Native.build();
    buildEnv = build.env;
    env = build.env;
    debugMenu = build.debugMenu;
    _altEnv = build.alt;
    try {
      qrEnvs = await store.qrServers();
    } catch (_) {}
    try {
      customEnv = await store.developerCustomEnv();
      final chosen = await store.developerEnv();
      // Only a server still on offer: the package's list may have changed.
      if (chosen != null) {
        env = environments.firstWhere((e) => e.sameAs(chosen), orElse: () => buildEnv);
      }
    } catch (_) {}
  }

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    unawaited(DraftStore.instance.load());
    // A recording's files, had the app been ended while one was open.
    unawaited(MeetingPlayer.clearFiles());
    // A background check may be refreshing tokens right now: never beside it.
    // The native side stops it and answers once its engine is gone (within
    // about 20 s); the timeout is only a guard against a bridge that never answers.
    if (isAndroid) {
      try {
        await Native.backgroundPollIdle().timeout(const Duration(minutes: 2));
      } catch (_) {}
      Native.onBackgroundPoll = pollInBackground;
    }
    await _initEnv();
    presence = Presence(
      alertsOn: () => notificationsAllowed,
      menuBar: isMacOS,
      pushDirect: () => push?.direct(current?.id) ?? false,
      events: () => pushEvents,
      localBadgeChanged: (_) => _scheduleAttention(),
      alreadyNotified: _polledAlready,
      seen: _polledSeen,
    )..attach(null, null);
    push = PushClient(secrets: secrets, withClient: _withClient);
    // The Mac's window in front is what "in front" means there.
    if (isMacOS) Native.windowFront.addListener(_windowFront);
    // The system's answer can take minutes on a slow device (seen on a
    // freshly booted simulator): start as never asked, and take the answer
    // once it comes, before push starts.
    final status = Native.notificationStatus();
    Future<String>? lateStatus;
    try {
      await store.dropLegacyAlerts();
      pushEvents = await store.pushEvents();
      notificationStatus = await status.timeout(notificationStatusWait, onTimeout: () {
        lateStatus = status;
        return 'undetermined';
      });
      recentScope = await store.recentScope() == RecentScope.all.name ? RecentScope.all : RecentScope.mine;
      themeMode = ThemeMode.values.asNameMap()[await store.themeMode()] ?? ThemeMode.system;
      accounts = await store.load();
      final id = await store.currentId();
      for (final a in accounts) {
        final t = await tokens.read(a.id);
        if (t != null) {
          _sessions[a.id] = _session(a.id, a.auth, t, persisted: true);
        }
      }
      if (accounts.isNotEmpty) {
        current = accounts.firstWhere(
          (a) => a.id == id,
          orElse: () => accounts.first,
        );
        _activate();
      }
    } catch (_) {
      accounts = [];
      current = null;
    }
    ready = true;
    notifyListeners();
    _checkInDevices(force: true);
    if (lateStatus case final late?) {
      final s = await late;
      if (s != notificationStatus) {
        notificationStatus = s;
        notifyListeners();
        presence?.alertsChanged();
      }
    }
    await _startPush();
    await updateFallback();
    // Signed in by an earlier build that never asked.
    unawaited(_askForNotifications());
  }

  // --- Notification permission. Asked once, with the system's own prompt,
  // right after the first sign-in (or on launch for someone signed in who was
  // never asked); never again after an answer. What follows it (posting,
  // server push, Android's background check) is looked at again on launch and
  // whenever the app comes to the front, since it can be changed in the
  // system settings at any time.

  bool _askedThisRun = false;

  /// Shows the system's permission prompt if it was never answered and
  /// somebody is signed in. On the Mac only with the window in front: macOS
  /// refuses without asking otherwise (seen 2026-11-20), and the next time
  /// the window comes forward tries again.
  Future<void> _askForNotifications() async {
    if (_askedThisRun || accounts.isEmpty) return;
    if (isMacOS && !Native.windowFront.value) return;
    if (await Native.notificationStatus() != 'undetermined') return refreshNotificationStatus();
    _askedThisRun = true;
    await Native.requestNotifications();
    await refreshNotificationStatus();
    // macOS refused without showing its prompt: try again next time.
    if (notificationStatus == 'undetermined') _askedThisRun = false;
  }

  /// Settings, while the system was never asked: its prompt, now. The
  /// status that follows.
  Future<String> requestNotifications() async {
    await Native.requestNotifications();
    await refreshNotificationStatus();
    return notificationStatus;
  }

  /// Reads the system's permission again; when it was allowed or taken
  /// back since, registers with the servers or removes the registrations.
  Future<void> refreshNotificationStatus() async {
    final s = await Native.notificationStatus();
    if (s == notificationStatus) return;
    final was = notificationsAllowed;
    notificationStatus = s;
    notifyListeners();
    if (notificationsAllowed == was) return;
    presence?.alertsChanged();
    unawaited(updateFallback());
    if (!pushSupported) return;
    if (notificationsAllowed) {
      unawaited(_registerPush());
    } else {
      presence?.serverBadge = null;
      unawaited(_unregisterPush());
    }
  }

  /// The last device check-in (tests wait on it).
  @visibleForTesting
  Future<void>? deviceCheckIn;

  /// Tells each account's server the app and OS version (at start, and on
  /// resume at most every few hours). Never waited on; failures are ignored.
  void _checkInDevices({bool force = false}) {
    deviceCheckIn = devices.checkIn(accounts, (id) => _sessions[id], force: force).catchError((Object _) {});
  }

  // --- Server push (Android, iOS). Registration runs on launch, when the
  // system starts allowing notifications, on a new token and after a
  // sign-in; it is removed when the system stops allowing them (seen on
  // launch or on coming to the front) and on sign-out. Every step is best
  // effort: without an answer the local notifications go on as before.

  Future<void> _startPush() async {
    final p = push;
    if (p == null) return;
    pushSupported = await Native.pushSupported();
    if (!pushSupported) return;
    try {
      await p.load(accounts);
    } catch (_) {}
    _pushSubs
      ..add(Native.pushTokenChanged.listen((_) {
        if (notificationsAllowed) _registerPush();
      }))
      ..add(Native.pushReceived.listen((_) => _scheduleAttention()));
    notifyListeners();
    if (notificationsAllowed) {
      await _registerPush();
    } else {
      // Taken back in the system settings while the app was closed.
      await p.withdraw(accounts);
      await _pushStateToNative();
    }
  }

  /// The accounts whose sign-in still works.
  List<Account> get _liveAccounts => [
        for (final a in accounts)
          if (_sessions[a.id]?.ended == false) a,
      ];

  /// A client of [a]'s sign-in and whether the caller owns it (and closes it): the open account's own client, or a
  /// new one. Null when that sign-in ended.
  ({ApiClient client, bool owned})? clientFor(Account a) {
    final open = _client;
    if (a.id == current?.id && open != null) return (client: open, owned: false);
    final s = _sessions[a.id];
    if (s == null || s.ended) return null;
    return (client: ApiClient(a.apiBase, s), owned: true);
  }

  /// Runs [body] with [a]'s client: the open one's, or a short-lived one.
  Future<T> _withClient<T>(Account a, Future<T> Function(ApiClient c) body) async {
    final open = _client;
    if (a.id == current?.id && open != null) return body(open);
    final s = _sessions[a.id];
    if (s == null || s.ended) throw ApiException(401);
    final c = ApiClient(a.apiBase, s);
    try {
      return await body(c);
    } finally {
      c.close();
    }
  }

  /// PUTs this device for [only] (default: every account). Without a token
  /// (no Firebase in the build, no Google Play services, no APNs entitlement)
  /// nothing happens.
  Future<void> _registerPush([Iterable<Account>? only]) async {
    final p = push;
    if (p == null || !pushSupported) return;
    final device = await Native.pushDevice();
    if (device == null) return;
    final live = _liveAccounts.map((a) => a.id).toSet();
    // Notifications may have been blocked while the token was fetched or
    // a PUT was answered: register then stops and takes back what it did.
    await p.register((only ?? accounts).where((a) => live.contains(a.id)), device,
        wanted: () => notificationsAllowed, events: pushEvents);
    await _pushStateToNative();
    presence?.alertsChanged();
    notifyListeners();
    _scheduleAttention();
    await updateFallback();
  }

  /// Settings changed the kinds wanted: kept for the device, and every account the servers push for is told.
  Future<void> setPushEvents(PushEvents e) async {
    if (e == pushEvents) return;
    pushEvents = e;
    notifyListeners();
    try {
      await store.setPushEvents(e);
    } catch (_) {}
    final p = push;
    if (p == null || !pushSupported || !notificationsAllowed) return;
    final on = [for (final a in accounts) if (p.direct(a.id)) a];
    if (on.isNotEmpty) await _registerPush(on);
  }

  // --- Background checks (Android) where server push can't be used: a
  // phone without Google Play services or a build without Firebase, or a
  // server whose registration did not answer `on`. Decided again whenever
  // what it depends on changes; WorkManager runs it (BackgroundPoll.kt).

  /// The last [updateFallback] (tests wait on it).
  @visibleForTesting
  Future<void>? fallbackUpdate;

  /// Works out [polledAccounts] and schedules or cancels the check.
  /// Runs one at a time, in the order asked.
  Future<void> updateFallback() =>
      fallbackUpdate = (fallbackUpdate ?? Future<void>.value()).then((_) => _updateFallback()).catchError((Object _) {});

  Future<void> _updateFallback() async {
    if (!isAndroid) return;
    final permitted = await Native.notificationStatus() == 'granted';
    final next = [
      for (final a in fallbackAccounts(
        _liveAccounts,
        android: true,
        permitted: permitted,
        pushSupported: pushSupported,
        delivery: (id) => push?.recordOf(id)?.delivery ?? PushDelivery.unknown,
      ))
        a.id,
    ];
    await pollLedgers.load(accounts.map((a) => a.id));
    for (final a in accounts) {
      final l = pollLedgers[a.id];
      if (l == null) continue;
      if (!next.contains(a.id)) {
        await pollLedgers.remove(a.id);
      } else if (l.stopped) {
        // A check met a 401; the app judges the sign-in itself now.
        await pollLedgers.put(a.id, l.copyWith(stopped: false));
      }
    }
    if (!listEquals(next, polledAccounts)) {
      polledAccounts = next;
      notifyListeners();
    }
    await Native.setBackgroundPoll(next.isNotEmpty);
  }

  /// A background check that came due while the app runs (the native side
  /// hands it here rather than starting a second engine). The open
  /// organization is left out while the app is in front: its live lists
  /// announce what it has.
  Future<void> pollInBackground() async {
    if (!notificationsAllowed || polledAccounts.isEmpty) return;
    final open = current;
    await FallbackPoller(
      withClient: _withClient,
      ledgers: pollLedgers,
      post: wantedPollPost(pushEvents),
      clear: Native.clearNotifications,
    ).poll(
      [for (final a in _liveAccounts) if (polledAccounts.contains(a.id)) a],
      skip: {if (_inFront && open != null) open.id},
    );
  }

  /// [Presence] is about to post [n] for the open organization: a background
  /// check announced it already.
  bool _polledAlready(Notice n) {
    final id = current?.id;
    if (id == null || !polledAccounts.contains(id)) return false;
    final l = pollLedgers[id];
    if (l == null) return false;
    return switch (n.kind) {
      NoticeKind.finished => l.unread?.contains(n.sessionId) ?? false,
      NoticeKind.approval => l.approvals?.contains(n.approvalId) ?? false,
      _ => false,
    };
  }

  /// The live lists of the open organization reached [state]: the next
  /// background check starts from it, so it does not announce again what the
  /// app showed or announced.
  void _polledSeen(AttentionState state) {
    final id = current?.id;
    if (id == null || !polledAccounts.contains(id)) return;
    final conversations = state.conversations, approvals = state.approvals;
    if (conversations == null && approvals == null) return;
    final before = pollLedgers[id];
    unawaited(pollLedgers.put(
      id,
      PollLedger(
        unread: conversations == null
            ? before?.unread
            : {
                for (final c in conversations)
                  if (c.mine && c.unread) ...c.sessionIds,
              },
        approvals: approvals == null ? before?.approvals : {for (final a in approvals) a.id},
        stopped: before?.stopped ?? false,
      ),
    ));
  }

  Future<void> _pushStateToNative() async {
    final p = push;
    if (p == null || !pushSupported) return;
    await Native.setPushState(enabled: notificationsAllowed, orgIds: p.directOrgs(accounts));
  }

  /// The conversation read in front, so the native side drops a push about it.
  void _pushReading() {
    if (!pushSupported) return;
    final tags = {for (final id in reads?.reading ?? const <String>{}) ...conversationTags(id)};
    if (setEquals(tags, _pushReadingSent)) return;
    _pushReadingSent = tags;
    Native.setPushReading(current?.orgId, tags);
  }

  /// Asks the servers for the badge soon (several changes in a row ask once).
  void _scheduleAttention() {
    if (!pushSupported || !notificationsAllowed || push == null) return;
    _attentionTimer ??= Timer(const Duration(seconds: 2), _fetchAttention);
  }

  Future<void> _fetchAttention() async {
    _attentionTimer = null;
    final p = push;
    if (p == null || !notificationsAllowed) return;
    final live = _liveAccounts;
    final byAccount = await p.attention(live);
    unawaited(Native.setPushBadges(badgesByOrg(live, byAccount)));
    final local = orgData == null ? 0 : AttentionState.of(orgData, approvals).badge;
    presence?.serverBadge = combinedBadge(byAccount, current: current?.id, local: local);
  }

  /// A push about [orgId] was tapped: make its account the open one. False
  /// when no account here belongs to it.
  Future<bool> showOrg(String orgId) async {
    if (current?.orgId == orgId) return true;
    final a = accounts.where((a) => a.orgId == orgId).firstOrNull;
    if (a == null) return false;
    await select(a);
    return true;
  }

  OAuthSession _session(
    String id,
    AuthInfo info,
    TokenSet t, {
    bool persisted = false,
  }) {
    final s = OAuthSession(
      accountId: id,
      info: info,
      tokens: t,
      store: tokens,
      persisted: persisted,
    );
    s.onEnded = () {
      // Signed out on the server: its notifications go now, since the
      // server's farewell push may come late or, on a simulator, never.
      // Not for a sign-in already replaced by a new one, whose notifications stay.
      final orgId = accounts.where((a) => a.id == id).firstOrNull?.orgId;
      if (orgId != null && identical(_sessions[id], s)) unawaited(Native.clearOrgNotifications(orgId));
      if (current?.id == id) _onUnauthorized();
    };
    return s;
  }

  void _disposeOrg() {
    presence?.attach(null, null);
    reads?.removeListener(_pushReading);
    orgData?.dispose();
    approvals?.dispose();
    previews?.dispose();
    reads?.dispose();
    orgData = null;
    approvals = null;
    previews = null;
    reads = null;
    _pushReading();
  }

  void _windowFront() {
    final front = Native.windowFront.value;
    reads?.front = front;
    if (!front || !ready) return;
    // Notifications may have been allowed or blocked in System Settings.
    unawaited(refreshNotificationStatus());
    unawaited(_askForNotifications());
  }

  void _activate() {
    _disposeOrg();
    _live?.dispose();
    _client?.close();
    _live = null;
    final a = current!;
    signInEnded = false;
    final session = _sessions[a.id];
    if (session == null || session.ended) {
      // Tokens are gone from the Keychain: needs a new sign-in.
      signInEnded = true;
      _client = null;
      return;
    }
    final client = _client = ApiClient(a.apiBase, session, onUnauthorized: _onUnauthorized);
    final uploads = _uploads[_uploadsKey(a)];
    if (uploads != null && !identical(uploads.client.tokens, session)) uploads.reconnect(ApiClient(a.apiBase, session));
    _live = LiveUpdates(client, a.orgId)..start();
    final reads = this.reads = ReadState(
      send: (ids) => client.markSessionsRead(a.orgId, ids),
      events: _live!.events,
    )..front = isMacOS ? Native.windowFront.value : _inFront;
    final org = orgData = OrgData(client, a.orgId, _live, userId: a.userId, reads: reads, homeScope: recentScope);
    reads.resolve = org.sessionsOfWebchat;
    reads.addListener(_pushReading);
    org.refresh();
    approvals = ApprovalsController(client, a.orgId, _live)..refresh();
    previews = PreviewCache(client, a.orgId);
    presence?.attach(orgData, approvals, reads: reads, orgName: a.orgName);
  }

  /// A phone's app is in front (resumed).
  bool _inFront = true;

  /// Home's Recent sessions scope, remembered on this device.
  Future<void> setRecentScope(RecentScope scope) async {
    if (scope == recentScope) return;
    recentScope = scope;
    orgData?.setHomeScope(scope);
    notifyListeners();
    await store.setRecentScope(scope.name);
  }

  /// The header toggle: flips between light and dark (starting from the
  /// system appearance) and remembers the choice.
  Future<void> toggleTheme(Brightness current) async {
    themeMode = current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    await store.setThemeMode(themeMode.name);
    notifyListeners();
  }

  void _onUnauthorized() {
    if (signInEnded) return;
    signInEnded = true;
    _live?.stop();
    presence?.attach(null, null);
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Throttled; on the Mac too, which may run for days without a restart.
    if (state == AppLifecycleState.resumed) {
      _checkInDevices();
      // Notifications may have been allowed or blocked in the system settings.
      if (ready) unawaited(refreshNotificationStatus());
    }
    // The Mac app keeps watching while its window is hidden or closed: the
    // menu bar item and notifications live on this stream.
    if (isMacOS) return;
    // Only in front is a conversation on screen being read.
    _inFront = state == AppLifecycleState.resumed;
    reads?.front = _inFront;
    if (_live == null || signInEnded) return;
    if (state == AppLifecycleState.resumed) {
      final kept = _backgroundStop != null;
      _backgroundStop?.cancel();
      _backgroundStop = null;
      final away = _pausedAt == null ? Duration.zero : DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      // Kept listening in the back, but long enough for the system to have
      // suspended the app: connect afresh rather than wait on a dead socket.
      if (kept && away > const Duration(seconds: 20)) _live!.stop();
      _live!.start();
      _scheduleAttention();
    } else if (state == AppLifecycleState.paused) {
      // With notifications allowed, a reply that lands soon after leaving is
      // still announced (as long as the system lets the app run); then the
      // stream stops, as before.
      _backgroundStop?.cancel();
      _pausedAt = DateTime.now();
      if (notificationsAllowed) {
        final live = _live;
        _backgroundStop = Timer(backgroundListening, () => live?.stop());
      } else {
        _backgroundStop = null;
        _live!.stop();
      }
    }
  }

  /// Runs the browser sign-in against [env] (this build's server, unless
  /// another was chosen), finds the organization the user chose, and
  /// stores the account. Null on success.
  Future<SignInFailure?> signIn({AppEnv? on}) async {
    final env = on ?? this.env;
    final base = normalizeApiBase(env.apiBase);
    if (base == null) return SignInFailure.other;
    final flow =
        _flowFactory?.call(env, clients) ??
        SignInFlow(env: env, clients: clients, installations: devices.ids, device: devices.info);
    final SignInGrant grant;
    try {
      grant = await flow.run(base);
    } on SignInException catch (e) {
      return switch (e.error) {
        SignInError.address => SignInFailure.other,
        SignInError.network => SignInFailure.network,
        SignInError.cancelled => SignInFailure.cancelled,
        SignInError.failed => SignInFailure.other,
      };
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final info = AuthInfo(
      issuer: grant.server.issuer,
      tokenEndpoint: grant.server.tokenEndpoint,
      clientId: grant.clientId,
      revocationEndpoint: grant.server.revocationEndpoint,
      resource: grant.server.resource,
    );
    final session = _session(id, info, grant.tokens);
    final c = ApiClient(base, session);
    try {
      final me = await c.me();
      final org = await boundOrg(c, grant.tokens);
      if (org == null) {
        await session.signOut();
        return SignInFailure.noOrg;
      }
      await _store(base, id, info, session, me, org);
      return null;
    } on NetworkException {
      return SignInFailure.network;
    } catch (_) {
      return SignInFailure.other;
    } finally {
      c.close();
    }
  }

  Future<void> _store(
    String base,
    String id,
    AuthInfo info,
    OAuthSession session,
    Me me,
    Org org, {
    String? consoleOrigin,
  }) async {
    // Same server + org: replace (a fresh sign-in for that org).
    for (final a in accounts.where((a) => a.sameOrg(base, org.id))) {
      _sessions.remove(a.id);
      await tokens.delete(a.id);
      // Someone else signed in there: not theirs to go on with.
      if (a.userId != me.userId) _uploads.remove(_uploadsKey(a))?.dispose();
    }
    accounts = accounts.where((a) => !a.sameOrg(base, org.id)).toList();
    final acc = Account(
      id: id,
      apiBase: base,
      auth: info,
      orgId: org.id,
      orgName: org.name,
      userId: me.userId,
      userName: me.name,
      consoleOrigin: consoleOrigin,
    );
    await session.persist();
    _sessions[id] = session;
    accounts = [...accounts, acc];
    await store.save(accounts);
    await select(acc);
    if (notificationsAllowed) unawaited(_registerPush([acc]));
    unawaited(updateFallback());
    // The first sign-in: the system's prompt, once.
    unawaited(_askForNotifications());
  }

  /// The server a QR code names, as a sign-in choice: a known one, else
  /// one built from the code's console (every build's scheme is `agentconnect`).
  AppEnv qrEnv(String apiBase, String? consoleOrigin) {
    for (final e in environments) {
      if (_sameServer(e, apiBase)) return e;
    }
    final host = consoleOrigin == null ? null : Uri.tryParse(consoleOrigin)?.host;
    final api = Uri.parse(apiBase).host;
    return AppEnv(
      name: host ?? api,
      apiBase: normalizeApiBase(apiBase) ?? apiBase,
      callbackHost: host ?? api,
      callbackPath: buildEnv.callbackPath,
      urlScheme: qrLinkScheme,
    );
  }

  /// QR sign-in (agentconnect `mobile-devices-qr-login.md` §3.3): claims the
  /// code, waits for the console's approval and reads who signed in. The
  /// account is not stored until [openQrAccount]; [discardQrAccount] takes it
  /// back. Throws [QrSignInException].
  Future<QrPending> qrSignIn(QrLink link, {void Function(int? matchNumber)? onClaimed, QrCancel? cancel}) async {
    final stop = cancel ?? QrCancel();
    final redirect = qrEnv(link.apiBase, link.consoleOrigin).redirectUri;
    final flow = _qrFlowFactory?.call(redirect, clients, devices) ??
        QrSignInFlow(clients: clients, redirectUri: redirect, installations: devices.ids, device: devices.info);
    final result = await flow.run(link, onClaimed: onClaimed, cancel: stop);
    final grant = result.grant;
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    final info = AuthInfo(
      issuer: grant.server.issuer,
      tokenEndpoint: grant.server.tokenEndpoint,
      clientId: grant.clientId,
      revocationEndpoint: grant.server.revocationEndpoint,
      resource: grant.server.resource,
    );
    final pending = QrPending._(grant.apiBase, id, info, _session(id, info, grant.tokens), result.consoleOrigin);
    if (stop.cancelled) {
      await discardQrAccount(pending);
      throw QrSignInException(QrSignInError.cancelled);
    }
    final c = ApiClient(grant.apiBase, pending.session);
    try {
      pending.me = await c.me();
      pending.org = await boundOrg(c, grant.tokens);
    } on NetworkException {
      await discardQrAccount(pending);
      throw QrSignInException(QrSignInError.network);
    } catch (_) {
      await discardQrAccount(pending);
      throw QrSignInException(QrSignInError.failed, 'me');
    } finally {
      c.close();
    }
    if (pending.org == null) {
      await discardQrAccount(pending);
      throw QrSignInException(QrSignInError.failed, 'org');
    }
    return pending;
  }

  /// Stores and opens a QR sign-in the member confirmed, and offers its
  /// server at sign-in from now on (§4.2 step 5).
  Future<void> openQrAccount(QrPending p) async {
    if (!environments.any((e) => _sameServer(e, p.apiBase))) {
      qrEnvs = [...qrEnvs, qrEnv(p.apiBase, p.consoleOrigin)];
      try {
        await store.setQrServers(qrEnvs);
      } catch (_) {}
    }
    await _store(p.apiBase, p.id, p.info, p.session, p.me!, p.org!, consoleOrigin: p.consoleOrigin);
  }

  /// The member did not mean this account: revoke the new grant (the server
  /// drops a device with no grant left) and forget it here. Best effort.
  Future<void> discardQrAccount(QrPending p) async {
    await p.session.signOut();
    if (!accounts.any((a) => a.apiBase == p.apiBase)) await devices.ids.delete(p.apiBase);
  }

  // --- Organization switching (agentconnect `mobile-devices-qr-login.md` §6).

  /// The server [apiBase] as a sign-in choice: a known one, else one built
  /// from the console its accounts came from.
  AppEnv envForServer(String apiBase) => qrEnv(
      apiBase, accounts.where((a) => a.apiBase == apiBase && a.consoleOrigin != null).firstOrNull?.consoleOrigin);

  /// The live accounts on [apiBase], the open one first.
  List<Account> _sourcesOn(String apiBase) {
    final seen = <String>{};
    return [
      for (final a in [?current, ...accounts])
        if (a.apiBase == apiBase && _sessions[a.id]?.ended == false && seen.add(a.id)) a,
    ];
  }

  /// `GET /orgs` of each server with an account here (every membership, even
  /// with an organization-bound token), through any live account there. Null
  /// for a server that can't be asked.
  Future<Map<String, List<Org>?>> memberOrgs() async {
    final out = <String, List<Org>?>{};
    Future<void> ask(String server) async {
      out[server] = null;
      for (final a in _sourcesOn(server)) {
        try {
          out[server] = await _withClient(a, (c) => c.orgs());
          return;
        } catch (_) {}
      }
    }

    await Future.wait([for (final s in {for (final a in accounts) a.apiBase}) ask(s)]);
    return out;
  }

  /// Opens [org] on [apiBase]: its account when signed in here, else a new
  /// one from exchanging a device grant on that server (§6.2), stored and
  /// registered like a sign-in. Null on success.
  Future<OrgSwitchFailure?> switchToOrg(String apiBase, Org org) async {
    final have = accounts.where((a) => a.sameOrg(apiBase, org.id)).firstOrNull;
    if (have != null) {
      await select(have);
      return null;
    }
    final sources = _sourcesOn(apiBase);
    if (sources.isEmpty) return OrgSwitchFailure.browser;
    try {
      if (!await supportsTokenExchange(sources.first.auth.issuer, fetch: _fetch)) return OrgSwitchFailure.browser;
    } on NetworkException {
      return OrgSwitchFailure.network;
    }
    var failure = OrgSwitchFailure.browser;
    for (final src in sources) {
      final rt = await _sessions[src.id]?.currentRefreshToken();
      if (rt == null) continue;
      final TokenSet t;
      try {
        // No scope: the new grant keeps the source's (view only stays view only).
        t = await exchangeForOrg(src.auth.tokenEndpoint, src.auth.clientId, rt, org.id, fetch: _fetch);
      } on NetworkException {
        return OrgSwitchFailure.network;
      } on OAuthError catch (e) {
        failure = switchFailureOf(e);
        // Another account here may be a device grant (one from an older build is not).
        if (failure == OrgSwitchFailure.browser) continue;
        return failure;
      }
      final id = '${DateTime.now().microsecondsSinceEpoch}';
      final session = _session(id, src.auth, t);
      await _store(apiBase, id, src.auth, session, Me(userId: src.userId, name: src.userName),
          Org(id: t.orgId ?? org.id, name: t.orgName ?? org.name),
          consoleOrigin: src.consoleOrigin);
      final acc = current!;
      deviceCheckIn = devices.checkInOne(acc, session).catchError((Object _) {});
      return null;
    }
    return failure;
  }

  /// The browser sign-in on [apiBase]: where switching can't go without it.
  Future<SignInFailure?> signInToServer(String apiBase) => signIn(on: envForServer(apiBase));

  Future<void> select(Account a) async {
    current = a;
    await store.setCurrentId(a.id);
    _activate();
    notifyListeners();
  }

  /// Sign out of one organization: revoke its grant when the server offers
  /// it; the last organization on a server signs the whole device out there
  /// (design §7.4). Then the local credentials go. Remote steps are best effort.
  Future<void> signOut(Account a) async {
    // While its token still works: the server stops pushing to this device.
    try {
      await push?.forget(a).timeout(const Duration(seconds: 5));
    } catch (_) {}
    final last = !accounts.any((x) => x.id != a.id && x.apiBase == a.apiBase);
    final s = _sessions.remove(a.id);
    _uploads.remove(_uploadsKey(a))?.dispose();
    if (s == null) await tokens.delete(a.id);
    try {
      await devices.signOut(a, s, last: last);
    } catch (_) {
      await tokens.delete(a.id);
    }
    accounts = accounts.where((x) => x.id != a.id).toList();
    await store.save(accounts);
    // Saved artifact revisions go with their account, and every one with the last account.
    await ArtifactRevisionCache.forget(
      owner: ArtifactRevisionCache.ownerOf(apiBase: a.apiBase, orgId: a.orgId, userId: a.userId),
      last: accounts.isEmpty,
    );
    // So does the text it never sent.
    await DraftStore.instance.forget(DraftStore.ownerOf(a));
    unawaited(_pushStateToNative());
    await pollLedgers.remove(a.id);
    unawaited(updateFallback());
    if (current?.id == a.id) {
      _disposeOrg();
      _live?.dispose();
      _client?.close();
      _live = null;
      _client = null;
      signInEnded = false;
      if (accounts.isEmpty) {
        current = null;
        await store.setCurrentId(null);
        await LastReadStore.instance.clear();
        // What artifact pages stored in the artifact web view goes with the last account.
        HostPaths.clear();
        await ArtifactHostDriver.instance.clearData();
        await MeetingPlayer.clearFiles();
      } else {
        await select(accounts.first);
        return;
      }
    }
    notifyListeners();
  }

  /// "Sign in again" after the sign-in ended; replaces the account if the same
  /// organization is chosen again.
  Future<SignInFailure?> signInAgain() => signIn();

  /// Leave the ended account and go back to the sign-in page.
  Future<void> dropEnded() async {
    final a = current;
    if (a != null) await signOut(a);
  }

  Future<void> _unregisterPush() async {
    await push?.unregister(accounts);
    await _pushStateToNative();
    presence?.alertsChanged();
    notifyListeners();
    await updateFallback();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (Native.onBackgroundPoll == pollInBackground) Native.onBackgroundPoll = null;
    if (isMacOS) Native.windowFront.removeListener(_windowFront);
    _backgroundStop?.cancel();
    _attentionTimer?.cancel();
    for (final s in _pushSubs) {
      s.cancel();
    }
    _disposeOrg();
    for (final u in _uploads.values) {
      u.dispose();
    }
    presence?.dispose();
    push?.dispose();
    _live?.dispose();
    _client?.close();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);
  static AppState of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) =>
      c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// The organization a sign-in is bound to: the one the token response names
/// (`org_id`, `org_name`), else, from a server that predates them, the one
/// whose subtree answers 200 among `/orgs` (other orgs answer 404; see API_NOTES).
Future<Org?> boundOrg(ApiClient c, TokenSet tokens) async {
  final id = tokens.orgId;
  if (id != null) {
    final name = tokens.orgName;
    if (name != null) return Org(id: id, name: name);
    return (await c.orgs()).where((o) => o.id == id).firstOrNull;
  }
  final orgs = await c.orgs();
  for (final o in orgs) {
    if (o.id.isEmpty) continue;
    final status = await c.probeOrg(o.id);
    if (status == 200) return o;
  }
  return null;
}

/// A QR sign-in waiting for the member to confirm the account (§4.1).
class QrPending {
  QrPending._(this.apiBase, this.id, this.info, this.session, this.consoleOrigin);
  final String apiBase;
  final String id;
  final AuthInfo info;
  final OAuthSession session;
  final String? consoleOrigin;
  Me? me;
  Org? org;

  /// The new grant can make changes (not view only).
  bool get canWrite => session.canWrite;
}
