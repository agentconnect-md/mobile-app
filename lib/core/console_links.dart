import 'api/models.dart';
import 'auth/app_state.dart';

/// Links into the web console: the console origin a QR sign-in recorded,
/// else the callback host of the account's server (the console serves the
/// sign-in callback). An account on a server the app no longer knows has no
/// known console: null.
Uri? consoleUri(AppState app, String slug, String path, {Map<String, String>? query, String? fragment}) {
  final origin = consoleOrigin(app);
  if (origin == null) return null;
  final segs = [slug, ...path.split('/').where((s) => s.isNotEmpty)];
  return origin.replace(
    pathSegments: segs,
    queryParameters: query == null || query.isEmpty ? null : query,
    fragment: fragment,
  );
}

/// The open account's console origin (`https://host[:port]`), or null when its console isn't known.
Uri? consoleOrigin(AppState app) {
  final a = app.current;
  if (a == null) return null;
  final origin = a.consoleOrigin == null ? null : Uri.tryParse(a.consoleOrigin!);
  final host = origin != null && origin.host.isNotEmpty ? origin.host : app.envOf(a)?.callbackHost;
  if (host == null || host.isEmpty) return null;
  return Uri(scheme: 'https', host: host, port: origin != null && origin.host.isNotEmpty && origin.hasPort ? origin.port : null);
}

/// The current org's console slug (`/{slug}/…`), or `-` when the server
/// doesn't name one; the console then falls back to the signed-in org.
Future<String> currentOrgSlug(AppState app) async {
  final id = app.current?.orgId;
  try {
    for (final Org o in await app.client.orgs()) {
      if (o.id == id && (o.slug?.isNotEmpty ?? false)) return o.slug!;
    }
  } catch (_) {}
  return '-';
}

/// The open account's role in its organization (`owner`, `admin`, `member`), or null when it can't be read.
Future<String?> currentOrgRole(AppState app) async {
  final id = app.current?.orgId;
  try {
    for (final Org o in await app.client.orgs()) {
      if (o.id == id) return o.role;
    }
  } catch (_) {}
  return null;
}
