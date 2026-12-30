import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Whether the open account's console is known, so its agent pages can be linked.
bool hasAgentConsole(AppState app) => consoleUri(app, '-', 'agents') != null;

/// Opens the agent in the web console: its Edit dialog, or the page's [tab]. A console that does not know the
/// parameter shows the agent's page. No sign-in is passed along: the console asks when the browser has none.
Future<void> openAgentConsole(BuildContext context, String agentId, {String? tab}) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final uri = consoleUri(app, await currentOrgSlug(app), 'agents/$agentId',
      query: tab == null ? const {'edit': 'placement'} : {'tab': tab});
  if (uri == null) return;
  if (await openConsolePage(uri) || !context.mounted) return;
  await noticeDialog(context, title: l.agentConsoleFailed, body: l.agentConsoleFailedBody, close: l.computerClose);
}

/// Opens a console page in the browser that holds the sign-in the app's own sign-in page left there: a Custom Tab on
/// Android, Safari on iPhone (the in-app Safari view has cookies of its own), the default browser on the Mac.
Future<bool> openConsolePage(Uri uri) async {
  try {
    // Asked first: without Custom Tabs the plugin would fall back to a web view inside the app.
    final tab = isAndroid && await supportsLaunchMode(LaunchMode.inAppBrowserView);
    return await launchUrl(uri, mode: tab ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// The way to everything about an agent the app does not edit.
class AgentConsoleCard extends StatelessWidget {
  const AgentConsoleCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Semantics(
      link: true,
      child: AppCard(
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.agentConsoleTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(l.agentConsoleBody, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 12),
          Icon(AppIcons.openInNew, size: 18, color: p.tertiary),
        ]),
      ),
    );
  }
}
