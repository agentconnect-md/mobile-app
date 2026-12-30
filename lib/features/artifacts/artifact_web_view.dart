import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/files.dart';
import '../../core/artifacts/load_retry.dart';
import '../../core/artifacts/web_host.dart';
import '../../core/artifacts/web_host_native.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/adaptive.dart';
import 'artifact_loading.dart';

/// How long the host page has to ask for its revision before the viewer gives up on it.
const hostHelloTimeout = Duration(seconds: 20);

/// The artifact web view's creation settings. WebKit plays media inline, as a page does in the browser; on iOS the
/// view is limited to the App-Bound Domains, the only web view where WebKit runs service workers and the bridge once
/// the app declares `WKAppBoundDomains` (agentconnect #4633 phase 0). The Mac needs no limit.
PlatformWebViewControllerCreationParams artifactWebViewParams() => WebViewPlatform.instance is WebKitWebViewPlatform
    ? WebKitWebViewControllerCreationParams(limitsNavigationsToAppBoundDomains: isIOS, allowsInlineMediaPlayback: true)
    : const PlatformWebViewControllerCreationParams();

/// One revision in the console's artifact host page (agentconnect `mobile-artifacts.md` §4.2, §4.3): the page is the
/// web view's only top level, native feeds it the revision and signed file URLs over the bridge, and every other
/// main-frame navigation, popup, download and permission is refused. A fallback the page reports is explained above
/// it with Open in browser and Download; a dead renderer shows a reload.
class ArtifactWebHost extends StatefulWidget {
  const ArtifactWebHost({
    super.key,
    required this.page,
    required this.artifactId,
    required this.title,
    required this.revision,
    required this.files,
    required this.onOpenInBrowser,
    this.onDownload,
    this.onSystemPreview,
  });

  /// The host page on the open account's console.
  final Uri page;
  final String artifactId;
  final String title;
  final ArtifactRevision revision;
  final ArtifactFiles files;
  final VoidCallback onOpenInBrowser;

  /// Null where the page offers no download.
  final VoidCallback? onDownload;

  /// iOS and the Mac, Office files: QuickLook, offered with every fallback.
  final VoidCallback? onSystemPreview;

  @override
  State<ArtifactWebHost> createState() => _ArtifactWebHostState();
}

enum _Failure { load, crashed, timeout, outdated }

class _ArtifactWebHostState extends State<ArtifactWebHost> with LoadRetrying implements ArtifactHostHandler {
  WebViewController? _controller;
  late final ArtifactHostBridge _bridge = ArtifactHostBridge(open: _open, sign: _sign, onEvent: _event);
  int _generation = 0;
  bool _loading = true;
  _Failure? _failure;
  HostFallbackReason? _fallback;
  bool _entryFailed = false;

  /// A failure that passes: the page loads again by itself, or says what the problem is once that has stopped.
  bool _passing = false;

  /// Why the page's last request for a signed URL failed.
  Object? _signError;

  /// The page was loaded again after failing on an entry that can be read.
  bool _entryRetried = false;
  bool _noticeDismissed = false;
  Timer? _helloTimer;
  String _lang = 'en';
  bool _dark = false;
  Color _background = const Color(0xFFFFFFFF);
  bool _started = false;

  ArtifactHostDriver get _driver => ArtifactHostDriver.instance;
  int get _number => widget.revision.summary.number;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lang = Localizations.localeOf(context).toLanguageTag();
    _dark = Theme.of(context).brightness == Brightness.dark;
    _background = context.pal.surface;
    if (!_started) {
      _started = true;
      widget.files.manifest(widget.revision.files);
      unawaited(_start());
    }
  }

  @override
  void dispose() {
    _helloTimer?.cancel();
    final c = _controller;
    if (c != null) unawaited(_driver.detach(c));
    super.dispose();
  }

  HostOpen _open() => HostOpen(
        artifactId: widget.artifactId,
        title: widget.title,
        revision: widget.revision,
        formFactor: isMacOS ? 'desktop' : 'phone',
        lang: _lang,
        dark: _dark,
        path: HostPaths.of(widget.artifactId, _number),
      );

  // From the revision's batch signature, never within a minute of its expiry; the page caches the bytes.
  Future<String> _sign(String path) async {
    try {
      final f = await widget.files.sign(path);
      _signError = null;
      return f.url.toString();
    } catch (e) {
      _signError = e;
      rethrow;
    }
  }

  /// The page says only that its entry failed: the signing, or a small read, tells why.
  Future<void> _entryLost() async {
    final generation = _generation;
    final entry = widget.revision.entryFile;
    final error = _signError ?? (entry == null ? null : await widget.files.probe(entry.path));
    if (!mounted || generation != _generation || _failure != null || _passing) return;
    if (error != null && loadFailureOf(error).passes) return _failPassing(error);
    if (error == null && !_entryRetried) {
      _entryRetried = true;
      return _failPassing(NetworkException());
    }
    setState(() {
      _loading = false;
      _entryFailed = true;
    });
  }

  void _failPassing(Object error) {
    _helloTimer?.cancel();
    setState(() {
      _passing = true;
      _loading = false;
    });
    loading.failed(error);
  }

  /// The host page didn't load.
  void _pageFailed(Object error) {
    if (_passing || _failure != null) return;
    if (loadFailureOf(error).passes) return _failPassing(error);
    _fail(_Failure.load);
  }

  @override
  void read() => _reload();

  void _event(HostEvent e) {
    if (!mounted) return;
    switch (e) {
      case HostPathEvent(:final path):
        HostPaths.set(widget.artifactId, _number, path);
      case HostFallbackEvent(:final reason):
        setState(() {
          _loading = false;
          _fallback = reason;
        });
      case HostFailedEvent():
        unawaited(_entryLost());
      case HostRenderedEvent() || HostViewerEvent():
        loading.succeeded();
        if (_loading) setState(() => _loading = false);
    }
  }

  @override
  Future<String?> message(String data) => _bridge.handle(data);

  @override
  void gone() {
    if (mounted) _fail(_Failure.crashed);
  }

  void _fail(_Failure f) {
    _helloTimer?.cancel();
    setState(() {
      _failure = f;
      _loading = false;
    });
  }

  Future<void> _start() async {
    final page = widget.page;
    final controller = WebViewController.fromPlatformCreationParams(
      artifactWebViewParams(),
      // Camera, microphone and the like are never granted to artifact content.
      onPermissionRequest: (request) => request.deny(),
    );
    _controller = controller;
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(_background);
      await controller.setNavigationDelegate(NavigationDelegate(
        // The top level stays on the host page; frames inside it navigate as on the web.
        onNavigationRequest: (r) {
          if (!r.isMainFrame) return NavigationDecision.navigate;
          final url = Uri.tryParse(r.url);
          return url != null && isHostPageUrl(page, url) ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onPageFinished: (_) {
          if (mounted && _loading && _failure == null) setState(() => _loading = false);
        },
        onWebResourceError: (e) {
          if (!mounted || controller != _controller) return;
          if (e.errorType == WebResourceErrorType.webContentProcessTerminated) return _fail(_Failure.crashed);
          if (e.isForMainFrame ?? false) _pageFailed(NetworkException());
        },
        onHttpError: (e) {
          final u = e.request?.uri;
          if (mounted && controller == _controller && u != null && isHostPageUrl(page, u)) {
            _pageFailed(ApiException(e.response?.statusCode ?? 0));
          }
        },
        // No certificate exceptions: a console outside the system's trust falls back to the browser.
        onSslAuthError: (e) => e.cancel(),
      ));
      final failure = await _driver.attach(
        controller,
        origin: hostOrigin(page),
        hostPath: page.path,
        handler: this,
      );
      if (!mounted || controller != _controller) return;
      if (failure != null) {
        return _fail(failure == HostAttachFailure.outdatedWebView ? _Failure.outdated : _Failure.load);
      }
      _helloTimer = Timer(hostHelloTimeout, () {
        if (mounted && controller == _controller && !_bridge.helloSeen && _failure == null) _fail(_Failure.timeout);
      });
      await controller.loadRequest(page);
    } catch (_) {
      if (mounted && controller == _controller) _fail(_Failure.load);
    }
  }

  void _reload() {
    final old = _controller;
    if (old != null) unawaited(_driver.detach(old));
    _helloTimer?.cancel();
    setState(() {
      _controller = null;
      _generation++;
      _failure = null;
      _fallback = null;
      _entryFailed = false;
      _passing = false;
      _signError = null;
      _noticeDismissed = false;
      _loading = true;
      _bridge.helloSeen = false;
    });
    unawaited(_start());
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (_passing) return loading.problem == null ? LoadProblemView(loading) : _failed(l, _Failure.load);
    final failure = _failure;
    if (failure != null) return _failed(l, failure);
    final c = _controller;
    final notice = _noticeDismissed ? null : _noticeText(l);
    return Column(children: [
      if (notice != null)
        HostNoticeBar(
          text: notice,
          onOpenInBrowser: widget.onOpenInBrowser,
          onDownload: widget.onDownload,
          onSystemPreview: widget.onSystemPreview,
          onDismiss: () => setState(() => _noticeDismissed = true),
        ),
      Expanded(
        child: Stack(children: [
          if (c != null)
            Positioned.fill(
              child: WebViewWidget(
                key: ValueKey(_generation),
                controller: c,
                // Every touch goes to the page: decks swipe, canvases drag and pinch.
                gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
              ),
            ),
          // iOS keeps its edge swipe back: the page never gets the screen's very edge.
          if (isIOS)
            const Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 20,
              child: SizedBox.expand(child: ColoredBox(color: Color(0x00000000))),
            ),
          if (_loading) const Center(child: Spinner()),
        ]),
      ),
    ]);
  }

  /// An HTML entry with no other file in its revision: nothing else of the site could fail to load.
  bool get _singlePage {
    final r = widget.revision;
    final files = r.files.isNotEmpty ? r.files.length : r.summary.fileCount;
    return files <= 1 && artifactKind(r.summary.entryMediaType, r.entry) == ArtifactKind.page;
  }

  String? _noticeText(AppLocalizations l) {
    if (_entryFailed) return l.artifactHostEntryFailed;
    return switch (_fallback) {
      null || HostFallbackReason.unknown => null,
      // A page that is its revision's only file loses nothing when the page draws it alone.
      final r when r.entryOnly => _singlePage ? null : l.artifactHostEntryOnly,
      HostFallbackReason.tooLarge => l.artifactHostTooLarge,
      HostFallbackReason.noPreview => l.artifactNoPreview,
      _ => l.artifactPreviewFailed,
    };
  }

  Widget _failed(AppLocalizations l, _Failure f) {
    final (title, body) = switch (f) {
      _Failure.crashed => (l.artifactHostCrashedTitle, l.artifactHostCrashedBody),
      _Failure.outdated => (l.artifactHostOutdatedTitle, l.artifactHostOutdatedBody),
      _Failure.load when loading.problem == LoadFailure.unreachable => (l.artifactUnreachableTitle, l.artifactUnreachableBody),
      _Failure.load when loading.problem == LoadFailure.server => (l.artifactServerErrorTitle, l.artifactServerErrorBody),
      _Failure.timeout || _Failure.load => (l.artifactLoadFailed, l.artifactHostFailedBody),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(f == _Failure.crashed ? AppIcons.warningAmberRounded : AppIcons.cloudOff, size: 40, color: context.pal.tertiary),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: TextStyle(color: context.pal.secondary, fontSize: 14)),
          const SizedBox(height: 18),
          if (f != _Failure.outdated) ...[
            FilledButton(onPressed: loading.retry, child: Text(l.tryAgain)),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: widget.onOpenInBrowser, child: Text(l.artifactOpenInBrowser)),
          ] else
            FilledButton(onPressed: widget.onOpenInBrowser, child: Text(l.artifactOpenInBrowser)),
          if (widget.onSystemPreview != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: widget.onSystemPreview, child: Text(l.artifactSystemPreview)),
          ],
          if (widget.onDownload != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: widget.onDownload, child: Text(l.artifactDownload)),
          ],
        ]),
      ),
    );
  }
}

/// Why the page shows less than the revision, with what to do instead (never color alone: a sentence and buttons).
class HostNoticeBar extends StatelessWidget {
  const HostNoticeBar({
    super.key,
    required this.text,
    required this.onOpenInBrowser,
    this.onDownload,
    this.onSystemPreview,
    this.onDismiss,
  });
  final String text;
  final VoidCallback onOpenInBrowser;
  final VoidCallback? onDownload;
  final VoidCallback? onSystemPreview;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 4),
        decoration: BoxDecoration(color: p.infoSoft, border: Border(bottom: BorderSide(color: p.hairline))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(AppIcons.infoOutline, size: 16, color: p.info),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.ink))),
            if (onDismiss != null)
              IconButton(
                tooltip: l.artifactDismiss,
                onPressed: onDismiss,
                visualDensity: VisualDensity.compact,
                icon: Icon(AppIcons.close, size: 16, color: p.secondary),
              ),
          ]),
          Wrap(spacing: 4, children: [
            if (onSystemPreview != null) TextButton(onPressed: onSystemPreview, child: Text(l.artifactSystemPreview)),
            TextButton(onPressed: onOpenInBrowser, child: Text(l.artifactOpenInBrowser)),
            if (onDownload != null) TextButton(onPressed: onDownload, child: Text(l.artifactDownload)),
          ]),
        ]),
      ),
    );
  }
}
