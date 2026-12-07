import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/artifacts/cellular.dart';
import '../../core/artifacts/revision_cache.dart';
import '../../core/auth/account.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../core/auth/native.dart';
import '../developer/developer_menu.dart';
import '../files/file_kind.dart' show formatBytes;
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
          const NotificationStatus(),
          const SizedBox(height: 8),
          const NotificationKinds(),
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
          const SavedArtifactsRow(),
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

/// Settings > Notifications: whether the system allows this app's
/// notifications, and the way to change that. There is no switch of the
/// app's own (owner decision 2026-12-04): they are on unless turned off in
/// the system settings. While the system was never asked (the prompt comes
/// after the first sign-in), the second row asks.
class NotificationStatus extends StatelessWidget {
  const NotificationStatus({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final app = AppScope.of(context);
    final p = context.pal;
    final status = app.notificationStatus;
    final unasked = status == 'undetermined';
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          // Plain rows, not ListTiles: AppCard sizes itself by intrinsic
          // height, which a ListTile underestimates once its text wraps.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(app.notificationsAllowed ? AppIcons.notificationsNoneOutlined : AppIcons.notificationsOffOutlined,
                    color: p.secondary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.notificationsAllowed
                            ? l.notificationsOn
                            : unasked
                                ? l.notificationsNotAllowedYet
                                : l.notificationsOff,
                        style: const TextStyle(fontSize: 16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        app.notificationsAllowed
                            ? l.notificationsOnHint
                            : unasked
                                ? l.notificationsUnaskedHint
                                : l.notificationsOffHint,
                        style: TextStyle(color: p.secondary, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: p.hairline),
          InkWell(
            onTap: unasked ? () => _allow(context) : openNotificationSettings,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        unasked ? l.notificationsAllow : (isMacOS ? l.macOpenSystemSettings : l.openSettings),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                    if (!unasked) Icon(AppIcons.openInNew, size: 18),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The system's prompt. macOS can refuse without showing it (the window
  /// not in front, or a build it can't identify): then says so.
  Future<void> _allow(BuildContext context) async {
    final app = AppScope.read(context);
    if (await app.requestNotifications() != 'undetermined' || !isMacOS || !context.mounted) return;
    final l = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.macAlertsUnsignedTitle),
        content: Text(l.macAlertsUnsignedBody),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(l.close))],
      ),
    );
  }
}

/// Settings > Notifications: the kinds wanted on this device (every account); "Every approval" and "Requests" only where server push is.
class NotificationKinds extends StatelessWidget {
  const NotificationKinds({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final app = AppScope.of(context);
    final e = app.pushEvents;
    return GroupCard(children: [
      _KindSwitch(
        title: l.notifyReplies,
        hint: l.notifyRepliesHint,
        value: e.replies,
        onChanged: (v) => app.setPushEvents(e.copyWith(replies: v)),
      ),
      _KindSwitch(
        title: l.notifyApprovals,
        hint: l.notifyApprovalsHint,
        value: e.approvals,
        onChanged: (v) => app.setPushEvents(e.copyWith(approvals: v)),
      ),
      if (app.pushSupported)
        _KindSwitch(
          title: l.notifyAllApprovals,
          hint: l.notifyAllApprovalsHint,
          value: e.approvals && e.allApprovals,
          onChanged: e.approvals ? (v) => app.setPushEvents(e.copyWith(allApprovals: v)) : null,
        ),
      if (app.pushSupported)
        _KindSwitch(
          title: l.notifyRequests,
          hint: l.notifyRequestsHint,
          value: e.requests,
          onChanged: (v) => app.setPushEvents(e.copyWith(requests: v)),
        ),
    ]);
  }
}

/// A switch row with a one-line hint, tappable as a whole; greyed out without [onChanged]. Not a ListTile: it mis-sizes wrapped.
class _KindSwitch extends StatelessWidget {
  const _KindSwitch({required this.title, required this.hint, required this.value, required this.onChanged});
  final String title, hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onChanged != null;
    return MergeSemantics(
      child: InkWell(
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 16, color: enabled ? null : p.tertiary)),
                const SizedBox(height: 2),
                Text(hint, style: TextStyle(color: enabled ? p.secondary : p.tertiary, fontSize: 13)),
              ]),
            ),
            const SizedBox(width: 8),
            Switch.adaptive(value: value, onChanged: onChanged),
          ]),
        ),
      ),
    );
  }
}

/// The system's notification settings for this app (on the Mac, System
/// Settings > Notifications). Coming back to the app reads the permission again.
Future<void> openNotificationSettings() async {
  if (!isMacOS) return Native.openNotificationSettings();
  await launchUrl(Uri.parse('x-apple.systempreferences:com.apple.Notifications-Settings.extension'));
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

/// How much the saved artifact revisions take, with Clear; nothing where the app has no cache.
class SavedArtifactsRow extends StatefulWidget {
  const SavedArtifactsRow({super.key});
  @override
  State<SavedArtifactsRow> createState() => _SavedArtifactsRowState();
}

class _SavedArtifactsRowState extends State<SavedArtifactsRow> {
  ArtifactRevisionCache? _cache;
  int? _bytes;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ArtifactRevisionCache.instance();
    final bytes = await c?.size();
    if (mounted) {
      setState(() {
        _cache = c;
        _bytes = bytes;
      });
    }
  }

  Future<void> _clear() async {
    setState(() => _clearing = true);
    try {
      await _cache?.clear();
    } catch (_) {}
    _clearing = false;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final bytes = _bytes;
    if (_cache == null || bytes == null) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      AppCard(
        padding: EdgeInsets.zero,
        child: ListTile(
          title: Text(l.settingsSavedArtifacts),
          subtitle: Text(formatBytes(bytes), style: TextStyle(color: p.secondary)),
          trailing: TextButton(
            onPressed: bytes == 0 || _clearing ? null : _clear,
            child: Text(l.settingsSavedArtifactsClear),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(l.settingsSavedArtifactsFooter(formatBytes(artifactCacheCapBytes)),
            style: TextStyle(color: p.secondary, fontSize: 13)),
      ),
    ]);
  }
}
