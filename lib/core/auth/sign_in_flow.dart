import 'device.dart';
import 'http_fetch.dart';
import 'native.dart';
import 'oauth.dart';
import 'token_store.dart';

/// Result of a completed browser sign-in (organization not yet known).
class SignInGrant {
  const SignInGrant(this.apiBase, this.server, this.clientId, this.tokens);
  final String apiBase;
  final AuthServer server;
  final String clientId;
  final TokenSet tokens;
}

enum SignInError {
  /// Not an AgentConnect API address.
  address,
  network,

  /// The user closed the sheet or chose Deny.
  cancelled,

  /// Anything else (rejected code, bad callback, registration refused...).
  failed,
}

class SignInException implements Exception {
  SignInException(this.error, [this.detail = '']);
  final SignInError error;

  /// OAuth error code, for the API notes; never content.
  final String detail;
  @override
  String toString() => 'SignInException($error, $detail)';
}

/// Discovery → registration (cached per server, renewed when stale or
/// rejected) → system sign-in sheet → code exchange. With [installations]
/// and a [device] to describe, it is a device sign-in (agentconnect
/// `mobile-devices-qr-login.md` §5.3): the server's installation id, made at
/// the first sign-in and renewed with every new client registration, and the
/// device fields go with the code exchange.
class SignInFlow {
  SignInFlow({
    required this.env,
    required this.clients,
    this.installations,
    this.device,
    Fetch? fetch,
    Authenticator? authenticator,
    DateTime Function()? now,
  }) : _fetch = fetch ?? defaultFetch,
       _auth = authenticator ?? Native.authenticate,
       _now = now ?? DateTime.now;

  final AppEnv env;
  final ClientStore clients;
  final InstallationIds? installations;
  final Future<DeviceInfo?> Function()? device;
  final Fetch _fetch;
  final Authenticator _auth;
  final DateTime Function() _now;

  /// The client id, and whether it was registered just now.
  Future<(String, bool)> _clientId(AuthServer s, {bool fresh = false}) async {
    final redirect = env.redirectUri;
    if (!fresh) {
      final c = await clients.read(s.issuer, redirect);
      if (c != null && !c.isStale(_now())) return (c.clientId, false);
    }
    final c = await register(s, redirect, fetch: _fetch, now: _now);
    await clients.write(s.issuer, redirect, c);
    return (c.clientId, true);
  }

  /// The device fields of the token request; empty when this is not a device sign-in.
  Future<Map<String, String>> _deviceParams(String apiBase, {required bool newClient}) async {
    final ids = installations, describe = device;
    if (ids == null || describe == null) return const {};
    final info = await describe();
    if (info == null) return const {};
    final id = newClient ? await ids.renew(apiBase) : await ids.ensure(apiBase);
    return info.tokenParams(id);
  }

  Future<SignInGrant> run(String apiBase) async {
    try {
      final server = await discover(apiBase, fetch: _fetch);
      return await _attempt(apiBase, server, retried: false);
    } on NotAnAgentConnectServer {
      throw SignInException(SignInError.address);
    } on NetworkException {
      throw SignInException(SignInError.network);
    } on SignInCancelled {
      throw SignInException(SignInError.cancelled);
    } on SignInSheetFailed {
      throw SignInException(SignInError.failed, 'sheet');
    } on OAuthError catch (e) {
      if (e.code == 'access_denied') {
        throw SignInException(SignInError.cancelled);
      }
      throw SignInException(SignInError.failed, e.code);
    }
  }

  Future<SignInGrant> _attempt(
    String apiBase,
    AuthServer server, {
    required bool retried,
  }) async {
    final (clientId, newClient) = await _clientId(server, fresh: retried);
    final device = await _deviceParams(apiBase, newClient: newClient);
    final req = buildAuthRequest(server, clientId, env.redirectUri, device: device.isNotEmpty);
    try {
      // Unknown/expired client or an unregistered redirect: re-register first.
      await preflightAuthorize(req, fetch: _fetch);
    } on OAuthError catch (e) {
      if (!retried && (e.invalidClient || e.code == 'invalid_request')) {
        return _attempt(apiBase, server, retried: true);
      }
      rethrow;
    }
    final callback = await _auth(req.url, env);
    final code = parseCallback(callback, req);
    try {
      final tokens = await exchangeCode(
        server,
        clientId,
        req,
        code,
        device: device,
        fetch: _fetch,
        now: _now,
      );
      return SignInGrant(apiBase, server, clientId, tokens);
    } on OAuthError catch (e) {
      if (!retried && e.invalidClient) {
        return _attempt(apiBase, server, retried: true);
      }
      rethrow;
    }
  }
}
