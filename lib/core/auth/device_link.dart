import 'dart:async';
import 'dart:convert';

import 'device.dart';
import 'http_fetch.dart';
import 'oauth.dart';
import 'qr_link.dart';
import 'sign_in_flow.dart';
import 'token_store.dart';

/// QR sign-in, the phone's side (agentconnect `mobile-devices-qr-login.md`
/// §3.3–3.4): discovery and registration as for the browser sign-in, a claim
/// of the scanned code with a PKCE challenge, then polling the token endpoint
/// until the member approves the phone on the console.

/// The `grant_type` of the device-link redemption.
const deviceLinkGrantType = 'urn:agentconnect:params:oauth:grant-type:device-link';

/// `POST /oauth/device-link`'s answer.
class DeviceLinkClaim {
  const DeviceLinkClaim({required this.interval, required this.expiresIn, this.consoleOrigin, this.matchNumber});
  final int interval;
  final int expiresIn;
  final String? consoleOrigin;

  /// The number the member picks on the console (number matching, §4.1); null from a server without it.
  final int? matchNumber;
}

Map<String, dynamic>? _json(String body) {
  try {
    final m = jsonDecode(body);
    return m is Map<String, dynamic> ? m : null;
  } catch (_) {
    return null;
  }
}

OAuthError _error(FetchResult r, String fallback) {
  final m = _json(r.body);
  final e = m?['error'];
  final d = m?['error_description'];
  return OAuthError(e is String && e.isNotEmpty ? e : fallback,
      status: r.status, description: d is String ? d : null);
}

/// Claims [code] for this install (§3.4). Throws [OAuthError].
Future<DeviceLinkClaim> claimDeviceLink(
  String endpoint, {
  required String code,
  required String clientId,
  required String codeChallenge,
  required Map<String, String> device,
  Fetch fetch = defaultFetch,
}) async {
  final r = await fetch(Uri.parse(endpoint), form: {
    ...device,
    'code': code,
    'client_id': clientId,
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
  });
  // A 429 carries `slow_down`; keep the status so it reads as "try again later".
  if (r.status == 429) throw OAuthError('rate_limited', status: 429);
  if (r.status != 200) throw _error(r, 'claim_failed');
  final m = _json(r.body);
  if (m == null) throw OAuthError('claim_failed', status: r.status);
  int n(Object? v, int d) => v is num ? v.toInt() : int.tryParse('$v') ?? d;
  final origin = m['console_origin'];
  final match = m['match_number'];
  return DeviceLinkClaim(
    interval: n(m['interval'], 2).clamp(1, 60),
    expiresIn: n(m['expires_in'], 60),
    consoleOrigin: origin is String && origin.isNotEmpty ? origin : null,
    matchNumber: match is num && match >= 10 && match <= 99 ? match.toInt() : null,
  );
}

/// One token poll (§3.4). Throws [OAuthError] (`authorization_pending`, `slow_down`, …).
Future<TokenSet> redeemDeviceLink(
  String tokenEndpoint, {
  required String code,
  required String clientId,
  required String codeVerifier,
  Fetch fetch = defaultFetch,
  DateTime Function() now = DateTime.now,
}) async {
  final r = await fetch(Uri.parse(tokenEndpoint), form: {
    'grant_type': deviceLinkGrantType,
    'code': code,
    'client_id': clientId,
    'code_verifier': codeVerifier,
  });
  if (r.status != 200) throw _error(r, 'token_failed');
  return parseTokenResponse(r, now());
}

/// Why a QR sign-in stopped (design §8.2 "Errors").
enum QrSignInError {
  /// The server can't be reached.
  network,

  /// The server doesn't declare `agentconnect_device_link_endpoint`.
  unsupported,

  /// Discovery failed, or the claim's `console_origin` is not the code's.
  mismatch,

  /// Expired, or its dialog on the console was closed.
  expired,

  /// Claimed or redeemed already.
  used,

  /// Not a code the server issued (or one it can't place): said neutrally.
  invalid,

  /// Cancelled on the console.
  denied,

  /// The member left the organization meanwhile.
  notMember,

  /// Too many attempts from this network.
  rateLimited,

  /// Stopped here.
  cancelled,

  /// Anything else.
  failed,
}

class QrSignInException implements Exception {
  QrSignInException(this.error, [this.detail = '']);
  final QrSignInError error;

  /// OAuth error code, for the API notes; never the code or a token.
  final String detail;
  @override
  String toString() => 'QrSignInException($error, $detail)';
}

/// A finished QR sign-in: the grant, and the console the code came from.
class QrGrant {
  const QrGrant(this.grant, this.consoleOrigin);
  final SignInGrant grant;

  /// `https://<console host>`: from the code, else from the claim's answer.
  final String? consoleOrigin;
}

/// Lets the screen stop a running sign-in (leaving the page, Cancel).
class QrCancel {
  bool _cancelled = false;
  final _done = Completer<void>();
  bool get cancelled => _cancelled;
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _done.complete();
  }

  Future<void> get whenCancelled => _done.future;
}

/// Discovery → registration (shared with browser sign-in through [clients]
/// and [redirectUri]) → claim → polling. [onClaimed] runs once the console
/// shows this phone, with the number to pick there, so the screen can say "Confirm on your computer".
class QrSignInFlow {
  QrSignInFlow({
    required this.clients,
    required this.redirectUri,
    this.installations,
    this.device,
    Fetch? fetch,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
    this.giveUpAfter = const Duration(minutes: 5),
  }) : _fetch = fetch ?? defaultFetch,
       _now = now ?? DateTime.now,
       _sleep = sleep ?? Future<void>.delayed;

  final ClientStore clients;

  /// The https redirect URI a registration names (QR sign-in never uses it).
  final String redirectUri;
  final InstallationIds? installations;
  final Future<DeviceInfo?> Function()? device;
  final Fetch _fetch;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  /// No code outlives 4 minutes on the server (§3.3); polling stops after this.
  final Duration giveUpAfter;

  /// Polls that may fail on the network in a row before the sign-in gives up.
  static const networkRetries = 3;

  Future<QrGrant> run(QrLink link, {void Function(int? matchNumber)? onClaimed, QrCancel? cancel}) async {
    try {
      return await _run(link, onClaimed, cancel ?? QrCancel());
    } on NotAnAgentConnectServer {
      throw QrSignInException(QrSignInError.mismatch, 'discovery');
    } on NetworkException {
      throw QrSignInException(QrSignInError.network);
    } on OAuthError catch (e) {
      throw QrSignInException(errorOf(e), e.code);
    }
  }

  /// The screen's reading of an OAuth error of the claim or a poll.
  static QrSignInError errorOf(OAuthError e) => switch (e.code) {
    'expired_token' => QrSignInError.expired,
    'access_denied' => QrSignInError.denied,
    'invalid_grant' when (e.description ?? '').contains('member') => QrSignInError.notMember,
    // The server tells "unknown code" from "the code was already used" by description alone.
    'invalid_grant' when (e.description ?? '').contains('already used') => QrSignInError.used,
    'invalid_grant' => QrSignInError.invalid,
    'rate_limited' => QrSignInError.rateLimited,
    _ => QrSignInError.failed,
  };

  void _check(QrCancel c) {
    if (c.cancelled) throw QrSignInException(QrSignInError.cancelled);
  }

  Future<(String, bool)> _clientId(AuthServer s, {bool fresh = false}) async {
    if (!fresh) {
      final c = await clients.read(s.issuer, redirectUri);
      if (c != null && !c.isStale(_now())) return (c.clientId, false);
    }
    final c = await register(s, redirectUri, fetch: _fetch, now: _now);
    await clients.write(s.issuer, redirectUri, c);
    return (c.clientId, true);
  }

  /// The device fields of the claim; the server requires them.
  Future<Map<String, String>> _deviceParams(String apiBase, {required bool newClient}) async {
    final info = await device?.call();
    if (info == null) throw QrSignInException(QrSignInError.failed, 'device');
    final ids = installations;
    final id = ids == null
        ? null
        : newClient
            ? await ids.renew(apiBase)
            : await ids.ensure(apiBase);
    if (id == null) throw QrSignInException(QrSignInError.failed, 'device');
    return info.tokenParams(id);
  }

  Future<QrGrant> _run(QrLink link, void Function(int? matchNumber)? onClaimed, QrCancel cancel) async {
    final server = await discover(link.apiBase, fetch: _fetch);
    _check(cancel);
    final endpoint = server.deviceLinkEndpoint;
    if (endpoint == null) throw QrSignInException(QrSignInError.unsupported);
    final verifier = randomUrlSafe(48);
    final challenge = pkceChallenge(verifier);
    var (clientId, newClient) = await _clientId(server);
    DeviceLinkClaim claim;
    try {
      claim = await claimDeviceLink(endpoint,
          code: link.code,
          clientId: clientId,
          codeChallenge: challenge,
          device: await _deviceParams(link.apiBase, newClient: newClient),
          fetch: _fetch);
    } on OAuthError catch (e) {
      if (!e.invalidClient) rethrow;
      // The registration expired or is unknown: register again (a new device) and claim once more.
      (clientId, newClient) = await _clientId(server, fresh: true);
      claim = await claimDeviceLink(endpoint,
          code: link.code,
          clientId: clientId,
          codeChallenge: challenge,
          device: await _deviceParams(link.apiBase, newClient: true),
          fetch: _fetch);
    }
    // §4.2 step 4: the console that showed the code is the one this server names.
    final shown = link.consoleOrigin, named = claim.consoleOrigin;
    if (shown != null && (named == null || !sameOrigin(shown, named))) {
      throw QrSignInException(QrSignInError.mismatch, 'console_origin');
    }
    _check(cancel);
    onClaimed?.call(claim.matchNumber);
    final tokens = await _poll(server, link, clientId, verifier, claim.interval, cancel);
    return QrGrant(SignInGrant(link.apiBase, server, clientId, tokens), shown ?? named);
  }

  Future<TokenSet> _poll(
      AuthServer server, QrLink link, String clientId, String verifier, int interval, QrCancel cancel) async {
    final deadline = _now().add(giveUpAfter);
    var wait = interval;
    var failures = 0;
    while (true) {
      await Future.any([_sleep(Duration(seconds: wait)), cancel.whenCancelled]);
      _check(cancel);
      if (_now().isAfter(deadline)) throw QrSignInException(QrSignInError.expired, 'deadline');
      try {
        final t = await redeemDeviceLink(server.tokenEndpoint,
            code: link.code, clientId: clientId, codeVerifier: verifier, fetch: _fetch, now: _now);
        // Cancelled meanwhile: the caller revokes what was issued.
        return t;
      } on NetworkException {
        // A blip while waiting is not the end; several in a row are.
        if (++failures > networkRetries) rethrow;
      } on OAuthError catch (e) {
        failures = 0;
        if (e.code == 'authorization_pending') continue;
        if (e.code == 'slow_down') {
          wait += 2;
          continue;
        }
        rethrow;
      }
    }
  }
}
