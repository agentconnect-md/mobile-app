import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/app_state.dart';
import '../../core/auth/native.dart';
import '../../core/share_links.dart';
import '../../ui/platform.dart';

Iterable<String> _consoleOrigins(AppState app) sync* {
  for (final env in app.environments) {
    if (env.callbackHost.isNotEmpty) yield 'https://${env.callbackHost}';
  }
  for (final account in app.accounts) {
    if (account.consoleOrigin case final origin?) yield origin;
  }
}

Future<void> _openInBrowser(Uri uri) async {
  try {
    if (isAndroid) {
      await Native.openInBrowser(uri);
    } else {
      // iOS sends an app's own universal links to the browser when opened from that app.
      // The Mac app has no Associated Domains.
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  } catch (_) {
    // A launcher failure can contain the URL and its share token.
  }
}

/// Handles a folder link tapped in a message or preview. Other sites keep ordinary web-link behavior.
bool openIfFolderShareLink(BuildContext context, String raw) {
  if (!isFolderShareAddress(raw)) return false;
  final uri = Uri.tryParse(raw);
  if (uri == null) return true;
  final origins = _consoleOrigins(AppScope.read(context));
  if (!origins.any((origin) => Uri.tryParse(origin)?.host == uri.host)) {
    return false;
  }
  final link = parseFolderShareLink(raw, consoleOrigins: origins);
  if (link != null) unawaited(_openInBrowser(link));
  return true;
}

/// Receives folder shares delivered by the OS, including before sign-in. The browser reads the public share.
class FolderShareLinkListener extends StatefulWidget {
  const FolderShareLinkListener({super.key, required this.child});

  final Widget child;

  @override
  State<FolderShareLinkListener> createState() =>
      _FolderShareLinkListenerState();
}

class _FolderShareLinkListenerState extends State<FolderShareLinkListener> {
  late final StreamSubscription<String> _links;
  String? _pending;

  @override
  void initState() {
    super.initState();
    _links = Native.links.listen(_receive);
    Native.initialLink(where: isFolderShareAddress).then((raw) {
      if (raw != null) _receive(raw);
    });
  }

  void _receive(String raw) {
    if (!mounted || !isFolderShareAddress(raw)) return;
    _pending = raw;
    _openPending(AppScope.read(context));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _openPending(AppScope.of(context));
  }

  void _openPending(AppState app) {
    if (!app.ready || _pending == null) return;
    final link = parseFolderShareLink(
      _pending!,
      consoleOrigins: _consoleOrigins(app),
    );
    _pending = null;
    if (link != null) unawaited(_openInBrowser(link));
  }

  @override
  void dispose() {
    _links.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
