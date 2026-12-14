import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/share_links.dart';
import '../../ui/platform.dart';
import '../../core/api/artifacts.dart';
import '../agents/agent_detail_screen.dart';
import '../artifacts/artifact_viewer.dart';
import '../chat/new_chat_screen.dart';
import '../sessions/open_link.dart';
import '../sessions/session_screen.dart';
import 'session_panel.dart';

/// What the detail side of a split shows: one page, with a navigator of its
/// own for what that page pushes (a thread, a file).
class DetailPage {
  DetailPage(this.page, {this.sessionIds = const {}, this.agentId, this.artifactId, this.newChat = false});
  final Widget page;

  /// A chat started here, which has no session yet.
  final bool newChat;

  /// The sessions of the conversation shown, to mark its row in the list.
  final Set<String> sessionIds;

  /// The agent shown, to mark its row in the list.
  final String? agentId;

  /// The artifact shown beside the Artifacts list, to mark its row.
  final String? artifactId;
  final navKey = GlobalKey<NavigatorState>();
}

/// Where the Mac shell is: the sidebar destination and what each detail side
/// shows. The phone pushes a screen over the list; here the same calls
/// (`openConversation`, `openAgent`, `openNewChat` in nav.dart) put an agent
/// beside the Agents list, and a conversation in place of the Sessions list,
/// which moves into the side panel beside it (as the web console does).
class DesktopNav extends ChangeNotifier {
  /// The shell on screen, when there is one (the Mac, signed in).
  static DesktopNav? current;

  /// The shell's own context: for dialogs opened from the menu bar.
  BuildContext? context;

  /// Destinations by index (⌘1–⌘4 for the first four); Artifacts shows between Sessions and Infra in the sidebar.
  static const home = 0, agents = 1, sessions = 2, infra = 3, artifacts = 4;

  int get tab => _tab;
  int _tab = home;

  DetailPage? get sessionsDetail => _sessionsDetail;
  DetailPage? _sessionsDetail;
  DetailPage? get agentsDetail => _agentsDetail;
  DetailPage? _agentsDetail;
  DetailPage? get artifactsDetail => _artifactsDetail;
  DetailPage? _artifactsDetail;

  /// One navigator per destination (for a split: its list side).
  List<GlobalKey<NavigatorState>> get rootKeys => _rootKeys;
  List<GlobalKey<NavigatorState>> _rootKeys = _keys();
  static List<GlobalKey<NavigatorState>> _keys() => List.generate(5, (_) => GlobalKey<NavigatorState>());

  /// The side panel beside a conversation (Sessions).
  final panel = SessionPanel();

  /// Shows a destination. Choosing the one already shown goes back to its
  /// first screen, as clicking a sidebar item does on the Mac; for Sessions
  /// with a conversation open, back to the whole list.
  void go(int i) {
    if (i < 0 || i > artifacts) return;
    if (i == _tab) {
      if (i == sessions && _sessionsDetail != null) return closeConversation();
      _rootKeys[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    _tab = i;
    notifyListeners();
  }

  void showConversation(Conversation c,
          {int? focusSeq, String? fillRequestId, String? threadRoot, String? firstMessage}) =>
      _showSession(
        SessionScreen(
            conversation: c,
            focusSeq: focusSeq,
            fillRequestId: fillRequestId,
            threadRoot: threadRoot,
            firstMessage: firstMessage),
        sessionIds: {for (final s in c.sessions) s.sessionId},
      );

  void showNewChat(Agent a,
          {String? firstMessage, String? draft, String? conversationId, List<Agent> roster = const []}) =>
      _showSession(
          NewChatScreen(
              agent: a, firstMessage: firstMessage, draft: draft, conversationId: conversationId, roster: roster),
          newChat: true);

  /// A console session link: loads the session, then shows it.
  void showLink(ConsoleLink link, {bool reuseOpen = false}) {
    final current = _sessionsDetail;
    if (reuseOpen && current != null && current.sessionIds.contains(link.sessionId)) {
      // Return to the mounted composer, including its unsent text.
      current.navKey.currentState?.popUntil((route) => route.isFirst);
      if (_tab != sessions) go(sessions);
      return;
    }
    _showSession(linkedSession(link), sessionIds: {link.sessionId});
  }

  void _showSession(Widget page, {Set<String> sessionIds = const {}, bool newChat = false}) {
    final d = _sessionsDetail = DetailPage(page, sessionIds: sessionIds, newChat: newChat);
    panel.attach(d.navKey);
    _tab = sessions;
    notifyListeners();
  }

  /// Sessions as the whole list again, no conversation beside it.
  void closeConversation() {
    if (_sessionsDetail == null) return;
    _sessionsDetail = null;
    panel.attach(null);
    notifyListeners();
  }

  void showAgent(Agent a) {
    _agentsDetail = DetailPage(AgentDetailScreen(agent: a), agentId: a.id);
    _tab = agents;
    notifyListeners();
  }

  bool showsConversation(Conversation c) {
    final ids = _sessionsDetail?.sessionIds;
    return ids != null && c.sessions.any((s) => ids.contains(s.sessionId));
  }

  bool showsAgent(Agent a) => _agentsDetail?.agentId == a.id;

  /// An artifact beside the Artifacts list (the viewer opens on its latest revision).
  void showArtifact(Artifact a) {
    _artifactsDetail = DetailPage(ArtifactViewer(artifactId: a.id, title: a.title), artifactId: a.id);
    _tab = artifacts;
    notifyListeners();
  }

  /// The Artifacts list alone again (its artifact was deleted).
  void closeArtifact(String artifactId) {
    if (_artifactsDetail?.artifactId != artifactId) return;
    _artifactsDetail = null;
    notifyListeners();
  }

  /// The sessions being read: the conversation shown, while Sessions is the
  /// destination on screen.
  Set<String> get reading => _tab == sessions ? (_sessionsDetail?.sessionIds ?? const {}) : const {};

  /// A new chat is shown beside the list, while Sessions is the destination on screen.
  bool get readingNewChat => _tab == sessions && (_sessionsDetail?.newChat ?? false);

  /// Back (⌘[): pops what the shown destination last pushed (for a
  /// conversation: its column, then the side panel's tab), then from a
  /// conversation back to the whole list.
  void back() {
    final detail = switch (_tab) {
      agents => _agentsDetail,
      sessions => _sessionsDetail,
      artifacts => _artifactsDetail,
      _ => null,
    };
    final nav = detail?.navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }
    if (_tab == sessions && _sessionsDetail != null) {
      if (!(panel.shown && panel.back())) closeConversation();
      return;
    }
    _rootKeys[_tab].currentState?.maybePop();
  }

  /// Another organization: start over.
  void reset() {
    _rootKeys = _keys();
    _sessionsDetail = null;
    _agentsDetail = null;
    _artifactsDetail = null;
    panel.attach(null);
    notifyListeners();
  }

  @override
  void dispose() {
    panel.dispose();
    super.dispose();
  }
}

/// The shell to route through on the Mac; null on phones (and while signed out).
DesktopNav? get desktopNav => isMacOS ? DesktopNav.current : null;
