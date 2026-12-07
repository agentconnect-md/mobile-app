import 'dart:convert';

import '../api/api_client.dart';
import '../api/artifacts.dart';

// The app's side of the artifact host page's bridge, contract v1 (agentconnect `mobile-artifacts.md` §4.2, web
// `lib/artifact-content/mobile-host-protocol.ts`): the page asks for the revision and for signed file URLs, native
// answers only for the one revision it opened, and the page reports what it shows. No credential reaches the page.

/// The bridge contract this app speaks (protocol `MOBILE_ARTIFACT_HOST_VERSION`).
const artifactHostVersion = 1;

/// The channel object native injects into the host page's main frame.
const artifactHostChannel = 'acArtifactHost';

/// UTF-16 units of one page message read at most (the page's own cap on native's replies).
const maxHostMessage = 1024 * 1024;

const _maxId = 64;
const _maxTitle = 512;
const _maxViewerPath = 2048;
const _maxMessage = 2000;
final _code = RegExp(r'^[A-Za-z0-9_.:-]{1,64}$');
final _lang = RegExp(r'^[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8}){0,6}$');
final _control = RegExp(r'[\u0000-\u001f\u007f]');

/// Native's own refusal codes, besides the CP's.
abstract final class HostErrorCode {
  /// A path that is not in the open revision's manifest.
  static const notInRevision = 'not-in-revision';

  /// A request in another contract version.
  static const version = 'unsupported-version';

  /// Signing failed without a CP code (network, a malformed answer).
  static const signFailed = 'sign-failed';
}

/// The host page's address on a console, or null when the app can't use it: no https console origin, no host page
/// advertised (an older console), or a bridge version this app does not speak. Nothing is loaded then.
Uri? artifactHostPage(Uri? consoleOrigin, ArtifactMobileHost? host) {
  if (consoleOrigin == null || host == null || host.version != artifactHostVersion) return null;
  if (consoleOrigin.scheme != 'https' || consoleOrigin.host.isEmpty) return null;
  final path = host.path;
  if (!path.startsWith('/') ||
      path.startsWith('//') ||
      path.length > 256 ||
      path.contains(RegExp(r'[?#\\\s]')) ||
      path.split('/').any((s) => s == '.' || s == '..')) {
    return null;
  }
  return Uri(
    scheme: 'https',
    host: consoleOrigin.host,
    port: consoleOrigin.hasPort ? consoleOrigin.port : null,
    path: path,
  );
}

/// iOS: whether a web view limited to the build's App-Bound Domains ([domains], Info.plist `WKAppBoundDomains`) can
/// run the host page on [consoleHost] with artifact frames on [contentDomain]: the console host is listed, and the
/// content domain is listed or under a listed domain (WebKit lets a listed domain cover its subdomains).
bool appBoundCovers(List<String> domains, String consoleHost, String? contentDomain) {
  String norm(String d) {
    final t = d.trim().toLowerCase();
    return t.endsWith('.') ? t.substring(0, t.length - 1) : t;
  }

  final listed = {for (final d in domains) norm(d)}..remove('');
  final console = norm(consoleHost);
  final content = norm(contentDomain ?? '');
  if (console.isEmpty || content.isEmpty || !listed.contains(console)) return false;
  return listed.any((d) => content == d || content.endsWith('.$d'));
}

/// The origin string a bridge accepts messages from: `https://host[:port]`.
String hostOrigin(Uri page) => page.hasPort && page.port != 443 ? 'https://${page.host}:${page.port}' : 'https://${page.host}';

/// Native's rule for which frame the bridge answers (`HostFrameRule` in iOS and macOS `ArtifactHost.swift`, `receive`
/// in Android `ArtifactHost.kt`), kept here to be unit tested: the main frame on the console [origin] only; a main frame
/// on any other origin (an app-bound content domain) and every subframe are refused. [port] 0 is the default port.
bool acceptsHostFrame({
  required bool isMainFrame,
  required String scheme,
  required String host,
  required int port,
  required String origin,
}) {
  if (!isMainFrame || scheme.toLowerCase() != 'https' || host.isEmpty) return false;
  final p = port == 0 || port == 443 ? '' : ':$port';
  return 'https://${host.toLowerCase()}$p' == origin;
}

/// Whether a main-frame navigation stays on the host page (the only top level the artifact web view may show).
bool isHostPageUrl(Uri page, Uri url) =>
    url.scheme == 'https' &&
    url.host.toLowerCase() == page.host.toLowerCase() &&
    url.port == page.port &&
    url.path == page.path;

/// Why the host page shows less than the revision; [unknown] is a reason added within v1 that this app predates.
enum HostFallbackReason {
  noServiceWorker('no-service-worker'),
  registrationFailed('registration-failed'),
  timeout('timeout'),
  noContentDomain('no-content-domain'),
  noPreview('no-preview'),
  tooLarge('too-large'),
  previewFailed('preview-failed'),
  unknown('');

  const HostFallbackReason(this.wire);
  final String wire;

  static HostFallbackReason of(String wire) =>
      values.firstWhere((r) => r != unknown && r.wire == wire, orElse: () => unknown);

  /// A site shown in `srcdoc`: only its entry page draws, links to its other pages do not work.
  bool get entryOnly => switch (this) {
        noServiceWorker || registrationFailed || timeout || noContentDomain => true,
        _ => false,
      };
}

/// A site page path the page could report and take back (web `readViewerPath`): absolute on the revision's origin,
/// outside `/__ac/`.
bool isViewerPath(Object? p) =>
    p is String &&
    p.startsWith('/') &&
    !p.startsWith('//') &&
    !p.startsWith('/__ac/') &&
    p.length <= _maxViewerPath &&
    !p.contains(r'\') &&
    !_control.hasMatch(p);

/// What the page tells native without asking anything.
sealed class HostEvent {
  const HostEvent();
}

/// The site page shown, null at the entry; native passes it back when the revision opens again.
class HostPathEvent extends HostEvent {
  const HostPathEvent(this.path);
  final String? path;
}

/// A viewer (Office, sheets, pdf.js) is ready or failed.
class HostViewerEvent extends HostEvent {
  const HostViewerEvent({required this.ready});
  final bool ready;
}

class HostFallbackEvent extends HostEvent {
  const HostFallbackEvent(this.reason);
  final HostFallbackReason reason;
}

/// The body is drawn.
class HostRenderedEvent extends HostEvent {
  const HostRenderedEvent();
}

/// The entry failed to load; [message] is the page's, for diagnostics only (never shown or logged with content).
class HostFailedEvent extends HostEvent {
  const HostFailedEvent(this.message);
  final String message;
}

/// What native opens: one revision of one artifact, fixed for the bridge's life, plus how to show it.
class HostOpen {
  const HostOpen({
    required this.artifactId,
    required this.title,
    required this.revision,
    required this.formFactor,
    required this.lang,
    required this.dark,
    this.path,
  });
  final String artifactId;
  final String title;
  final ArtifactRevision revision;

  /// `phone` (iPhone, Android) or `desktop` (the Mac); native decides, never the page's width.
  final String formFactor;

  /// A BCP 47 tag.
  final String lang;
  final bool dark;

  /// The site page to open first, as the page last reported it.
  final String? path;

  /// The manifest the page receives: the CP's as read, else rebuilt from the parsed files.
  Map<String, Object?> get manifest =>
      revision.manifest ??
      {
        'entry': revision.entry,
        'files': [
          for (final f in revision.files) {'path': f.path, 'bytes': f.bytes, 'mediaType': f.mediaType, 'sha256': f.sha256},
        ],
      };

  Map<String, Object?> toMessage(String id) => {
        'v': artifactHostVersion,
        'id': id,
        't': 'open',
        'artifactId': artifactId.toLowerCase(),
        'title': _title(),
        'revision': {'number': revision.summary.number, 'manifest': manifest},
        'formFactor': formFactor,
        'lang': _lang.hasMatch(lang) ? lang : 'en',
        'theme': dark ? 'dark' : 'light',
        'path': isViewerPath(path) ? path : null,
      };

  // The page takes 1–512 characters.
  String _title() {
    final t = title.trim().isEmpty ? artifactFileName(revision.entry) : title;
    return t.length > _maxTitle ? t.substring(0, _maxTitle) : t;
  }
}

/// One open revision's bridge: answers `hello` with [open], `sign` only for that revision's manifest paths (from
/// [sign], which batch-signs the revision), passes events to [onEvent], and refuses or ignores everything else.
class ArtifactHostBridge {
  ArtifactHostBridge({required this.open, required this.sign, required this.onEvent});

  /// Read at each `hello`, so a reload gets the current theme, language and path.
  final HostOpen Function() open;

  /// A signed GET for one manifest path; throws on failure (an [ApiException] carries the CP's code).
  final Future<String> Function(String path) sign;
  final void Function(HostEvent event) onEvent;

  /// The page asked for the revision at least once.
  bool helloSeen = false;

  /// Handles one message from the page (a JSON string, as both transports deliver it); returns the reply as a
  /// JSON string, or null when the message gets none (an event, or something malformed, which is dropped).
  Future<String?> handle(String raw) async {
    if (raw.length > maxHostMessage) return null;
    final Object? m;
    try {
      m = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (m is! Map) return null;
    final id = m['id'];
    final idOk = id is String && id.isNotEmpty && id.length <= _maxId;
    if (m['v'] != artifactHostVersion) {
      // A page in another version: it reads this as "update the app" and stops.
      return idOk ? _reply({'v': artifactHostVersion, 'id': id, 't': 'error', 'code': HostErrorCode.version}) : null;
    }
    switch (m['t']) {
      case 'hello':
        if (!idOk) return null;
        helloSeen = true;
        return _reply(open().toMessage(id));
      case 'sign':
        if (!idOk) return null;
        return _reply(await _sign(id, m['path']));
      default:
        final e = _event(m);
        if (e != null) onEvent(e);
        return null;
    }
  }

  Future<Map<String, Object?>> _sign(String id, Object? path) async {
    Map<String, Object?> error(String code) => {'v': artifactHostVersion, 'id': id, 't': 'error', 'code': code};
    if (path is! String || !open().revision.files.any((f) => f.path == path)) return error(HostErrorCode.notInRevision);
    try {
      final url = await sign(path);
      return {'v': artifactHostVersion, 'id': id, 't': 'signed', 'url': url};
    } on ApiException catch (e) {
      final code = e.code;
      return error(code != null && _code.hasMatch(code) ? code : HostErrorCode.signFailed);
    } catch (_) {
      return error(HostErrorCode.signFailed);
    }
  }

  static String _reply(Map<String, Object?> m) => jsonEncode(m);

  static HostEvent? _event(Map<dynamic, dynamic> m) {
    switch (m['t']) {
      case 'path':
        final p = m['path'];
        if (p == null) return const HostPathEvent(null);
        return isViewerPath(p) ? HostPathEvent(p as String) : null;
      case 'viewer':
        final s = m['state'];
        return s == 'ready' || s == 'failed' ? HostViewerEvent(ready: s == 'ready') : null;
      case 'fallback':
        final r = m['reason'];
        if (r is! String) return null;
        final reason = HostFallbackReason.of(r);
        // A reason added later within v1 is ignored, as the contract says.
        return reason == HostFallbackReason.unknown ? null : HostFallbackEvent(reason);
      case 'rendered':
        return const HostRenderedEvent();
      case 'failed':
        final msg = m['message'];
        final text = msg is String ? msg : '';
        return HostFailedEvent(text.length > _maxMessage ? text.substring(0, _maxMessage) : text);
      default:
        return null;
    }
  }
}

/// The site page each opened revision last showed, for this process: reopening goes back to it.
abstract final class HostPaths {
  static final Map<String, String?> _paths = {};
  static String _key(String artifactId, int revision) => '$artifactId:$revision';
  static String? of(String artifactId, int revision) => _paths[_key(artifactId, revision)];
  static void set(String artifactId, int revision, String? path) {
    _paths.remove(_key(artifactId, revision));
    _paths[_key(artifactId, revision)] = path;
    while (_paths.length > 50) {
      _paths.remove(_paths.keys.first);
    }
  }

  static void clear() => _paths.clear();
}
