import 'dart:convert';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../approvals_controller.dart';
import '../auth/account.dart';
import '../auth/account_store.dart';
import '../auth/native.dart';
import '../auth/oauth_session.dart';
import '../auth/token_store.dart';
import '../desktop/attention.dart';
import '../desktop/presence.dart';
import 'push.dart';

/// Android's fallback where server push can't be used (owner decision
/// 2026-12-04): FCM stays the primary channel; an account it can't serve is
/// checked about every 15 minutes by WorkManager (`BackgroundPoll.kt`), so the
/// person still learns, late, that an agent replied in one of their My chats
/// or that an approval request waits.
///
/// A check reads the account's My chats and pending approvals, compares them
/// with what was last announced ([PollLedger], ids only) and posts, replaces
/// and clears the same local notifications as the app's own ([Presence]):
/// tag `conv:<sessionId>`, the agent's name and the conversation's title only.

/// Whether [delivery] (the account's push registration answer) leaves the
/// account to the background check: no push client on this phone (no Google
/// Play services, a build without Firebase), or a registration that did not
/// answer `on` (`off`: a server without FCM, e.g. self-hosted; or no answer).
bool pollsFor({required bool pushSupported, required PushDelivery delivery}) =>
    !pushSupported || delivery != PushDelivery.on;

/// The accounts the background check covers: none unless this is Android with
/// notifications allowed; then each whose server can't push here.
List<Account> fallbackAccounts(
  Iterable<Account> accounts, {
  required bool android,
  required bool permitted,
  required bool pushSupported,
  required PushDelivery Function(String accountId) delivery,
}) {
  if (!android || !permitted) return const [];
  return [
    for (final a in accounts)
      if (pollsFor(pushSupported: pushSupported, delivery: delivery(a.id))) a,
  ];
}

/// What the checks of one account have announced or seen. Session and
/// approval ids only: never a title, a name or message text.
@immutable
class PollLedger {
  const PollLedger({this.unread, this.approvals, this.stopped = false});

  /// Sessions of the My chats that were unread at the last reading (announced,
  /// or already unread when watching started); null until My chats was read.
  final Set<String>? unread;

  /// Approval requests pending at the last reading; null until read.
  final Set<String>? approvals;

  /// The sign-in was refused (401): not checked again until the app runs,
  /// which handles the sign-out itself.
  final bool stopped;

  PollLedger copyWith({bool? stopped}) =>
      PollLedger(unread: unread, approvals: approvals, stopped: stopped ?? this.stopped);

  String encode() => jsonEncode({
        'unread': ?unread?.toList(),
        'approvals': ?approvals?.toList(),
        if (stopped) 'stopped': true,
      });

  static PollLedger? decode(String? s) {
    if (s == null) return null;
    try {
      final m = asMap(jsonDecode(s));
      Set<String>? ids(Object? v) => v is List ? {for (final x in v) if (x is String) x} : null;
      return PollLedger(unread: ids(m['unread']), approvals: ids(m['approvals']), stopped: m['stopped'] == true);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PollLedger &&
      other.stopped == stopped &&
      _sameSet(other.unread, unread) &&
      _sameSet(other.approvals, approvals);

  @override
  int get hashCode => Object.hash(stopped, unread?.length, approvals?.length);
}

bool _sameSet(Set<String>? a, Set<String>? b) => a == null ? b == null : (b != null && setEquals(a, b));

/// One account's lists at one check. A list that could not be read is null:
/// it announces nothing and leaves its part of the ledger as it was.
@immutable
class PollSnapshot {
  const PollSnapshot({this.chats, this.approvals, this.serverBadge});

  /// The member's own web chats without meetings (My chats), each read or unread.
  final List<WatchedConversation>? chats;
  final List<WatchedApproval>? approvals;

  /// `GET /me/attention`'s badge (all of the member's chats, not only the
  /// newest 50); a server without push answers 0.
  final int? serverBadge;
}

/// What one check of one account does.
@immutable
class PollStep {
  const PollStep({required this.ledger, this.notices = const [], this.clear = const [], this.badge});
  final PollLedger ledger;
  final List<Notice> notices;

  /// Notification tags to remove: chats that were read meanwhile (here or on the web).
  final List<String> clear;

  /// This account's part of the app icon's count; null when nothing was read.
  final int? badge;
}

/// Compares [now] with what [before] recorded, by the rules of the app's own
/// notifications ([AttentionWatcher]): one of the member's My chats turning
/// unread is "‹agent› replied"; a new approval request is "‹agent› needs your
/// approval" (one notice per conversation, the approval winning); a chat that
/// turned read takes its notice back. Nothing on the first reading of a list
/// (only remembered), nothing twice.
PollStep advancePoll(PollLedger? before, PollSnapshot now) {
  final chats = now.chats, approvals = now.approvals;
  final notices = <Notice>[];
  final clear = <String>[];
  final announced = <String>{};
  WatchedConversation? conversationOf(String sessionId) =>
      chats?.where((c) => c.sessionIds.contains(sessionId)).firstOrNull;

  final knownApprovals = before?.approvals;
  if (approvals != null && knownApprovals != null) {
    for (final a in approvals) {
      if (knownApprovals.contains(a.id)) continue;
      final c = conversationOf(a.sessionId);
      final key = c?.sessionId ?? a.sessionId;
      if (!announced.add(key)) continue;
      notices.add(Notice(
        kind: NoticeKind.approval,
        agentName: a.agentName.isNotEmpty ? a.agentName : (c?.agentName ?? ''),
        title: a.title ?? c?.title,
        sessionId: key,
        approvalId: a.id,
      ));
    }
  }

  final unreadBefore = before?.unread;
  if (chats != null && unreadBefore != null) {
    for (final c in chats) {
      final was = c.sessionIds.any(unreadBefore.contains);
      if (c.unread && !was) {
        if (announced.add(c.sessionId)) {
          notices.add(Notice(kind: NoticeKind.finished, agentName: c.agentName, title: c.title, sessionId: c.sessionId));
        }
      } else if (!c.unread && was) {
        clear.addAll([for (final s in c.sessionIds) 'conv:$s']);
      }
    }
  }

  final ledger = PollLedger(
    unread: chats == null
        ? unreadBefore
        : {
            for (final c in chats)
              if (c.unread) ...c.sessionIds,
          },
    approvals: approvals == null ? knownApprovals : {for (final a in approvals) a.id},
  );
  int? badge;
  if (chats != null || approvals != null) {
    final local = (chats ?? const []).where((c) => c.unread).length + (approvals?.length ?? 0);
    badge = max(local, now.serverBadge ?? 0);
  }
  return PollStep(ledger: ledger, notices: notices, clear: clear, badge: badge);
}

/// The ledgers, one per account, in the app's preferences
/// (`poll.ledger.v1.<accountId>`). Read fresh from disk on [load]: the
/// background check and the app run in different isolates (never at once).
/// [operator []] answers from memory, for [Presence]'s synchronous checks.
class PollLedgers {
  PollLedgers();

  static String _key(String accountId) => 'poll.ledger.v1.$accountId';
  final Map<String, PollLedger> _cache = {};

  PollLedger? operator [](String accountId) => _cache[accountId];

  Future<void> load(Iterable<String> accountIds) async {
    final p = await SharedPreferences.getInstance();
    try {
      await p.reload();
    } catch (_) {}
    for (final id in accountIds) {
      final l = PollLedger.decode(p.getString(_key(id)));
      l == null ? _cache.remove(id) : _cache[id] = l;
    }
  }

  Future<void> put(String accountId, PollLedger ledger) async {
    if (_cache[accountId] == ledger) return;
    _cache[accountId] = ledger;
    try {
      await (await SharedPreferences.getInstance()).setString(_key(accountId), ledger.encode());
    } catch (_) {}
  }

  /// The account left the fallback (or signed out): a later return starts
  /// from what is there then.
  Future<void> remove(String accountId) async {
    _cache.remove(accountId);
    try {
      await (await SharedPreferences.getInstance()).remove(_key(accountId));
    } catch (_) {}
  }
}

/// Posts [n] about [orgId]'s conversation, with the app icon's [badge].
typedef PollPost = Future<void> Function(Notice n, String orgId, int badge);

/// What a check found for one account.
enum PollOutcome { checked, failed, stopped, skipped }

/// One background check over the accounts on the fallback.
class FallbackPoller {
  FallbackPoller({
    required this.withClient,
    required this.ledgers,
    required this.post,
    required this.clear,
    this.stopped,
  });

  final WithClient withClient;
  final PollLedgers ledgers;
  final PollPost post;
  final Future<void> Function(List<String> tags) clear;

  /// True once the check should end (the app is starting): no further account is asked.
  final bool Function()? stopped;

  /// Checks each of [accounts] except [skip] (the open one while the app is
  /// in front: its live lists cover it) and those stopped by a 401.
  Future<Map<String, PollOutcome>> poll(List<Account> accounts, {Set<String> skip = const {}}) async {
    await ledgers.load(accounts.map((a) => a.id));
    final out = <String, PollOutcome>{};
    final steps = <(Account, PollStep)>[];
    for (final a in accounts) {
      if (stopped?.call() ?? false) break;
      if (skip.contains(a.id) || ledgers[a.id]?.stopped == true) {
        out[a.id] = PollOutcome.skipped;
        continue;
      }
      final PollSnapshot snapshot;
      try {
        snapshot = await read(a);
      } on ApiException catch (e) {
        if (e.status == 401) {
          // Revoked or expired: say nothing, ask no more (the app signs out on its next start).
          await ledgers.put(a.id, (ledgers[a.id] ?? const PollLedger()).copyWith(stopped: true));
          out[a.id] = PollOutcome.stopped;
        } else {
          out[a.id] = PollOutcome.failed;
        }
        continue;
      } catch (_) {
        out[a.id] = PollOutcome.failed;
        continue;
      }
      if (snapshot.chats == null && snapshot.approvals == null) {
        out[a.id] = PollOutcome.failed;
        continue;
      }
      // Compared with the ledger as it is now: the app's own notifications
      // may have moved it while the lists were read.
      final step = advancePoll(ledgers[a.id], snapshot);
      await ledgers.put(a.id, step.ledger);
      steps.add((a, step));
      out[a.id] = PollOutcome.checked;
    }
    final badge = steps.fold<int>(0, (sum, s) => sum + (s.$2.badge ?? 0));
    for (final (a, step) in steps) {
      if (step.clear.isNotEmpty) await clear(step.clear);
      for (final n in step.notices) {
        await post(n, a.orgId, badge);
      }
    }
    return out;
  }

  /// My chats, the pending approval requests and the server's count of one
  /// account. Throws `ApiException(401)` when the sign-in is refused.
  Future<PollSnapshot> read(Account a) => withClient(a, (c) async {
        List<WatchedConversation>? chats;
        if (a.userId.isNotEmpty) {
          try {
            final page = await c.conversations(a.orgId, limit: 50, filters: SessionFilters.ownChats(a.userId));
            chats = [
              for (final conv in Conversation.withoutMeetings(page.conversations))
                WatchedConversation(
                  sessionId: conv.primary.sessionId,
                  sessionIds: {for (final s in conv.sessions) s.sessionId},
                  title: conv.title,
                  agentName: conv.primary.agentName,
                  state: conv.state,
                  mine: true,
                  unread: conv.sessions.any((s) => s.unread),
                ),
            ];
          } on ApiException catch (e) {
            if (e.status == 401) rethrow;
          }
        }
        List<WatchedApproval>? approvals;
        final controller = ApprovalsController(c, a.orgId, null);
        try {
          await controller.refresh();
          final error = controller.error;
          if (error is ApiException && error.status == 401) throw ApiException(401);
          if (error == null) {
            approvals = [
              for (final p in controller.pending)
                WatchedApproval(
                  id: p.id,
                  sessionId: p.sessionId,
                  agentName: p.agentName.isNotEmpty ? p.agentName : p.requester,
                  title: p.conversationTitle,
                ),
            ];
          }
        } finally {
          controller.dispose();
        }
        int? serverBadge;
        try {
          serverBadge = (await c.attention(a.orgId)).badge;
        } catch (_) {}
        return PollSnapshot(chats: chats, approvals: approvals, serverBadge: serverBadge);
      });
}

/// Posts a background check's notice through the app's native bridge: the
/// same text, tag and target as the app's own, plus the organization so a tap
/// opens the right one.
Future<void> postPollNotice(Notice n, String orgId, int badge) {
  final (title, body) = noticeText(noticeStrings(), n);
  return Native.notify(id: n.id, title: title, body: body, target: noticeTarget(n, orgId: orgId), group: n.id, badge: badge);
}

/// [post] for the kinds [events] wants; the rest is dropped (the ledger has still moved past it).
PollPost wantedPollPost(PushEvents events, [PollPost post = postPollNotice]) =>
    (n, orgId, badge) => wantsNotice(events, n.kind) ? post(n, orgId, badge) : Future<void>.value();

/// The headless check (`backgroundPoll` in lib/main.dart, started by
/// `BackgroundPoll.kt` when the app is not running): reads the accounts, the
/// notification permission and the push registrations as the app left them,
/// decides again which accounts need it, and checks those with their stored
/// tokens (refreshed and rotated as the app does, written back to the
/// Keystore). The app does not start reading tokens until this ends.
Future<void> runHeadlessPoll({SecretStore? secrets}) async {
  try {
    final store = secrets ?? KeychainStore();
    final accountStore = AccountStore(store);
    final accounts = await accountStore.load();
    final events = await accountStore.pushEvents();
    final permitted = await Native.notificationStatus() == 'granted';
    final pushSupported = await Native.pushSupported();
    final tokens = TokenStore(store);
    final sessions = <String, OAuthSession>{};
    Future<T> withClient<T>(Account a, Future<T> Function(ApiClient c) body) async {
      final s = sessions[a.id];
      if (s == null || s.ended) throw ApiException(401);
      final c = ApiClient(a.apiBase, s);
      try {
        return await body(c);
      } finally {
        c.close();
      }
    }

    final push = PushClient(secrets: store, withClient: withClient);
    if (pushSupported) await push.load(accounts);
    final polled = fallbackAccounts(
      accounts,
      android: true,
      permitted: permitted,
      pushSupported: pushSupported,
      delivery: (id) => push.recordOf(id)?.delivery ?? PushDelivery.unknown,
    );
    if (polled.isEmpty) {
      await Native.setBackgroundPoll(false);
      return;
    }
    for (final a in polled) {
      final t = await tokens.read(a.id);
      if (t != null) sessions[a.id] = OAuthSession(accountId: a.id, info: a.auth, tokens: t, store: tokens, persisted: true);
    }
    await FallbackPoller(
      withClient: withClient,
      ledgers: PollLedgers(),
      post: wantedPollPost(events),
      clear: Native.clearNotifications,
      stopped: () => Native.backgroundPollStopped,
    ).poll([for (final a in polled) if (sessions.containsKey(a.id)) a]);
  } catch (_) {
    // Nothing to show: the next check tries again.
  } finally {
    await Native.backgroundPollDone();
  }
}
