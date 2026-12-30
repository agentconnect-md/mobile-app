import '../../l10n/app_localizations.dart';
import '../api/api_client.dart';
import '../api/artifacts.dart';
import '../webchat/chat_controller.dart' show newTurnId;

// Open session and Fork (artifacts.md §11.7, D49; mobile-artifacts.md §3).

/// Why the button is Fork: an older revision is shown, the producing agent is gone or not the person's to use, or they may not change it.
enum ArtifactForkReason { older, agentDeleted, agentUnavailable, noChange }

sealed class ArtifactEditButton {
  const ArtifactEditButton();
}

class ArtifactEditNone extends ArtifactEditButton {
  const ArtifactEditNone();
  @override
  bool operator ==(Object other) => other is ArtifactEditNone;
  @override
  int get hashCode => 0;
}

/// Why Edit has no default agent: a person uploaded the file, the producing agent was deleted, or the person may not
/// use it.
enum ArtifactPickReason { noAgent, agentDeleted, agentUnavailable }

/// Edit: reopen [sessionId] (the person's own web conversation) or, when null, a new web chat with [agentId]; with no
/// [agentId] the person picks an agent they can use, for [pick] (§11.7).
class ArtifactEditEdit extends ArtifactEditButton {
  const ArtifactEditEdit({required this.agentId, this.sessionId, this.pick});
  final String? agentId;
  final String? sessionId;
  final ArtifactPickReason? pick;
  @override
  bool operator ==(Object other) =>
      other is ArtifactEditEdit && other.agentId == agentId && other.sessionId == sessionId && other.pick == pick;
  @override
  int get hashCode => Object.hash(agentId, sessionId, pick);
  @override
  String toString() => 'Edit($agentId, $sessionId, $pick)';
}

/// Fork, with the producing agent; [agentId] null means the person picks the fork's agent.
class ArtifactEditFork extends ArtifactEditButton {
  const ArtifactEditFork({required this.reason, this.agentId});
  final ArtifactForkReason reason;
  final String? agentId;
  @override
  bool operator ==(Object other) => other is ArtifactEditFork && other.reason == reason && other.agentId == agentId;
  @override
  int get hashCode => Object.hash(reason, agentId);
  @override
  String toString() => 'Fork($reason, $agentId)';
}

ArtifactForkReason _cpReason(String? reason) => switch (reason) {
      'agent-deleted' => ArtifactForkReason.agentDeleted,
      'agent-unavailable' => ArtifactForkReason.agentUnavailable,
      _ => ArtifactForkReason.noChange,
    };

/// The button for [shown]: the CP's verdict on the latest revision, made Fork for an older one, for everyone.
///
/// [roles]: the CP decides by the sharing model (it sends `sharing`), where Fork is only ever a viewer's and Edit
/// stays Edit when the producing agent is gone (agentconnect#4757). An older CP made that Fork, with its reason.
ArtifactEditButton artifactEditButton(ArtifactEdit edit, int latestRevision, int shown, {bool roles = false}) {
  if (edit.action == 'none') return const ArtifactEditNone();
  if (shown < latestRevision) return ArtifactEditFork(reason: ArtifactForkReason.older, agentId: edit.agentId);
  if (edit.action == 'fork') {
    return ArtifactEditFork(reason: roles ? ArtifactForkReason.noChange : _cpReason(edit.reason), agentId: edit.agentId);
  }
  // An editor whose producing agent is gone or not theirs still edits, with an agent they pick.
  final agentId = edit.agentId;
  final sessionId = edit.sessionId;
  if (sessionId != null && sessionId.trim().isNotEmpty) {
    return ArtifactEditEdit(agentId: agentId, sessionId: sessionId);
  }
  if (agentId == null || agentId.isEmpty) {
    return ArtifactEditEdit(
        agentId: null,
        pick: switch (edit.reason) {
          'no-agent' => ArtifactPickReason.noAgent,
          'agent-deleted' => ArtifactPickReason.agentDeleted,
          _ => ArtifactPickReason.agentUnavailable,
        });
  }
  return ArtifactEditEdit(agentId: agentId);
}

/// The draft of a new chat, from the id and latest revision number only, never from a title or a link's text.
String artifactEditDraft(AppLocalizations l, {required String artifactId, required int latestRevision}) =>
    l.artifactEditPrompt(artifactId, latestRevision);

/// One idempotency key per fork confirmation, reused by every retry of it.
String newForkKey() => newTurnId();

enum ForkRefusalMessage {
  agentRequired,
  agentInvalid,
  changed,
  sourceGone,
  notFound,
  orgLimit,
  conflict,
  notEnabled,
  readOnly,
  orgViewer,
  copyFailed,
  failed,
}

/// What a failed fork shows: its message, whether retrying is offered, a fresh key, and the picker it now needs.
class ForkRefusal {
  const ForkRefusal(this.message, {this.retry = false, this.newKey = false, this.pick});
  final ForkRefusalMessage message;
  final bool retry;
  final bool newKey;

  /// [ArtifactForkReason.agentDeleted] or [ArtifactForkReason.agentUnavailable] when a picker is now needed.
  final ArtifactForkReason? pick;

  @override
  bool operator ==(Object other) =>
      other is ForkRefusal && other.message == message && other.retry == retry && other.newKey == newKey && other.pick == pick;
  @override
  int get hashCode => Object.hash(message, retry, newKey, pick);
  @override
  String toString() => 'ForkRefusal($message, retry: $retry, newKey: $newKey, pick: $pick)';
}

/// `createArtifactFork`'s refusals; a failed copy or a lost answer retries with the same key, which returns the same fork.
ForkRefusal forkRefusal(Object error) {
  if (error is! ApiException) return const ForkRefusal(ForkRefusalMessage.failed, retry: true);
  if (error.organizationViewer) return const ForkRefusal(ForkRefusalMessage.orgViewer);
  if (error.readOnlyGrant) return const ForkRefusal(ForkRefusalMessage.readOnly);
  switch (error.code) {
    case 'ARTIFACT_FORK_AGENT_REQUIRED':
      final deleted = error.details?['reason'] == 'agent-deleted';
      return ForkRefusal(ForkRefusalMessage.agentRequired,
          retry: true, pick: deleted ? ArtifactForkReason.agentDeleted : ArtifactForkReason.agentUnavailable);
    case 'ARTIFACT_FORK_AGENT_INVALID':
      return const ForkRefusal(ForkRefusalMessage.agentInvalid, retry: true, pick: ArtifactForkReason.agentUnavailable);
    case 'ARTIFACT_FORK_AGENT_FIXED':
      return const ForkRefusal(ForkRefusalMessage.changed);
    case 'ARTIFACT_FORK_SOURCE_GONE':
      return const ForkRefusal(ForkRefusalMessage.sourceGone);
    case 'ARTIFACT_ORG_LIMIT':
      return const ForkRefusal(ForkRefusalMessage.orgLimit);
    case 'ARTIFACT_IDEMPOTENCY_CONFLICT':
      return const ForkRefusal(ForkRefusalMessage.conflict, retry: true, newKey: true);
    case artifactsNotEnabled:
      return const ForkRefusal(ForkRefusalMessage.notEnabled);
    case 'ARTIFACT_FORK_COPY_FAILED':
      return const ForkRefusal(ForkRefusalMessage.copyFailed, retry: true);
  }
  if (error.status == 404) return const ForkRefusal(ForkRefusalMessage.notFound);
  return const ForkRefusal(ForkRefusalMessage.failed, retry: true);
}

/// One fork confirmation: its idempotency key, whether an agent must be picked, and the last refusal.
class ForkAttempt {
  ForkAttempt({required this.mustPick, String Function()? newKey}) : _newKey = newKey ?? newForkKey {
    key = _newKey();
  }
  final String Function() _newKey;
  late String key;

  /// Whether an agent must be picked: a refusal can ask for one the verdict did not, when the agent became
  /// unavailable meanwhile.
  bool mustPick;
  ForkRefusal? refused;

  /// A refusal no retry can help with.
  bool get blocked => refused != null && !refused!.retry;

  /// The request body's `agentId`: the pick only while one is needed.
  String? agentFor(String? picked) => mustPick ? picked : null;

  /// Records a failed request: a key that made another fork is replaced; every other retry reuses this one.
  ForkRefusal fail(Object error) {
    final r = refused = forkRefusal(error);
    if (r.newKey) key = _newKey();
    if (r.pick != null) mustPick = true;
    return r;
  }
}
