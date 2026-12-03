import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/account.dart';
import '../../core/auth/app_state.dart';
import '../../core/auth/org_switch.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../signin/signin_screen.dart' show signInFailureText;

/// The organization switcher (agentconnect `mobile-devices-qr-login.md` §6.3):
/// every organization of the member on each server, grouped by server when
/// there are several. A signed-in one opens as before; another is opened
/// without the browser by exchanging this device's sign-in, and where that
/// can't be done the row offers the browser sign-in.

/// What the list does, apart from the app (tests give their own).
class OrgSwitcherModel extends ChangeNotifier {
  OrgSwitcherModel({required this.load, required this.switchTo, required this.browser});

  factory OrgSwitcherModel.of(AppState app) =>
      OrgSwitcherModel(load: app.memberOrgs, switchTo: app.switchToOrg, browser: app.signInToServer);

  final Future<Map<String, List<Org>?>> Function() load;
  final Future<OrgSwitchFailure?> Function(String apiBase, Org org) switchTo;
  final Future<SignInFailure?> Function(String apiBase) browser;

  /// `GET /orgs` per server; servers that failed are in [failed].
  Map<String, List<Org>> fetched = {};
  Set<String> failed = {};
  bool loading = false;

  /// The row being opened ([OrgEntry.key]), with the browser when [busyBrowser].
  String? busy;
  bool busyBrowser = false;
  final Map<String, OrgSwitchFailure> failures = {};
  final Map<String, SignInFailure> browserFailures = {};
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    loading = true;
    _notify();
    try {
      final r = await load();
      fetched = {for (final e in r.entries) if (e.value != null) e.key: e.value!};
      failed = {for (final e in r.entries) if (e.value == null) e.key};
    } catch (_) {}
    loading = false;
    _notify();
  }

  /// Opens [e]. True when it is open now.
  Future<bool> pick(OrgEntry e) async {
    if (busy != null) return false;
    busy = e.key;
    busyBrowser = false;
    failures.remove(e.key);
    browserFailures.remove(e.key);
    _notify();
    OrgSwitchFailure? f;
    try {
      f = await switchTo(e.apiBase, e.org);
    } catch (_) {
      f = OrgSwitchFailure.failed;
    }
    busy = null;
    if (f != null) failures[e.key] = f;
    _notify();
    return f == null;
  }

  /// The browser sign-in on [e]'s server, where switching can't do without it.
  Future<bool> signInWithBrowser(OrgEntry e) async {
    if (busy != null) return false;
    busy = e.key;
    busyBrowser = true;
    browserFailures.remove(e.key);
    _notify();
    SignInFailure? f;
    try {
      f = await browser(e.apiBase);
    } catch (_) {
      f = SignInFailure.other;
    }
    busy = null;
    busyBrowser = false;
    if (f == null) failures.remove(e.key);
    if (f != null && f != SignInFailure.cancelled) browserFailures[e.key] = f;
    _notify();
    return f == null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Opens the switcher in a sheet (a dialog on the Mac).
Future<void> showOrgSwitcher(BuildContext context, {OrgSwitcherModel? model}) {
  final app = AppScope.read(context);
  return showAppSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) => AppScope(state: app, child: OrgSwitcherSheet(model: model)),
  );
}

class OrgSwitcherSheet extends StatelessWidget {
  const OrgSwitcherSheet({super.key, this.model});
  final OrgSwitcherModel? model;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text(l.organizations, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: OrgList(model: model, onOpened: () => Navigator.of(context).maybePop()),
          ),
        ),
      ]),
    );
  }
}

/// The member's organizations grouped by server. [manage] (Settings) adds
/// sign-out to each signed-in row; [onOpened] runs once a row's organization is open.
class OrgList extends StatefulWidget {
  const OrgList({super.key, this.model, this.manage = false, this.onOpened, this.onSignOut});
  final OrgSwitcherModel? model;
  final bool manage;
  final VoidCallback? onOpened;
  final Future<void> Function(Account a)? onSignOut;

  @override
  State<OrgList> createState() => _OrgListState();
}

class _OrgListState extends State<OrgList> {
  OrgSwitcherModel? _own;
  OrgSwitcherModel get _model => widget.model ?? (_own ??= OrgSwitcherModel.of(AppScope.read(context)));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _model.refresh();
    });
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  Future<void> _pick(OrgEntry e) async {
    if (e.current) return widget.onOpened?.call();
    if (await _model.pick(e) && mounted) widget.onOpened?.call();
  }

  Future<void> _browser(OrgEntry e) async {
    if (await _model.signInWithBrowser(e) && mounted) widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) {
        final m = _model;
        final groups = orgGroups(
          accounts: app.accounts,
          current: app.current,
          fetched: m.fetched,
          failed: m.failed,
          serverName: (s) => app.envForServer(s).name,
        );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final g in groups) ...[
            if (groups.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                child: Text(g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
              )
            else
              const SizedBox(height: 8),
            GroupCard(children: [
              for (final e in g.entries)
                OrgRow(
                  entry: e,
                  model: m,
                  manage: widget.manage,
                  onTap: () => _pick(e),
                  onBrowser: () => _browser(e),
                  onSignOut: widget.onSignOut,
                ),
            ]),
            if (g.loadFailed)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(l.orgListFailed(g.name), style: TextStyle(color: p.secondary, fontSize: 13)),
              ),
          ],
          if (m.loading)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Center(child: SizedBox(width: 20, height: 20, child: Spinner(strokeWidth: 2))),
            ),
        ]);
      },
    );
  }
}

/// One organization: a check mark when signed in here, a spinner while it
/// opens, and under it what went wrong (with the browser sign-in where that helps).
class OrgRow extends StatelessWidget {
  const OrgRow({
    super.key,
    required this.entry,
    required this.model,
    required this.onTap,
    required this.onBrowser,
    this.manage = false,
    this.onSignOut,
  });
  final OrgEntry entry;
  final OrgSwitcherModel model;
  final bool manage;
  final VoidCallback onTap;
  final VoidCallback onBrowser;
  final Future<void> Function(Account a)? onSignOut;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final e = entry, a = e.account;
    final busy = model.busy == e.key;
    final failure = model.failures[e.key];
    final browserFailure = model.browserFailures[e.key];
    final sub = [if (e.current) l.current, if (a != null && a.userName.isNotEmpty) a.userName].join(' · ');
    final spinner = const SizedBox(width: 20, height: 20, child: Spinner(strokeWidth: 2));
    Widget row = ListTile(
      minTileHeight: 56,
      title: Text(e.org.name,
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: busy && !model.busyBrowser
          ? spinner
          : a == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.check, color: e.current ? p.accent : p.secondary, semanticLabel: l.orgSignedIn),
                  if (manage && onSignOut != null)
                    IconButton(
                      tooltip: l.signOut,
                      icon: Icon(AppIcons.logout, color: p.secondary),
                      onPressed: () => onSignOut!(a),
                    ),
                ]),
      onTap: model.busy != null ? null : onTap,
    );
    if (manage && a != null && onSignOut != null) {
      row = Dismissible(
        key: ValueKey(a.id),
        direction: DismissDirection.endToStart,
        confirmDismiss: (_) async {
          await onSignOut!(a);
          return false;
        },
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          color: p.error,
          child: Icon(AppIcons.deleteOutline, color: Colors.white),
        ),
        child: row,
      );
    }
    final message = switch (failure) {
      OrgSwitchFailure.sso => l.orgSwitchSso(e.org.name),
      OrgSwitchFailure.rateLimited => l.orgSwitchRateLimited,
      OrgSwitchFailure.network => l.errNetwork,
      OrgSwitchFailure.failed => l.orgSwitchFailed(e.org.name),
      OrgSwitchFailure.browser || null => null,
    };
    final offerBrowser = failure == OrgSwitchFailure.sso ||
        failure == OrgSwitchFailure.browser ||
        failure == OrgSwitchFailure.rateLimited;
    final browserError = browserFailure == null ? null : signInFailureText(l, browserFailure);
    if (message == null && !offerBrowser) return row;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row,
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (message != null)
            Semantics(liveRegion: true, child: Text(message, style: TextStyle(color: p.secondary, fontSize: 14))),
          if (offerBrowser) ...[
            if (message != null) const SizedBox(height: 8),
            OutlinedButton(
              onPressed: model.busy != null ? null : onBrowser,
              child: busy && model.busyBrowser
                  ? Semantics(label: l.signingIn, child: spinner)
                  : Text(failure == OrgSwitchFailure.browser ? l.orgSwitchBrowser(e.org.name) : l.signInWithBrowser,
                      textAlign: TextAlign.center),
            ),
          ],
          if (browserError != null) ...[
            const SizedBox(height: 8),
            Text(browserError, style: TextStyle(color: p.error, fontSize: 14)),
          ],
        ]),
      ),
    ]);
  }
}
