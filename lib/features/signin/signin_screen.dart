import 'package:flutter/material.dart';

import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/widgets.dart';
import '../auth/qr_sign_in.dart';
import '../developer/developer_menu.dart';

/// Sign in, or add an organization (pushed from Settings when [asRoute]).
/// The package's own server (xcconfig) is the default; the line under the
/// button names the server and opens the choice of another (every package:
/// one Android app serves Test and Production).
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, this.asRoute = false});
  final bool asRoute;
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _signIn() async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final f = await app.signIn();
    if (!mounted) return;
    if (f == null) {
      if (widget.asRoute) nav.pop();
      return;
    }
    setState(() {
      _busy = false;
      _error = signInFailureText(l, f);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final app = AppScope.of(context);
    final p = context.pal;
    return Scaffold(
      appBar: widget.asRoute ? AppBar(title: Text(l.addOrganization)) : null,
      body: SafeArea(
        child: _frame(ListView(
          // The Mac: a narrow column in the middle of the window, as tall as its content.
          shrinkWrap: isMacOS,
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            if (!widget.asRoute) ...[
              if (isMacOS) const Align(alignment: Alignment.centerLeft, child: BrandMark(size: 40)),
              const SizedBox(height: 24),
              Text(
                l.signInTitle,
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              l.signInIntro,
              style: TextStyle(fontSize: 16, color: p.secondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: p.error, fontSize: 15),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: _busy
                  ? Semantics(
                      label: l.signingIn,
                      child: const SizedBox(
                        width: 18,
                        height: 18,
                        child: Spinner(strokeWidth: 2, onAccent: true),
                      ),
                    )
                  : Text(l.signInWithBrowser),
            ),
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: _busy ? null : () => showDeveloperMenu(context, offerSignIn: false, fromSignIn: true),
              child: Text(
                '${l.devSignInServer(app.env.name)} · ${app.env.apiHost}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mono(context, color: p.secondary),
              ),
            ),
            // The server of a QR sign-in comes from the code (design §8.2); the Mac has no scanner.
            if (qrScanAvailable) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => openQrScanner(context),
                icon: Icon(AppIcons.qrCodeScanner),
                label: Text(l.signInWithQr),
              ),
            ],
          ],
        )),
      ),
    );
  }

  /// A phone fills the screen from the top. The Mac centers a narrow column.
  Widget _frame(Widget list) => isMacOS
      ? Align(
          alignment: widget.asRoute ? Alignment.topCenter : const Alignment(0, -0.25),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: list),
        )
      : list;
}

/// User-facing text for a failed sign-in; null when the user cancelled.
String? signInFailureText(AppLocalizations l, SignInFailure f) => switch (f) {
  SignInFailure.network => l.errNetwork,
  SignInFailure.cancelled => null,
  SignInFailure.noOrg => l.errNoOrg,
  SignInFailure.other => l.errSignIn,
};
