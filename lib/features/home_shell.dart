import 'package:flutter/foundation.dart' show kDebugMode;
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/auth/native.dart';
import '../core/auth/app_state.dart';
import '../core/auth/qr_link.dart';
import '../core/share_links.dart';
import 'agents/agents_screen.dart';
import 'artifacts/artifact_open.dart';
import 'artifacts/artifacts_page.dart';
import 'artifacts/shared_artifact_viewer.dart';
import 'nav.dart';
import 'home/home_screen.dart';
import 'sessions/open_link.dart';
import 'sessions/sessions_screen.dart';
import '../ui/platform.dart';
import '../ui/tab_bar.dart';

/// Home · Agents · Sessions · Artifacts.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _artifactsTab = 3;
  int _tab = 0;
  bool _openedArtifacts = false;
  StreamSubscription<String>? _links;
  StreamSubscription<OpenTarget>? _opens;

  /// A console link (universal link / App Link): a session, an artifact or a share link.
  void _onLink(String raw) {
    if (!mounted || isFolderShareAddress(raw)) return;
    final app = AppScope.read(context);
    final link = parseConsoleLink(raw, app.currentEnv);
    if (link != null) {
      openConsoleLink(context, link);
      return;
    }
    final artifact = parseArtifactLink(raw, app.currentEnv, hosts: knownConsoleHosts(app));
    if (artifact != null) {
      openArtifactLink(context, artifact);
      return;
    }
    final share = parseShareLink(raw, app.currentEnv, hosts: shareLinkHosts(app));
    if (share != null) openShareLink(context, share);
  }

  /// A tapped notification: open that conversation (or agent, or request). A server push
  /// names its organization: that account becomes the open one first.
  Future<void> _onOpen(OpenTarget t) async {
    if (!mounted) return;
    final org = t.orgId;
    if (org != null && !await AppScope.read(context).showOrg(org)) return;
    if (!mounted) return;
    final data = AppScope.read(context).orgData;
    switch (t.kind) {
      case 'conversation':
        for (final c in [...?data?.myChats, ...?data?.recent]) {
          if (c.sessions.any((s) => s.sessionId == t.id)) return openConversation(context, c);
        }
        // Not in the lists held here: read it by its id.
        openConsoleLink(context, ConsoleLink(slug: '-', sessionId: t.id));
      case 'agent':
        final a = data?.agent(t.id);
        a == null ? _go(1) : openAgent(context, a);
      case 'capabilityRequest':
        openCapabilityRequest(context, t.id);
      default:
        _go(0);
    }
  }

  @override
  void dispose() {
    _links?.cancel();
    _opens?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _links = Native.links.listen(_onLink);
    Native.initialLink(where: (l) => !isQrLink(l) && !isFolderShareAddress(l)).then((l) {
      if (l != null) _onLink(l);
    });
    _opens = Native.opens.listen(_onOpen);
    Native.initialOpen().then((t) {
      if (t != null) _onOpen(t);
    });
    // Debug builds only: start on a tab (launch argument `-acDebugTab 2`)
    // for simulator screenshots.
    if (kDebugMode) {
      Native.debugTab().then((t) {
        if (mounted && t != null && t >= 0 && t <= _artifactsTab) _selectTab(t);
      });
    }
  }

  void _go(int i) {
    if (i != _tab) Haptics.selection();
    _selectTab(i);
  }

  void _selectTab(int i) {
    setState(() {
      _tab = i;
      if (i == _artifactsTab) _openedArtifacts = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final approvals = app.approvals;
    final account = app.current?.id;
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        // Keyed by account so each organization starts fresh.
        HomeScreen(key: ValueKey('h$account'), onTab: _go),
        AgentsScreen(key: ValueKey('a$account')),
        SessionsScreen(key: ValueKey('s$account')),
        _openedArtifacts ? ArtifactsPage(key: ValueKey('r$account'), root: true) : const SizedBox.shrink(),
      ]),
      bottomNavigationBar: ListenableBuilder(
        listenable: Listenable.merge([approvals, app.orgData, app.reads]),
        builder: (context, _) => AppTabBar(
            index: _tab,
            onSelected: _go,
            pendingApprovals: approvals?.pendingCount ?? 0,
            unreadChats: app.orgData?.unreadMyChats ?? 0),
      ),
    );
  }
}
