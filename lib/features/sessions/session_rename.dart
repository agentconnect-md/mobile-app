import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/session_titles.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';

/// The session a conversation's page renames: its own, or of several the one the server names the conversation by
/// (a webchat's primary, else the member that started first), whichever agent is in focus.
class RenameTarget {
  const RenameTarget({required this.sessionId, this.title, this.members = const {}, this.webchatPrimary = false});
  final String sessionId;
  final String? title;

  /// Every session of the conversation, when it has several.
  final Set<String> members;
  final bool webchatPrimary;

  bool get several => members.length > 1;

  RenameTarget withTitle(String? title) =>
      RenameTarget(sessionId: sessionId, title: title, members: members, webchatPrimary: webchatPrimary);
}

/// What a page showing [sessionId] (its detail is [info]) may rename; null: nothing. [memberCount] is the list's
/// count of the conversation's sessions, null when the page was opened from elsewhere. Throws when a read failed.
Future<RenameTarget?> findRenameTarget(ApiClient client, String org,
    {required String sessionId, required SessionInfo info, int? memberCount}) async {
  // An older server has no such route.
  if (info.canRename == null) return null;
  final own = info.canRename! ? RenameTarget(sessionId: sessionId, title: info.title) : null;
  final key = info.conversationKey;
  if (memberCount == 1 || key == null) return own;
  final conv = await client.conversationByKey(org, key);
  if (conv == null || conv.sessions.length < 2 || !conv.sessions.any((s) => s.sessionId == sessionId)) return own;
  final id = conv.representativeId;
  final row = conv.sessions.where((s) => s.sessionId == id).firstOrNull;
  if (id == null || row == null) return null;
  final first = id == sessionId ? info : await client.sessionInfo(org, id);
  if (first.canRename != true) return null;
  return RenameTarget(
    sessionId: id,
    title: first.title,
    members: {for (final s in conv.sessions) s.sessionId},
    webchatPrimary: conv.sessions.first.isWebchat && first.primaryAgentId == row.agentId,
  );
}

/// The longest title the server keeps, after trimming.
const sessionTitleMax = 200;

/// Asks for a new title and saves it; every list and page follows through [SessionTitles]. The dialog stays open
/// with the reason when saving fails. Answers the saved rename, or null.
Future<SessionRename?> renameSession(BuildContext context, RenameTarget target, {required String? shown}) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final client = app.client;
  final org = app.current!.orgId;
  final titles = app.orgData?.titles;
  final approvals = app.approvals;
  SessionRename? saved;
  await savingPromptDialog(
    context,
    title: l.sessionRenameTitle,
    initial: shown ?? '',
    label: l.artifactRenameLabel,
    placeholder: l.sessionAutomaticTitle,
    note: l.sessionRenameNote,
    cancel: l.cancel,
    confirm: l.sessionRenameSave,
    maxLength: sessionTitleMax,
    tooLong: l.sessionTitleTooLong,
    onSave: (title) async {
      try {
        final answer = await client.setSessionTitle(org, target.sessionId, title);
        final r = saved = SessionRename(
          sessionId: target.sessionId,
          title: answer.title,
          manual: answer.manual,
          members: target.members,
          webchatPrimary: target.webchatPrimary,
        );
        titles?.renamed(r);
        approvals?.renamed(r.sessionId, r.title);
        return null;
      } catch (e) {
        return sessionRenameError(l, e);
      }
    },
  );
  return saved;
}

/// Why a rename failed, in the console's words.
String sessionRenameError(AppLocalizations l, Object e) => switch (e) {
      NetworkException() => l.errNetwork,
      ApiException(readOnlyGrant: true) => l.readOnlyGrant,
      ApiException(status: 403) => l.sessionRenameForbidden,
      ApiException(status: 404) => l.sessionRenameGone,
      _ => l.sessionRenameFailed,
    };
