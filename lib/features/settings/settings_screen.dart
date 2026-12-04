import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/artifacts/cellular.dart';
import '../../core/auth/account.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../core/auth/native.dart';
import '../desktop/desktop_shell.dart' show setDesktopAlerts;
import '../developer/developer_menu.dart';
import '../signin/signin_screen.dart';
import 'org_switcher.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _confirmRemove(BuildContext context, Account a) async {
    final l = AppLocalizations.of(context);
    final app = AppScope.read(context);
    final ok = await confirmDialog(
      context,
      title: l.signOutTitle(a.orgName),
      body: l.signOutBody,
      cancel: l.cancel,
      confirm: l.signOut,
      destructive: true,
    );
    if (ok == true) await app.signOut(a);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final app = AppScope.of(context);
    final p = context.pal;
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          SectionLabel(l.organizations),
          if (!app.canWrite)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(leftBar: p.error, child: Text(l.readOnlyGrant)),
            ),
          OrgList(manage: true, onSignOut: (a) => _confirmRemove(context, a)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const SignInScreen(asRoute: true),
              ),
            ),
            icon: Icon(AppIcons.add),
            label: Text(l.addOrganization),
          ),
          SectionLabel(l.notifications),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              // Asks the system for permission when this is first turned on.
              title: Text(l.macAlerts),
              value: app.alerts,
              onChanged: (v) => setAlerts(context, v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              isMacOS
                  ? l.macAlertsFooter
                  : app.pushSupported
                      ? (isAndroid ? l.alertsPushFooter : l.alertsIosPushFooter)
                      // Android without a push client: checks in the background instead.
                      : (isAndroid ? l.alertsPollFooter : l.alertsFooter),
              style: TextStyle(color: p.secondary, fontSize: 13),
            ),
          ),
          // Android: organizations whose server can't push here are checked in the background.
          if (app.pushSupported && app.polledAccounts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                l.alertsPollNote([
                  for (final a in app.accounts)
                    if (app.polledAccounts.contains(a.id)) a.orgName.isEmpty ? l.appName : a.orgName,
                ].join(', ')),
                style: TextStyle(color: p.secondary, fontSize: 13),
              ),
            ),
          SectionLabel(l.settingsArtifacts),
          const _CellularAskSwitch(),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(l.settingsAskOnCellularFooter, style: TextStyle(color: p.secondary, fontSize: 13)),
          ),
          // Packages for testers only (xcconfig `AC_DEBUG_MENU`).
          if (app.debugMenu) ...[
            SectionLabel(l.developer),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: Text(l.devServer),
                trailing: Text(app.env.name, style: TextStyle(color: p.secondary, fontSize: 15)),
                onTap: () => showDeveloperMenu(context),
              ),
            ),
          ],
          SectionLabel(l.about),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  title: Text(l.version),
                  trailing: Text('1.0.0', style: TextStyle(color: p.secondary)),
                ),
                Divider(height: 1, color: p.hairline),
                ListTile(
                  title: Text(l.privacy),
                  trailing: Icon(AppIcons.openInNew, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse('https://www.agentconnect.md/privacy/'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                Divider(height: 1, color: p.hairline),
                ListTile(
                  title: Text(l.support),
                  trailing: Icon(AppIcons.openInNew, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse('https://www.agentconnect.md/docs'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Turns notifications on or off. Turning them on asks the system for
/// permission the first time (iOS, Android 13 and later, the Mac); when the
/// system doesn't allow them, says so and offers its settings. The Mac keeps
/// its own wording (see [setDesktopAlerts]).
Future<void> setAlerts(BuildContext context, bool on) async {
  if (isMacOS) return setDesktopAlerts(context, on);
  final app = AppScope.read(context);
  if (!on) return app.setAlerts(false);
  if (await app.turnOnAlerts() || !context.mounted) return;
  final l = AppLocalizations.of(context);
  final open = await confirmDialog(
    context,
    title: l.alertsDeniedTitle,
    body: l.alertsDeniedBody,
    cancel: l.cancel,
    confirm: l.openSettings,
  );
  if (open == true) await Native.openNotificationSettings();
}

/// Whether a large artifact file asks first on cellular (on by default).
class _CellularAskSwitch extends StatefulWidget {
  const _CellularAskSwitch();
  @override
  State<_CellularAskSwitch> createState() => _CellularAskSwitchState();
}

class _CellularAskSwitchState extends State<_CellularAskSwitch> {
  @override
  void initState() {
    super.initState();
    CellularAsk.load();
  }

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: ValueListenableBuilder<bool>(
      valueListenable: CellularAsk.enabled,
      builder: (context, on, _) => SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        title: Text(AppLocalizations.of(context).settingsAskOnCellular),
        value: on,
        onChanged: CellularAsk.set,
      ),
    ),
  );
}
