import '../api/models.dart';
import 'account.dart';
import 'oauth.dart';

/// Organization switching (agentconnect `mobile-devices-qr-login.md` §6): the
/// member's organizations per server, and why a switch without the browser failed.

/// Why picking an organization did not open it.
enum OrgSwitchFailure {
  /// The organization requires single sign-on: sign in with the browser.
  sso,

  /// This sign-in can't switch on its own (not a device grant, an older
  /// server): offer the browser sign-in instead.
  browser,

  /// Too many switches from this sign-in for now.
  rateLimited,
  network,

  /// Anything else (no longer a member, …).
  failed,
}

/// How the app answers a refused exchange.
OrgSwitchFailure switchFailureOf(OAuthError e) {
  if ((e.status ?? 400) >= 500) return OrgSwitchFailure.network;
  return switch (e.code) {
    'invalid_target' when e.description?.contains('single sign-on') ?? false => OrgSwitchFailure.sso,
    // Not a device grant, an older refresh generation, a dead token, an expired client, an older server.
    'invalid_grant' || 'invalid_client' || 'unsupported_grant_type' => OrgSwitchFailure.browser,
    'invalid_request' => OrgSwitchFailure.rateLimited,
    _ => OrgSwitchFailure.failed,
  };
}

/// One organization of the member on one server, with its account here when signed in.
class OrgEntry {
  const OrgEntry(this.apiBase, this.org, this.account, {this.current = false});
  final String apiBase;
  final Org org;
  final Account? account;

  /// The account open now.
  final bool current;
  bool get signedIn => account != null;
  String get key => '$apiBase|${org.id}';
}

/// The organizations on one server.
class OrgGroup {
  const OrgGroup(this.apiBase, this.name, this.entries, {this.loadFailed = false});
  final String apiBase;
  final String name;
  final List<OrgEntry> entries;

  /// `GET /orgs` failed: only the organizations signed in here are listed.
  final bool loadFailed;
}

/// The member's organizations grouped by server, the open account's server
/// first: [fetched] (`GET /orgs` per server) in the server's order, plus any
/// account here the list lacks. Only servers with an account here are listed.
List<OrgGroup> orgGroups({
  required List<Account> accounts,
  required Account? current,
  required Map<String, List<Org>> fetched,
  Set<String> failed = const {},
  required String Function(String apiBase) serverName,
}) {
  final servers = <String>{
    ?current?.apiBase,
    for (final a in accounts) a.apiBase,
  }.where((s) => accounts.any((a) => a.apiBase == s));
  return [
    for (final s in servers)
      () {
        final here = accounts.where((a) => a.apiBase == s).toList();
        OrgEntry entry(Org o) {
          final a = here.where((a) => a.orgId == o.id).firstOrNull;
          return OrgEntry(s, o, a, current: a != null && a.id == current?.id);
        }

        final listed = [for (final o in fetched[s] ?? const <Org>[]) if (o.id.isNotEmpty) o];
        return OrgGroup(
          s,
          serverName(s),
          [
            for (final o in listed) entry(o),
            for (final a in here)
              if (!listed.any((o) => o.id == a.orgId)) entry(Org(id: a.orgId, name: a.orgName)),
          ],
          loadFailed: failed.contains(s),
        );
      }(),
  ];
}
