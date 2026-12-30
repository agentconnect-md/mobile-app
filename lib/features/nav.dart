import 'package:flutter/material.dart';

import '../core/api/models.dart';
import '../core/auth/app_state.dart';
import '../core/coordinator.dart';
import 'agents/agent_detail_screen.dart';
import 'approvals/approvals_screen.dart';
import 'chat/capability_request_screen.dart';
import 'chat/new_chat_screen.dart';
import 'desktop/desktop_nav.dart';
import 'desktop/desktop_pane.dart';
import 'desktop/session_panel.dart';
import '../core/share_links.dart';
import 'sessions/open_link.dart';
import 'sessions/session_screen.dart';
import 'settings/settings_screen.dart';

/// Pushes [page] with the app state above it (routes are siblings of the shell).
Future<T?> push<T>(BuildContext context, Widget page) {
  final app = AppScope.read(context);
  // The Mac: a page pushed from a dialog (a file from the workspace) would go
  // on the window's own navigator and cover everything, sidebar included. It
  // opens as a panel over the dialog instead.
  if (desktopNav != null && Navigator.of(context) == Navigator.of(context, rootNavigator: true)) {
    return showDesktopPanel<T>(context, page: AppScope(state: app, child: page), wide: true);
  }
  return Navigator.of(context).push<T>(
      MaterialPageRoute(builder: (_) => AppScope(state: app, child: page)));
}

/// A file in the Mac's side panel opens in the conversation's column beside
/// it, as the web console's viewer does.
bool opensFileBeside(BuildContext context) =>
    SessionPanelScope.isInPanel(context) && SessionPanelScope.maybeOf(context)?.main?.currentState != null;

/// Opens a workspace file: beside the side panel when [context] is in it
/// (the Mac), else pushed over the page.
void openWorkspaceFile(BuildContext context, Widget page) {
  if (opensFileBeside(context) && SessionPanelScope.maybeOf(context)!.showBeside(page, AppScope.read(context))) return;
  push<void>(context, page);
}

/// A session by its id as a page of its own (a task's, from its thread):
/// in place of the conversation on the Mac, pushed on a phone.
Future<void> openSessionPage(BuildContext context, String sessionId, {bool reuseOpen = false}) =>
    openConsoleLink(context, ConsoleLink(slug: '-', sessionId: sessionId), reuseOpen: reuseOpen);

/// On the Mac the conversation shows beside the Sessions list; a phone pushes it.
void openConversation(BuildContext context, Conversation c) {
  final desktop = desktopNav;
  if (desktop != null) return desktop.showConversation(c);
  push(context, SessionScreen(conversation: c));
}

void openSession(BuildContext context, SessionRow s) => openConversation(
    context, Conversation(key: s.sessionId, platform: s.platform, sessions: [s]));

void openAgent(BuildContext context, Agent a) {
  final desktop = desktopNav;
  if (desktop != null) return desktop.showAgent(a);
  push(context, AgentDetailScreen(agent: a));
}

/// Chat with [a], as the web console opens an agent: the member's
/// coordinator conversation when the agent runs one (its session once it has
/// one), else a fresh chat.
Future<void> openNewChat(BuildContext context, Agent a, {String? firstMessage}) async {
  final app = AppScope.read(context);
  final org = app.current?.orgId;
  final target = org == null
      ? const PlainChat()
      : await resolveChatTarget(app.client, org, a, app.orgData?.machines);
  if (!context.mounted) return;
  String? conversationId;
  switch (target) {
    case CoordinatorSession(:final sessionId, conversationId: final conv):
      try {
        final (row, _) = await app.client.session(org!, sessionId);
        if (!context.mounted) return;
        final c = Conversation(key: row.sessionId, platform: row.platform, sessions: [row]);
        final desktop = desktopNav;
        if (desktop != null) return desktop.showConversation(c, firstMessage: firstMessage);
        push(context, SessionScreen(conversation: c, firstMessage: firstMessage));
        return;
      } catch (_) {
        // The session can't be read here: chat in its conversation instead.
        if (!context.mounted) return;
        conversationId = conv;
      }
    case CoordinatorConversation(conversationId: final conv):
      conversationId = conv;
    case PlainChat():
      break;
  }
  final desktop = desktopNav;
  if (desktop != null) {
    return desktop.showNewChat(a, firstMessage: firstMessage, conversationId: conversationId);
  }
  push(context, NewChatScreen(agent: a, firstMessage: firstMessage, conversationId: conversationId));
}

/// A coordinator's conversation after `/new`: a fresh page, whose next message begins the new session.
void openRotatedConversation(BuildContext context, Agent a, String conversationId) {
  final desktop = desktopNav;
  if (desktop != null) return desktop.showNewChat(a, conversationId: conversationId);
  push(context, NewChatScreen(agent: a, conversationId: conversationId));
}

/// A new conversation with several agents ([roster], primary first), never through the coordinator; one agent is [openNewChat].
void openNewRoom(BuildContext context, List<Agent> roster, {String? firstMessage}) {
  if (roster.length < 2) {
    if (roster.isNotEmpty) openNewChat(context, roster.first, firstMessage: firstMessage);
    return;
  }
  final desktop = desktopNav;
  if (desktop != null) return desktop.showNewChat(roster.first, roster: roster, firstMessage: firstMessage);
  push(context, NewChatScreen(agent: roster.first, roster: roster, firstMessage: firstMessage));
}

/// A new web chat with [a] whose message box holds [draft], not sent: never the member's coordinator conversation
/// (an artifact's Open session can start one, and Fork always does, artifacts.md §11.7).
void openNewWebChat(BuildContext context, Agent a, {required String draft}) {
  final desktop = desktopNav;
  if (desktop != null) return desktop.showNewChat(a, draft: draft);
  push(context, NewChatScreen(agent: a, draft: draft));
}

void openApprovals(BuildContext context) => push(context, const ApprovalsScreen());

/// A capability request by its id (a `request` push), of the open account.
void openCapabilityRequest(BuildContext context, String requestId) =>
    push(context, CapabilityRequestScreen(requestId: requestId));

/// On the Mac, Settings is a panel over the window (⌘,); a phone pushes it.
void openSettings(BuildContext context) {
  if (desktopNav != null) {
    showDesktopPanel(context, id: 'settings', page: const SettingsScreen());
    return;
  }
  push(context, const SettingsScreen());
}
