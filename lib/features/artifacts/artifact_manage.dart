import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/artifact_shares.dart';
import '../../core/api/artifacts.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';

/// What an artifact may offer the open account: the CP's `permissions` on it, and write access for any change.
/// A meeting's notes offer none of it.
({bool share, bool rename, bool audience, bool audienceFixed, bool delete}) artifactRowActions(AppState app, Artifact a) {
  if (a.meetingId != null) return (share: false, rename: false, audience: false, audienceFixed: false, delete: false);
  final r = ArtifactRights.of(a, userId: app.current?.userId);
  final w = app.canWrite;
  final fixed = a.visibility == 'external' || a.visibility == 'editors';
  // On the sharing model the share panel replaces the private / organization switch (artifacts.md §6.4).
  final roles = a.sharing != null;
  return (
    share: w || roles,
    rename: w && r.rename,
    audience: w && r.changeAudience && !roles,
    // The rename right is the audience right minus the audience's kind, so a renamer of a fixed artifact is told why.
    audienceFixed: w && !r.changeAudience && r.rename && fixed && !roles,
    delete: w && r.delete,
  );
}

/// "Fork of <title>" for a fork, or "Fork of an artifact" when the caller can't view the source (web's line).
String artifactForkOf(AppLocalizations l, Artifact a) {
  final t = a.forkedFromTitle;
  return t == null || t.isEmpty ? l.artifactForkOfHidden : l.artifactForkOf(t);
}

/// The owner actions of the Artifacts page's row menu and the viewer's More menu, as [artifactRowActions] allows.
List<MenuAction<String>> artifactManageMenuActions(AppLocalizations l, AppState app, Artifact a) {
  final can = artifactRowActions(app, a);
  return [
    if (can.rename) MenuAction('rename', AppIcons.driveFileRenameOutline, l.artifactRename),
    if (can.audience) MenuAction('audience', AppIcons.groupOutlined, l.artifactChangeAudience),
    if (can.delete) MenuAction('delete', AppIcons.deleteOutline, l.artifactDelete),
  ];
}

/// Runs a picked [artifactManageMenuActions] entry; true once the artifact was changed or deleted.
Future<bool> runArtifactManageAction(BuildContext context, String pick, Artifact a) => switch (pick) {
      'rename' => renameArtifact(context, a),
      'audience' => changeArtifactAudience(context, a),
      'delete' => deleteArtifactAfterConfirm(context, a),
      _ => Future.value(false),
    };

String _refusal(AppLocalizations l, Object e) {
  if (e is ApiException) {
    if (e.organizationViewer) return l.artifactOrgViewer;
    if (e.readOnlyGrant) return l.readOnlyGrant;
    if (e.code == 'ARTIFACT_AUDIENCE_FIXED') return l.artifactAudienceFixed;
    if (e.code == 'ARTIFACT_CHANGED') return l.artifactChanged;
    if (e.status == 403) return l.shareForbidden;
    if (e.status == 404) return l.artifactGone;
  }
  return l.shareFailed;
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

/// Asks for a new title and saves it; lists and viewers follow through [ArtifactCache.changed].
Future<bool> renameArtifact(BuildContext context, Artifact a) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final title = await textPromptDialog(
    context,
    title: l.artifactRenameTitle,
    initial: a.title,
    label: l.artifactRenameLabel,
    cancel: l.cancel,
    confirm: l.artifactRenameSave,
  );
  if (title == null || !context.mounted) return false;
  try {
    ArtifactCache.changed(a.id, await app.client.updateArtifact(app.current!.orgId, a.id, title: title));
    return true;
  } catch (e) {
    if (context.mounted) _say(context, _refusal(l, e));
    return false;
  }
}

/// Moves the artifact between private and the organization; share links stay on.
Future<bool> changeArtifactAudience(BuildContext context, Artifact a) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final org = app.current!.orgName;
  final current = a.visibility == 'org' ? 'org' : 'private';
  final pick = await showActionMenu<String>(
    context,
    cancel: l.cancel,
    note: l.artifactAudienceSharesKept,
    actions: [
      MenuAction('private', current == 'private' ? AppIcons.check : AppIcons.lockOutline, l.artifactAudiencePrivateChoice),
      MenuAction('org', current == 'org' ? AppIcons.check : AppIcons.groupOutlined, l.shareAudienceOrg(org)),
    ],
  );
  if (pick == null || pick == current || !context.mounted) return false;
  try {
    ArtifactCache.changed(a.id, await app.client.updateArtifact(app.current!.orgId, a.id, audience: pick));
    return true;
  } catch (e) {
    if (context.mounted) _say(context, _refusal(l, e));
    return false;
  }
}

/// Deletes the artifact after a destructive confirmation; one already gone counts as deleted.
Future<bool> deleteArtifactAfterConfirm(BuildContext context, Artifact a) async {
  final l = AppLocalizations.of(context);
  final app = AppScope.read(context);
  final ok = await confirmDialog(
    context,
    title: l.artifactDeleteTitle(a.title.isEmpty ? l.untitled : a.title),
    body: l.artifactDeleteBody,
    cancel: l.cancel,
    confirm: l.artifactDelete,
    destructive: true,
  );
  if (ok != true || !context.mounted) return false;
  try {
    await app.client.deleteArtifact(app.current!.orgId, a.id);
  } on ApiException catch (e) {
    if (e.status != 404) {
      if (context.mounted) _say(context, _refusal(l, e));
      return false;
    }
  } catch (e) {
    if (context.mounted) _say(context, _refusal(l, e));
    return false;
  }
  Haptics.medium();
  ArtifactCache.changed(a.id, null);
  return true;
}
