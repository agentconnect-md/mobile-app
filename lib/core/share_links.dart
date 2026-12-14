import 'api/artifact_shares.dart';
import 'api/artifacts.dart';
import 'auth/app_state.dart';
import 'auth/native.dart';
import 'auth/qr_link.dart' show sameOrigin;
import 'console_links.dart';

/// A console session URL: `/<org>/sessions/<id>[?thread=<root>][?fill=<id>][#msg=<seq>]`.
class ConsoleLink {
  const ConsoleLink({required this.slug, required this.sessionId, this.thread, this.fill, this.seq});
  final String slug;
  final String sessionId;
  final String? thread;
  final String? fill;

  /// The message's transcript seq (the same in every view).
  final int? seq;
}

/// Parses a console session link of this build's console; null otherwise.
ConsoleLink? parseConsoleLink(String raw, AppEnv env) {
  final u = Uri.tryParse(raw);
  if (u == null || u.scheme != 'https' || u.host.toLowerCase() != env.callbackHost.toLowerCase()) return null;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length != 3 || segs[1] != 'sessions' || segs[2].isEmpty) return null;
  int? seq;
  final frag = u.fragment;
  if (frag.startsWith('msg=')) seq = int.tryParse(frag.substring(4));
  String? q(String k) {
    final v = u.queryParameters[k];
    return v == null || v.isEmpty ? null : v;
  }

  return ConsoleLink(slug: segs[0], sessionId: segs[2], thread: q('thread'), fill: q('fill'), seq: seq);
}

/// The console link to a session, or to one of its messages by [seq]; a
/// message in a thread names the thread's root too (`?thread=<root>`).
/// Null for an account on a server whose console the app doesn't know.
Uri? sessionLink(AppState app, String slug, String sessionId, {int? seq, String? thread}) => consoleUri(
      app,
      slug,
      'sessions/$sessionId',
      query: thread == null ? null : {'thread': thread},
      fragment: seq == null ? null : 'msg=$seq',
    );

/// A console artifact link: `/<org>/artifacts/<id>[?revision=<n>]` (what an agent's publish returns).
class ArtifactLink {
  const ArtifactLink({required this.slug, required this.artifactId, this.revision, this.uri});
  final String slug;
  final String artifactId;

  /// The revision the link is pinned to; null opens the latest.
  final int? revision;

  /// The link as given, for the browser when the app can't open it.
  final Uri? uri;
}

/// Parses a console artifact link of this build's console (or of [hosts], the consoles accounts here came
/// from); null otherwise. Share links (`/share/<token>`) are not artifact links.
ArtifactLink? parseArtifactLink(String raw, AppEnv env, {Iterable<String> hosts = const []}) {
  final u = Uri.tryParse(raw);
  if (u == null || u.scheme != 'https') return null;
  final host = u.host.toLowerCase();
  if (host != env.callbackHost.toLowerCase() && !hosts.any((h) => h.toLowerCase() == host)) return null;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length != 3 || segs[1] != 'artifacts' || !isArtifactId(segs[2])) return null;
  return ArtifactLink(
    slug: segs[0],
    artifactId: segs[2],
    revision: requestedRevision(u.queryParameters['revision']),
    uri: u,
  );
}

/// The console page of an artifact, pinned to [revision] when given; null when the console isn't known.
Uri? artifactConsoleLink(AppState app, String slug, String artifactId, {int? revision}) => consoleUri(
      app,
      slug,
      'artifacts/$artifactId',
      query: revision == null ? null : {'revision': '$revision'},
    );

/// A share link: `https://<console>/share/<token>` (`artifacts.md` §8.3).
class ShareLink {
  const ShareLink({required this.token, required this.uri});
  final String token;

  /// The link as given: its console, and the page the browser opens when the app can't.
  final Uri uri;

  /// The console that minted it, `https://host[:port]`.
  Uri get origin => Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null);
}

/// Parses a share link of this build's console (or of [hosts], the consoles accounts here came from); null otherwise.
ShareLink? parseShareLink(String raw, AppEnv env, {Iterable<String> hosts = const []}) {
  if (isFolderShareAddress(raw)) return null;
  final u = Uri.tryParse(raw);
  if (u == null || u.scheme != 'https') return null;
  final host = u.host.toLowerCase();
  if (host != env.callbackHost.toLowerCase() && !hosts.any((h) => h.toLowerCase() == host)) return null;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length != 2 || segs[0] != 'share' || segs[1] == 'folders') return null;
  final token = shareTokenOf(segs[1]);
  return token == null ? null : ShareLink(token: token, uri: u);
}

/// The folder share namespace, including incomplete addresses that must stay out of the artifact share viewer.
bool isFolderShareAddress(String raw) => _folderShareNamespace.hasMatch(_rawLinkPath(raw));

final _linkPath = RegExp(r'^[a-z][a-z0-9+.-]*://[^/?#]*([^?#]*)', caseSensitive: false);
final _folderShareNamespace = RegExp(r'^/+share/+folders(?:/|$)');
final _folderSharePath = RegExp(r'^/share/folders/[A-Za-z0-9_-]{43}$');

// Inspect the raw path before Uri normalizes dot segments.
String _rawLinkPath(String raw) => _linkPath.firstMatch(raw)?.group(1) ?? '';

/// A folder's public page or an item in it. Return the entire URI so the browser receives
/// `artifact`, `folder` and any other query parameters unchanged.
Uri? parseFolderShareLink(String raw, {required Iterable<String> consoleOrigins}) {
  final path = _rawLinkPath(raw);
  if (!_folderSharePath.hasMatch(path)) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.path != path) {
    return null;
  }
  return consoleOrigins.any((origin) => sameOrigin(origin, uri.origin)) ? uri : null;
}

