import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/auth/app_state.dart';
import '../../core/auth/device_link.dart';
import '../../core/auth/native.dart';
import '../../core/auth/qr_link.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../nav.dart';

/// QR sign-in (agentconnect `mobile-devices-qr-login.md` §8.2): the camera
/// scanner, and the screen a scanned code or an opened sign-in link lands on
/// (unknown-server confirmation, "Confirm on your computer", the account it
/// signed in to, errors).

/// Phones only: the Mac has no scanner, but accepts `agentconnect://link` links.
bool get qrScanAvailable => !isMacOS;

/// Opens the camera scanner.
Future<void> openQrScanner(BuildContext context) => push<void>(context, const QrScannerScreen());

/// Opens the post-scan screen for a sign-in link (universal link, App Link or `agentconnect://link`).
Future<void> openQrLink(BuildContext context, String raw) =>
    push<void>(context, QrSignInScreen(parsed: parseQrLink(raw)));

/// Full-screen camera with a square viewfinder and a torch toggle.
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});
  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> with WidgetsBindingObserver {
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  bool _notACode = false;
  Timer? _hint;

  @override
  void initState() {
    super.initState();
    // The widget only follows the app's lifecycle for a controller of its own.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_done) return;
    switch (state) {
      case AppLifecycleState.resumed:
        // Also retries after camera access was allowed in Settings, clearing the error screen.
        unawaited(_quietly(_camera.start));
      case AppLifecycleState.inactive:
        if (_camera.value.isRunning) unawaited(_quietly(_camera.stop));
      default:
        break;
    }
  }

  /// A start racing another start, or after disposal, is not worth an error: the state says what happened.
  static Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on MobileScannerException {
      // Shown through the controller's state (errorBuilder).
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hint?.cancel();
    unawaited(_camera.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      final parsed = parseQrLink(raw);
      // Another QR code: say so, keep scanning.
      if (parsed.problem == QrLinkProblem.notACode) {
        _hint?.cancel();
        _hint = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _notACode = false);
        });
        if (!_notACode) setState(() => _notACode = true);
        continue;
      }
      _done = true;
      Haptics.medium();
      unawaited(_quietly(_camera.stop));
      final app = AppScope.read(context);
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => AppScope(state: app, child: QrSignInScreen(parsed: parsed))));
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(l.qrScanTitle),
        actions: [
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _camera,
            builder: (context, state, _) {
              if (state.torchState == TorchState.unavailable) return const SizedBox.shrink();
              final on = state.torchState == TorchState.on;
              return IconButton(
                tooltip: on ? l.qrTorchOff : l.qrTorchOn,
                icon: Icon(on ? AppIcons.flashlightOn : AppIcons.flashlightOff),
                onPressed: _camera.toggleTorch,
              );
            },
          ),
        ],
      ),
      body: MobileScanner(
        controller: _camera,
        onDetect: _onDetect,
        errorBuilder: (context, error) => QrCameraProblem(
          denied: error.errorCode == MobileScannerErrorCode.permissionDenied,
        ),
        overlayBuilder: (context, constraints) => _Viewfinder(size: constraints.biggest, notACode: _notACode),
      ),
    );
  }
}

/// The square to aim with, the hint above it and, after another QR code, "This is not a sign-in code".
class _Viewfinder extends StatelessWidget {
  const _Viewfinder({required this.size, required this.notACode});
  final Size size;
  final bool notACode;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final side = (size.shortestSide * 0.7).clamp(160.0, 320.0);
    return IgnorePointer(
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                l.qrScanHint,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(height: 24),
            Container(
              width: side,
              height: side,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 44,
              child: notACode
                  ? Semantics(
                      liveRegion: true,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text(l.qrErrNotACode, style: const TextStyle(color: Colors.white, fontSize: 15)),
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// No camera: denied (with a way to the system settings) or unavailable.
/// Both offer to go back to the browser sign-in.
class QrCameraProblem extends StatelessWidget {
  const QrCameraProblem({super.key, required this.denied});
  final bool denied;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ColoredBox(
      color: p.canvas,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Icon(AppIcons.photoCameraOutlined, size: 40, color: p.tertiary),
              const SizedBox(height: 16),
              Text(
                denied ? l.qrCameraDenied : l.qrCameraUnavailable,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 24),
              if (denied) ...[
                FilledButton(onPressed: Native.openAppSettings, child: Text(l.openSettings)),
                const SizedBox(height: 8),
              ],
              OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l.signInWithBrowser)),
            ]),
          ),
        ),
      ),
    );
  }
}

enum _Step { confirmServer, connecting, waiting, review, error }

/// Where a scanned code or an opened sign-in link lands.
class QrSignInScreen extends StatefulWidget {
  const QrSignInScreen({super.key, required this.parsed});
  final QrLinkParse parsed;
  @override
  State<QrSignInScreen> createState() => _QrSignInScreenState();
}

class _QrSignInScreenState extends State<QrSignInScreen> {
  late final AppState _app;
  late _Step _step;
  String? _error;
  QrCancel? _cancel;
  QrPending? _pending;
  String? _device;

  /// The number to pick on the console (number matching); null from a server without it.
  int? _match;
  bool _opening = false;

  QrLink? get _link => widget.parsed.link;

  @override
  void initState() {
    super.initState();
    _app = AppScope.read(context);
    final link = _link;
    if (link == null) {
      _step = _Step.error;
      return;
    }
    // §4.2: a server this phone doesn't know is confirmed before any request.
    _step = _app.isKnownServer(link.apiBase) ? _Step.connecting : _Step.confirmServer;
    if (_step == _Step.connecting) WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    _cancel?.cancel();
    // Left before opening it: the new sign-in is taken back.
    final p = _pending;
    if (p != null && !_opening) unawaited(_app.discardQrAccount(p));
    super.dispose();
  }

  String _text(AppLocalizations l) {
    final problem = widget.parsed.problem;
    if (problem != null) {
      return switch (problem) {
        QrLinkProblem.notACode => l.qrErrNotACode,
        QrLinkProblem.updateApp => l.qrErrUpdateApp,
      };
    }
    return _error ?? l.errSignIn;
  }

  Future<void> _start() async {
    final link = _link!;
    final app = _app;
    final l = AppLocalizations.of(context);
    final cancel = _cancel = QrCancel();
    setState(() => _step = _Step.connecting);
    unawaited(app.devices.info().then((d) {
      if (mounted) setState(() => _device = d?.name);
    }));
    try {
      final pending = await app.qrSignIn(link, cancel: cancel, onClaimed: (number) {
        if (mounted) {
          setState(() {
            _match = number;
            _step = _Step.waiting;
          });
        }
      });
      if (!mounted) {
        unawaited(app.discardQrAccount(pending));
        return;
      }
      setState(() {
        _pending = pending;
        _step = _Step.review;
      });
    } on QrSignInException catch (e) {
      if (!mounted || e.error == QrSignInError.cancelled) return;
      setState(() {
        _error = qrSignInErrorText(l, e.error, link.apiHost);
        _step = _Step.error;
      });
    }
  }

  Future<void> _open() async {
    final p = _pending;
    if (p == null || _opening) return;
    setState(() => _opening = true);
    final nav = Navigator.of(context);
    await _app.openQrAccount(p);
    // The new organization is the open one; back to the app's first screen.
    nav.popUntil((r) => r.isFirst);
  }

  void _close() => Navigator.of(context).maybePop();

  void _scanAgain() {
    final app = _app;
    Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => AppScope(state: app, child: const QrScannerScreen())));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.signInWithQr)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: _body(l)),
          ),
        ),
      ),
    );
  }

  Widget _body(AppLocalizations l) {
    final p = context.pal;
    final host = _link?.apiHost ?? '';
    Widget title(String t) => Text(t,
        textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontSize: 22, fontWeight: FontWeight.w700));
    Widget body(String t) =>
        Text(t, textAlign: TextAlign.center, style: TextStyle(color: p.secondary, fontSize: 15));
    const gap = SizedBox(height: 8);
    const wide = SizedBox(height: 24);
    final column = switch (_step) {
      _Step.confirmServer => [
          Icon(AppIcons.dnsOutlined, size: 40, color: p.tertiary),
          const SizedBox(height: 16),
          title(l.qrServerTitle(host)),
          gap,
          body(l.qrServerBody),
          wide,
          FilledButton(onPressed: _start, child: Text(l.qrContinue)),
          gap,
          OutlinedButton(onPressed: _close, child: Text(l.cancel)),
        ],
      _Step.connecting => [
          const Center(child: Spinner()),
          const SizedBox(height: 16),
          body(l.qrConnecting(host)),
          wide,
          OutlinedButton(onPressed: _close, child: Text(l.cancel)),
        ],
      _Step.waiting => [
          Icon(AppIcons.qrCodeScanner, size: 40, color: p.tertiary),
          const SizedBox(height: 16),
          title(l.qrConfirmTitle),
          gap,
          if (_match == null)
            body(l.qrConfirmBody(_device ?? l.qrThisDevice))
          else ...[
            body(l.qrConfirmMatch(_device ?? l.qrThisDevice)),
            const SizedBox(height: 16),
            Semantics(
              label: l.qrMatchNumberLabel('$_match'),
              excludeSemantics: true,
              child: Text('$_match',
                  key: const Key('qr-match-number'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w700, letterSpacing: 4)),
            ),
          ],
          wide,
          const Center(child: Spinner()),
          wide,
          OutlinedButton(onPressed: _close, child: Text(l.cancel)),
        ],
      _Step.review => [
          Icon(AppIcons.checkCircleOutline, size: 40, color: p.online),
          const SizedBox(height: 16),
          title(l.qrReviewTitle(_pending?.org?.name ?? '')),
          gap,
          if ((_pending?.me?.name ?? '').isNotEmpty) body(l.qrReviewAs(_pending!.me!.name)),
          body(l.qrReviewServer(host)),
          if (_pending?.canWrite == false) ...[gap, body(l.qrReviewViewOnly)],
          const SizedBox(height: 16),
          Text(l.qrReviewHint, textAlign: TextAlign.center, style: TextStyle(color: p.tertiary, fontSize: 13)),
          wide,
          FilledButton(
            onPressed: _opening ? null : _open,
            child: _opening
                ? const SizedBox(width: 18, height: 18, child: Spinner(strokeWidth: 2, onAccent: true))
                : Text(l.qrOpenOrg(_pending?.org?.name ?? '')),
          ),
          gap,
          OutlinedButton(onPressed: _opening ? null : _close, child: Text(l.cancel)),
        ],
      _Step.error => [
          Icon(AppIcons.errorOutline, size: 40, color: p.error),
          const SizedBox(height: 16),
          Semantics(liveRegion: true, child: title(_text(l))),
          wide,
          if (qrScanAvailable && widget.parsed.problem != QrLinkProblem.updateApp) ...[
            FilledButton(onPressed: _scanAgain, child: Text(l.qrScanAgain)),
            gap,
          ],
          OutlinedButton(onPressed: _close, child: Text(l.qrClose)),
        ],
    };
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: column);
  }
}

/// User-facing text for a QR sign-in that stopped; [host] names the server.
String qrSignInErrorText(AppLocalizations l, QrSignInError e, String host) => switch (e) {
  QrSignInError.network => l.qrErrNetwork(host),
  QrSignInError.unsupported => l.qrErrUnsupported,
  QrSignInError.mismatch => l.qrErrMismatch,
  QrSignInError.expired => l.qrErrExpired,
  QrSignInError.used => l.qrErrUsed,
  QrSignInError.invalid => l.qrErrInvalid,
  QrSignInError.denied => l.qrErrDenied,
  QrSignInError.notMember => l.qrErrNotMember,
  QrSignInError.rateLimited => l.qrErrRateLimited,
  QrSignInError.cancelled || QrSignInError.failed => l.errSignIn,
};

/// Opens sign-in links (`https://<console>/mobile/link#…`, `agentconnect://link#…`)
/// wherever the app is, signed in or not: the link the app was launched with, and later ones.
class QrLinkListener extends StatefulWidget {
  const QrLinkListener({super.key, required this.child});
  final Widget child;
  @override
  State<QrLinkListener> createState() => _QrLinkListenerState();
}

class _QrLinkListenerState extends State<QrLinkListener> {
  StreamSubscription<String>? _links;

  @override
  void initState() {
    super.initState();
    _links = Native.links.where(isQrLink).listen(_open);
    Native.initialLink(where: isQrLink).then((l) {
      if (l != null) _open(l);
    });
  }

  void _open(String raw) {
    if (!mounted) return;
    // Before the accounts are read, the known servers aren't known yet.
    final app = AppScope.read(context);
    if (!app.ready) {
      void later() {
        if (!app.ready) return;
        app.removeListener(later);
        _open(raw);
      }

      app.addListener(later);
      return;
    }
    openQrLink(context, raw);
  }

  @override
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
