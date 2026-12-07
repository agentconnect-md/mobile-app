import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart' show setEquals;

import '../../l10n/app_localizations.dart';
import '../approvals_controller.dart';
import '../auth/native.dart';
import '../org_data.dart';
import '../push/push.dart' show PushEvents;
import '../read_state.dart';
import 'attention.dart';

/// The app outside its screens: notifications and the app icon's badge on
/// every platform, and on the Mac the menu bar item. It listens to the same
/// [OrgData], [ApprovalsController] and [ReadState] the screens use (no
/// requests of its own). The Mac keeps it going while the window is closed;
/// a phone only while the app runs (see `AppState`).
class Presence {
  Presence({
    required this.alertsOn,
    this.menuBar = false,
    bool Function()? pushDirect,
    this.events,
    this.localBadgeChanged,
    this.alreadyNotified,
    this.seen,
  }) : pushDirect = pushDirect ?? _never;

  static bool _never() => false;

  /// The system allows this app's notifications (there is no switch of the
  /// app's own): nothing is posted, and the badge is cleared, while it doesn't.
  final bool Function() alertsOn;

  /// The open organization's server pushes to this device (Android with
  /// Firebase, once its registration answered `on`): what it pushes is not
  /// posted locally as well (see [coveredByPush]). Clearing and the badge
  /// still follow the live lists.
  final bool Function() pushDirect;

  /// The kinds wanted on this device (Settings): one turned off is not posted locally either; null: all.
  final PushEvents Function()? events;

  /// The count of the live lists changed (the caller may ask the server for
  /// the full one, [serverBadge]).
  final void Function(int badge)? localBadgeChanged;

  /// The badge the servers count (`GET /me/attention`, summed over the
  /// accounts); null: the live lists' count.
  int? get serverBadge => _serverBadge;
  int? _serverBadge;
  set serverBadge(int? v) {
    if (v == _serverBadge) return;
    _serverBadge = v;
    _changed();
  }

  int? _localBadge;

  /// Android's background check announced this already (the open
  /// organization is on the polling fallback): not posted again.
  final bool Function(Notice n)? alreadyNotified;

  /// Each state the live lists reach, after its notices were posted: the
  /// background check starts from what the app has already seen.
  final void Function(AttentionState state)? seen;

  /// The Mac: draw the menu bar item.
  final bool menuBar;

  OrgData? _org;
  ApprovalsController? _approvals;
  ReadState? _reads;
  String? _orgName;
  final _watcher = AttentionWatcher();
  Timer? _due;
  String? _pushed;
  int? _badge;
  Set<String> _reading = const {};

  /// Follows [org], [approvals] and [reads] of the organization [orgName];
  /// all null when nobody is signed in.
  void attach(OrgData? org, ApprovalsController? approvals, {ReadState? reads, String? orgName}) {
    _org?.removeListener(_changed);
    _approvals?.removeListener(_changed);
    _reads?.removeListener(_changed);
    _org = org;
    _approvals = approvals;
    _reads = reads;
    _orgName = orgName;
    _reading = const {};
    _watcher.reset();
    _org?.addListener(_changed);
    _approvals?.addListener(_changed);
    _reads?.addListener(_changed);
    _changed();
  }

  /// The notification permission changed: the badge follows it.
  void alertsChanged() => _changed();

  /// Debug builds: draws the menu bar item from [sample] instead of the live
  /// lists (to look at a state that isn't there right now); null goes back
  /// to the live state.
  void debugShow(AttentionState? sample) {
    _pushed = null;
    _sampleShown = sample != null;
    if (sample == null) return _changed();
    Native.setStatusItem(menuBarSnapshot(sample, org: _orgName, text: menuBarText(_strings())));
  }

  bool _sampleShown = false;

  static AppLocalizations _strings() => noticeStrings();

  void _changed() {
    final l = _strings();
    final org = _org;
    final state = org == null ? null : AttentionState.of(org, _approvals);
    if (menuBar) {
      final snapshot = menuBarSnapshot(state, org: _orgName, text: menuBarText(l));
      // The lists notify far more often than what the menu shows changes.
      final encoded = jsonEncode(snapshot);
      if (encoded != _pushed && !_sampleShown) {
        _pushed = encoded;
        Native.setStatusItem(snapshot);
      }
    }
    // What is read in front now: what was announced about it has been seen.
    final reading = _reads?.reading ?? const <String>{};
    if (!setEquals(reading, _reading)) {
      final added = reading.difference(_reading);
      if (added.isNotEmpty) Native.clearNotifications([for (final id in added) 'conv:$id']);
      _reading = reading;
    }
    if (state != null && state.badge != _localBadge) {
      _localBadge = state.badge;
      localBadgeChanged?.call(state.badge);
    }
    _setBadge(state == null || !alertsOn() ? 0 : (_serverBadge ?? state.badge));
    if (state == null) return;
    final notices = _watcher.advance(state, now: DateTime.now(), reading: reading);
    if (alertsOn()) {
      final pushed = pushDirect();
      final wanted = events?.call() ?? const PushEvents();
      for (final n in notices) {
        if (pushed && coveredByPush(n.kind)) continue;
        if (!wantsNotice(wanted, n.kind)) continue;
        if (alreadyNotified?.call(n) ?? false) continue;
        _post(l, n);
      }
    }
    seen?.call(state);
    // Read here or on the web: its notification goes.
    if (_watcher.cleared.isNotEmpty) {
      final conversations = state.conversations ?? const <WatchedConversation>[];
      Native.clearNotifications([
        for (final id in _watcher.cleared)
          for (final s in conversations.where((c) => c.sessionId == id).firstOrNull?.sessionIds ?? {id}) 'conv:$s',
      ]);
    }
    // A "waiting" held back for its approval request comes due without any
    // list changing: look again then.
    _due?.cancel();
    final due = _watcher.nextDue;
    if (due != null) {
      final wait = due.difference(DateTime.now());
      _due = Timer(wait.isNegative ? Duration.zero : wait + const Duration(milliseconds: 50), _changed);
    }
  }

  void _setBadge(int n) {
    if (n == _badge) return;
    _badge = n;
    Native.setBadge(n);
  }

  void _post(AppLocalizations l, Notice n) {
    final (title, body) = noticeText(l, n);
    Native.notify(
      id: n.id,
      title: title,
      body: body,
      target: noticeTarget(n),
      group: n.id,
      badge: _badge ?? 0,
    );
  }

  void dispose() {
    _due?.cancel();
    _org?.removeListener(_changed);
    _approvals?.removeListener(_changed);
    _reads?.removeListener(_changed);
  }
}

/// The app's strings in the system's language (also where no widget is
/// built: the Mac's menu bar, a background check).
AppLocalizations noticeStrings() {
  try {
    return lookupAppLocalizations(PlatformDispatcher.instance.locale);
  } catch (_) {
    return lookupAppLocalizations(const Locale('en'));
  }
}

/// What tapping [n] opens; [orgId] when it may be about an organization that
/// is not the open one.
OpenTarget noticeTarget(Notice n, {String? orgId}) => n.sessionId != null
    ? OpenTarget('conversation', n.sessionId!, orgId: orgId)
    : OpenTarget('agent', n.agentId ?? '', orgId: orgId);

/// The kinds a server push announces (design §2.1: `reply` for a My chat
/// turning unread, `approval` for a session awaiting the member, which covers
/// both a waiting conversation and its approval request). An agent going
/// offline is never pushed and stays a local notice.
bool coveredByPush(NoticeKind kind) => switch (kind) {
      NoticeKind.finished || NoticeKind.approval || NoticeKind.waiting => true,
      NoticeKind.agentOffline => false,
    };

/// Whether [events] lets a local notice of [kind] through, as the push kinds map; an agent going offline always is.
bool wantsNotice(PushEvents events, NoticeKind kind) => switch (kind) {
      NoticeKind.finished => events.replies,
      NoticeKind.approval || NoticeKind.waiting => events.approvals,
      NoticeKind.agentOffline => true,
    };

/// Title and body of a notification. They name the agent and the
/// conversation's title; never message text or what an agent asked to run.
(String, String) noticeText(AppLocalizations l, Notice n) {
  final agent = n.agentName.isEmpty ? l.appName : n.agentName;
  final conversation = n.title == null || n.title!.trim().isEmpty ? l.untitled : n.title!.trim();
  return switch (n.kind) {
    NoticeKind.waiting => (l.noticeWaitingTitle(agent), conversation),
    NoticeKind.approval => (l.noticeApprovalTitle(agent), conversation),
    NoticeKind.finished => (l.noticeFinishedTitle(agent), conversation),
    NoticeKind.agentOffline => (l.noticeOfflineTitle(agent), l.noticeOfflineBody),
  };
}

MenuBarText menuBarText(AppLocalizations l) => MenuBarText(
      appName: l.appName,
      signedOut: l.menuBarSignedOut,
      allQuiet: l.menuBarAllQuiet,
      needYou: l.menuBarNeedYou,
      running: l.menuBarRunning,
      needsTitle: l.menuBarNeedsTitle,
      needsEmpty: l.menuBarNeedsEmpty,
      needsMore: l.menuBarNeedsMore,
      approvalRow: l.menuBarApprovalRow,
      waitingRow: l.menuBarWaitingRow,
      untitled: l.untitled,
      agentsTitle: l.tabAgents,
      agentsEmpty: l.noAgentsTitle,
      agentsMore: l.menuBarAgentsMore,
      online: l.online,
      paused: l.paused,
      offline: l.offline,
      working: l.menuBarWorking,
      open: l.menuBarOpen,
      quit: l.menuBarQuit,
    );
