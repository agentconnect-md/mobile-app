import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../auth/account.dart';
import '../auth/token_store.dart';

/// Server push (the agentconnect design `docs/designs/mobile-push.md`): the
/// app registers each signed-in account's device with that account's server,
/// which then sends "‹agent› replied" / "‹agent› needs your approval" while
/// the app is closed, and takes them back when the conversation is read
/// anywhere.
///
/// The native side says which provider it has ([PushDevice]): Firebase Cloud
/// Messaging on Android (`Push.kt`), APNs on iOS (`ios/Runner/Push.swift`, with
/// the build's `apnsEnvironment`). The Mac answers none (design §8), so nothing
/// here runs there and it keeps the local notifications of [Presence].

/// What a device registration answered for one account.
enum PushDelivery {
  /// Not registered, or no answer yet: the app's local notifications cover it.
  unknown,

  /// The server sends pushes to this device for this account (`delivery: on`).
  on,

  /// The server does not push (not configured, unsupported app, or a server
  /// without the routes): the local notifications cover it.
  off,
}

/// The push token and the app it belongs to, from the native side.
@immutable
class PushDevice {
  const PushDevice({
    required this.provider,
    required this.platform,
    required this.appId,
    required this.token,
    this.appVersion,
    this.apnsEnvironment,
  });

  /// `fcm` (Android) or `apns` (iOS).
  final String provider;

  /// `android`, `ios` or `macos`.
  final String platform;

  /// Package name / bundle id; the server checks it against its credentials.
  final String appId;

  /// The provider's registration token (APNs: the device token in hex). A
  /// secret of a sort: never logged.
  final String token;
  final String? appVersion;

  /// APNs only: `sandbox` or `production`, from the build's entitlement.
  final String? apnsEnvironment;

  /// Null unless the native answer names a provider, platform, app and token.
  static PushDevice? from(Object? j) {
    if (j is! Map) return null;
    String? v(String k) {
      final s = j[k];
      return s is String && s.trim().isNotEmpty ? s.trim() : null;
    }

    final provider = v('provider'), platform = v('platform'), appId = v('appId'), token = v('token');
    if (provider == null || platform == null || appId == null || token == null) return null;
    return PushDevice(
      provider: provider,
      platform: platform,
      appId: appId,
      token: token,
      appVersion: v('appVersion'),
      apnsEnvironment: v('apnsEnvironment'),
    );
  }

  /// The body of `PUT /orgs/:orgId/me/push-devices/:installationId` (strict on the server: only these keys).
  Map<String, Object?> body({PushEvents? events}) => {
        'provider': provider,
        'platform': platform,
        'appId': appId,
        'apnsEnvironment': ?apnsEnvironment,
        'token': token,
        'appVersion': ?appVersion,
        if (events != null) 'events': events.toJson(),
      };
}

/// The kinds this device wants announced (design §6), for every account on it; also gates local notices.
@immutable
class PushEvents {
  const PushEvents({this.replies = true, this.approvals = true, this.allApprovals = false, this.requests = true});

  /// My chats turning unread.
  final bool replies;

  /// Approvals and MCP write confirmations (push kinds `approval` and `confirm`).
  final bool approvals;

  /// Every awaiting session the member may answer, not only those routed to them (needs [approvals]).
  final bool allApprovals;

  /// Capability requests sent to me (push kind `request`); server push only.
  final bool requests;

  PushEvents copyWith({bool? replies, bool? approvals, bool? allApprovals, bool? requests}) => PushEvents(
        replies: replies ?? this.replies,
        approvals: approvals ?? this.approvals,
        allApprovals: allApprovals ?? this.allApprovals,
        requests: requests ?? this.requests,
      );

  Map<String, bool> toJson() =>
      {'replies': replies, 'approvals': approvals, 'allApprovals': allApprovals, 'requests': requests};

  /// Missing or malformed keys take their defaults.
  static PushEvents fromJson(Object? j) {
    final m = j is Map ? j : const {};
    bool b(String k, bool d) => m[k] is bool ? m[k] as bool : d;
    return PushEvents(
      replies: b('replies', true),
      approvals: b('approvals', true),
      allApprovals: b('allApprovals', false),
      requests: b('requests', true),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PushEvents &&
      other.replies == replies &&
      other.approvals == approvals &&
      other.allApprovals == allApprovals &&
      other.requests == requests;

  @override
  int get hashCode => Object.hash(replies, approvals, allApprovals, requests);
}

/// `delivery` of a registration answer. `direct` is read as `on` too (the
/// server's push mode; the design's answer says `on`).
PushDelivery deliveryOf(Object? json) {
  final d = asStr(asMap(json)['delivery']);
  return d == 'on' || d == 'direct' ? PushDelivery.on : PushDelivery.off;
}

/// What a failed registration means. A server without the routes (404, 405)
/// or one that refuses this app or sign-in (other 4xx) does not push: off.
/// A network error, a 5xx or an ended sign-in (401) says nothing new: the
/// last answer stands, so an account that was getting pushes keeps relying
/// on them while the phone is offline.
PushDelivery deliveryAfterError(Object error, PushDelivery previous) {
  if (error is ApiException && error.status != 401 && error.status >= 400 && error.status < 500) {
    return PushDelivery.off;
  }
  return previous;
}

/// One account's device registration on this install.
@immutable
class PushRecord {
  const PushRecord({required this.installationId, this.delivery = PushDelivery.unknown, this.pendingDelete = false});

  /// A UUID made for this account on this install: the server's device row id.
  /// A token rotation updates the row instead of adding one.
  final String installationId;
  final PushDelivery delivery;

  /// Notifications were blocked but the DELETE did not get through; tried
  /// again on the next launch.
  final bool pendingDelete;

  PushRecord copyWith({PushDelivery? delivery, bool? pendingDelete}) => PushRecord(
        installationId: installationId,
        delivery: delivery ?? this.delivery,
        pendingDelete: pendingDelete ?? this.pendingDelete,
      );

  String encode() => jsonEncode({'id': installationId, 'delivery': delivery.name, 'pendingDelete': pendingDelete});

  static PushRecord? decode(String? s) {
    if (s == null) return null;
    try {
      final m = asMap(jsonDecode(s));
      final id = asStr(m['id']);
      if (id == null || id.isEmpty) return null;
      return PushRecord(
        installationId: id,
        delivery: PushDelivery.values.asNameMap()[asStr(m['delivery'])] ?? PushDelivery.unknown,
        pendingDelete: m['pendingDelete'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A random (version 4) UUID.
String newInstallationId([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// The identifiers a notification about [sessionId] can carry: `conv:<id>`,
/// the one local notifications use, and, when that is longer than APNs's
/// 64-byte collapse id, the server's short form `conv~` + the first 22
/// base64url characters of the id's SHA-256 (design §5.2).
List<String> conversationTags(String sessionId) {
  final tag = 'conv:$sessionId';
  if (utf8.encode(tag).length <= 64) return [tag];
  final digest = base64Url.encode(sha256.convert(utf8.encode(sessionId)).bytes);
  return [tag, 'conv~${digest.substring(0, 22)}'];
}

/// The identifier of a `request` push (design §2.1): removed by the server's clear, or here once the request is settled.
String requestTag(String requestId) => 'req:$requestId';

/// `GET /orgs/:orgId/me/attention`: what waits on the member in that
/// organization, over all of their sessions (the app's own lists hold only
/// the newest 50).
@immutable
class Attention {
  const Attention({this.unreadMyChats = 0, this.pendingApprovals = 0, this.pendingConfirmations = 0, required this.badge});
  final int unreadMyChats;
  final int pendingApprovals;
  final int pendingConfirmations;
  final int badge;

  static int _int(Object? v) => v is num && v.isFinite && v > 0 ? v.round() : 0;

  factory Attention.fromJson(Object? j) {
    final m = asMap(j);
    final unread = _int(m['unreadMyChats']), approvals = _int(m['pendingApprovals']);
    final confirmations = _int(m['pendingConfirmations']);
    return Attention(
      unreadMyChats: unread,
      pendingApprovals: approvals,
      pendingConfirmations: confirmations,
      badge: m['badge'] is num ? _int(m['badge']) : unread + approvals + confirmations,
    );
  }
}

/// The app icon's count over every account (a device has one badge, design
/// §2.4): the sum of the answers. An account whose server did not answer
/// counts its [local] count when it is the open one ([current]), else 0.
/// Null when no server answered: the caller keeps its own count.
int? combinedBadge(Map<String, int?> byAccount, {String? current, int local = 0}) {
  if (byAccount.values.every((v) => v == null)) return null;
  var sum = 0;
  byAccount.forEach((id, v) => sum += v ?? (id == current ? local : 0));
  return sum;
}

/// The answered counts of [byAccount] by organization, for the native side:
/// a background clear on iOS sets the badge to the sum over organizations
/// from these and the count it carries. Accounts with no answer are left out.
Map<String, int> badgesByOrg(Iterable<Account> accounts, Map<String, int?> byAccount) => {
      for (final a in accounts)
        if (byAccount[a.id] case final int n) a.orgId: n,
    };

/// Runs [body] with an API client signed in as [account].
typedef WithClient = Future<T> Function<T>(Account account, Future<T> Function(ApiClient c) body);

/// The device registrations of every account on this install, kept in the
/// Keychain / Android Keystore (through [SecretStore]) so an account keeps
/// its installation id across launches.
///
/// It talks to the server only when told to: [register] (notifications
/// allowed: app launch, a new token, a new sign-in), [unregister] and
/// [withdraw] (notifications blocked in the system settings), [forget]
/// (sign-out), [attention] (the badge while the app runs).
class PushClient extends ChangeNotifier {
  PushClient({required this.secrets, required this.withClient, this.random});

  final SecretStore secrets;
  final WithClient withClient;

  /// Tests: a seeded source for installation ids.
  final Random? random;
  final Map<String, PushRecord> _records = {};

  static String _key(String accountId) => 'push.device.v1.$accountId';

  /// The server pushes to this device for [accountId]: the app then leaves
  /// "replied" and "needs your approval" to it (design §8).
  bool direct(String? accountId) => accountId != null && _records[accountId]?.delivery == PushDelivery.on;

  PushRecord? recordOf(String accountId) => _records[accountId];

  /// The organizations whose server pushes to this device.
  Set<String> directOrgs(Iterable<Account> accounts) => {
        for (final a in accounts)
          if (direct(a.id)) a.orgId,
      };

  /// Reads what earlier launches stored, so an account the server pushes for
  /// is known before this launch's registration answers.
  Future<void> load(Iterable<Account> accounts) async {
    for (final a in accounts) {
      final r = PushRecord.decode(await secrets.read(_key(a.id)));
      if (r != null) _records[a.id] = r;
    }
    notifyListeners();
  }

  Future<void> _save(String accountId, PushRecord r) async {
    _records[accountId] = r;
    await secrets.write(_key(accountId), r.encode());
  }

  /// Registrations and removals run one at a time, in the order asked, so a
  /// removal never overtakes a registration still waiting for its answer.
  Future<void> _last = Future<void>.value();

  Future<void> _serial(Future<void> Function() op) {
    final next = _last.then((_) => op()).catchError((Object _) {});
    _last = next;
    return next;
  }

  /// `PUT …/me/push-devices/:installationId` for each of [accounts] with
  /// [device]'s token. Every PUT is answered on its own; a failure leaves the
  /// others alone. [wanted] is asked again before and after each PUT:
  /// notifications blocked meanwhile stop the rest, and a registration that
  /// completed after that is removed at once. [events] goes along as the device's preferences.
  Future<void> register(Iterable<Account> accounts, PushDevice device, {bool Function()? wanted, PushEvents? events}) {
    final list = accounts.toList();
    bool stillWanted() => wanted?.call() ?? true;
    return _serial(() async {
      for (final a in list) {
        if (!stillWanted()) break;
        final record = _records[a.id] ?? PushRecord(installationId: newInstallationId(random));
        // Kept before asking, so a removal (now or after a crash) finds it.
        await _save(a.id, record);
        PushDelivery delivery;
        try {
          final answer = await withClient(a, (c) => c.registerPushDevice(a.orgId, record.installationId, device.body(events: events)));
          delivery = deliveryOf(answer);
        } catch (e) {
          delivery = deliveryAfterError(e, record.delivery);
        }
        if (!stillWanted()) {
          await _remove(a, record);
          break;
        }
        await _save(a.id, record.copyWith(delivery: delivery, pendingDelete: false));
      }
      notifyListeners();
    });
  }

  /// Notifications blocked: `DELETE` every registration, so the servers
  /// stop pushing. One that fails is tried again by [retryPending].
  Future<void> unregister(Iterable<Account> accounts) {
    final list = accounts.toList();
    return _serial(() async {
      for (final a in list) {
        final r = _records[a.id];
        if (r != null) await _remove(a, r);
      }
      notifyListeners();
    });
  }

  Future<void> _remove(Account a, PushRecord r) async {
    final ok = await _delete(a, r.installationId);
    await _save(a.id, r.copyWith(delivery: PushDelivery.unknown, pendingDelete: !ok));
  }

  /// DELETEs that did not get through earlier (notifications are off).
  Future<void> retryPending(Iterable<Account> accounts) async {
    final pending = accounts.where((a) => _records[a.id]?.pendingDelete == true).toList();
    if (pending.isEmpty) return;
    await unregister(pending);
  }

  /// Notifications are not allowed at launch: `DELETE`s what an earlier run
  /// registered (allowed then, blocked in the system settings since) or
  /// could not remove. One already removed is not asked about again.
  Future<void> withdraw(Iterable<Account> accounts) async {
    final left = accounts.where((a) {
      final r = _records[a.id];
      return r != null && (r.pendingDelete || r.delivery != PushDelivery.unknown);
    }).toList();
    if (left.isEmpty) return;
    await unregister(left);
  }

  /// Sign-out of [account]: `DELETE` while its token still works, then forget
  /// the installation id. A DELETE that fails is covered on the server by the
  /// grant's revocation.
  Future<void> forget(Account account) => _serial(() async {
        final r = _records.remove(account.id);
        await secrets.delete(_key(account.id));
        if (r != null) await _delete(account, r.installationId);
        notifyListeners();
      });

  Future<bool> _delete(Account a, String installationId) async {
    try {
      await withClient(a, (c) => c.unregisterPushDevice(a.orgId, installationId));
      return true;
    } on ApiException catch (e) {
      // Gone already, or a server without the routes: nothing to remove. A
      // sign-in that ended (401) can't remove it; revoking its grant does.
      return e.status == 404 || e.status == 405 || e.status == 401;
    } catch (_) {
      return false;
    }
  }

  /// Accounts whose server has no `/me/attention` (asked once per launch).
  final Set<String> _noAttention = {};

  /// `GET /me/attention` of each account whose server pushes to this device
  /// ([direct]); null for the others and for one that did not answer. A
  /// server without push answers all zeros, which is not the member's count.
  Future<Map<String, int?>> attention(Iterable<Account> accounts) async {
    final out = <String, int?>{};
    for (final a in accounts.toList()) {
      out[a.id] = null;
      if (!direct(a.id) || _noAttention.contains(a.id)) continue;
      try {
        out[a.id] = (await withClient(a, (c) => c.attention(a.orgId))).badge;
      } on ApiException catch (e) {
        if (e.status == 404 || e.status == 405) _noAttention.add(a.id);
      } catch (_) {}
    }
    return out;
  }
}
