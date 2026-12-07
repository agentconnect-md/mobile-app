import 'account.dart';

/// The sign-in code the console shows under Profile → Add device (agentconnect
/// design `mobile-devices-qr-login.md` §3.2):
/// `https://<console>/mobile/link#v=1&s=<API base without https://>&c=<code>`,
/// or `agentconnect://link#…` with the same fragment (the fallback page's button).

/// The one custom scheme every build accepts QR links on (design §10.5).
const qrLinkScheme = 'agentconnect';

/// The console path of a QR sign-in link.
const qrLinkPath = '/mobile/link';

/// Payload versions this app reads.
const _versions = {'1', '2'};

final _codeRe = RegExp(r'^[A-Za-z0-9_-]{22}$');

/// A scanned or opened sign-in code.
class QrLink {
  const QrLink({required this.apiBase, required this.code, this.consoleOrigin});

  /// The server's API base (`https://…/v1`), checked with [normalizeApiBase].
  final String apiBase;

  /// The one-time code (secret: never logged or stored).
  final String code;

  /// `https://<console host>` the code was shown on; null for an
  /// `agentconnect://link` link, which names no console.
  final String? consoleOrigin;

  /// The API host, for showing which server this is.
  String get apiHost => Uri.parse(apiBase).host;

  @override
  String toString() => 'QrLink($apiBase)';
}

enum QrLinkProblem {
  /// Not an AgentConnect sign-in code at all, or a malformed one.
  notACode,

  /// A sign-in code of a payload version this app doesn't know.
  updateApp,
}

/// [link] or [problem], never both.
class QrLinkParse {
  const QrLinkParse.ok(QrLink this.link) : problem = null;
  const QrLinkParse.bad(QrLinkProblem this.problem) : link = null;
  final QrLink? link;
  final QrLinkProblem? problem;
}

/// Whether [raw] is shaped like a sign-in link (https `/mobile/link` or
/// `agentconnect://link`), valid or not: such links go to the QR sign-in
/// screen rather than anywhere else.
bool isQrLink(String raw) {
  final u = Uri.tryParse(raw.trim());
  if (u == null) return false;
  if (u.scheme == 'https') return _trimSlash(u.path) == qrLinkPath;
  return u.scheme == qrLinkScheme && u.host == 'link';
}

String _trimSlash(String p) => p.endsWith('/') ? p.substring(0, p.length - 1) : p;

/// Reads a sign-in code (§3.2, §4.2 step 1): the link must be https (or the
/// app's scheme), `s` an https address whose host has a dot, with no user
/// info or query, and `c` a 22-character base64url code.
QrLinkParse parseQrLink(String raw) {
  const notACode = QrLinkParse.bad(QrLinkProblem.notACode);
  if (!isQrLink(raw)) return notACode;
  final u = Uri.parse(raw.trim());
  String? origin;
  if (u.scheme == 'https') {
    if (u.userInfo.isNotEmpty || !u.host.contains('.')) return notACode;
    origin = 'https://${u.host.toLowerCase()}${u.hasPort && u.port != 443 ? ':${u.port}' : ''}';
  }
  final Map<String, String> f;
  try {
    f = Uri.splitQueryString(u.fragment);
  } catch (_) {
    return notACode;
  }
  final v = f['v'];
  if (v == null) return notACode;
  if (!_versions.contains(v)) return const QrLinkParse.bad(QrLinkProblem.updateApp);
  final s = f['s'], c = f['c'];
  if (s == null || c == null || !_codeRe.hasMatch(c)) return notACode;
  // Written without `https://`; any other scheme is refused by normalizeApiBase.
  final server = Uri.tryParse(s.contains('://') ? s : 'https://$s');
  if (server == null || server.userInfo.isNotEmpty) return notACode;
  final base = normalizeApiBase(s);
  if (base == null) return notACode;
  return QrLinkParse.ok(QrLink(apiBase: base, code: c, consoleOrigin: origin));
}

/// Two origins are the same (scheme, host ignoring case, port with 443 for https).
bool sameOrigin(String a, String b) {
  final x = Uri.tryParse(a), y = Uri.tryParse(b);
  if (x == null || y == null || x.host.isEmpty) return false;
  return x.scheme.toLowerCase() == y.scheme.toLowerCase() &&
      x.host.toLowerCase() == y.host.toLowerCase() &&
      x.port == y.port;
}

/// §4.2 step 2: the build's own server, its second built-in one and servers
/// accounts on this phone already use proceed; any other server is confirmed first.
bool isKnownQrServer(String apiBase, Iterable<String> knownBases) {
  final base = normalizeApiBase(apiBase) ?? apiBase;
  return knownBases.any((k) => (normalizeApiBase(k) ?? k) == base);
}
