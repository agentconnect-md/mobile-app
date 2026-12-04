import '../../l10n/app_localizations.dart';
import '../api/api_client.dart';
import '../api/artifacts.dart';
import '../webchat/chat_controller.dart' show newTurnId;

// Edit with agent and Fork (artifacts.md §11.7, D29; mobile-artifacts.md §3): ported from the console's `lib/artifact-edit.ts`.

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

/// Edit: reopen [sessionId] (the person's own web conversation) or, when null, a new web chat with [agentId].
class ArtifactEditEdit extends ArtifactEditButton {
  const ArtifactEditEdit({required this.agentId, this.sessionId});
  final String agentId;
  final String? sessionId;
  @override
  bool operator ==(Object other) => other is ArtifactEditEdit && other.agentId == agentId && other.sessionId == sessionId;
  @override
  int get hashCode => Object.hash(agentId, sessionId);
  @override
  String toString() => 'Edit($agentId, $sessionId)';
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
ArtifactEditButton artifactEditButton(ArtifactEdit edit, int latestRevision, int shown) {
  if (edit.action == 'none') return const ArtifactEditNone();
  if (shown < latestRevision) return ArtifactEditFork(reason: ArtifactForkReason.older, agentId: edit.agentId);
  if (edit.action == 'fork') return ArtifactEditFork(reason: _cpReason(edit.reason), agentId: edit.agentId);
  // An Edit verdict always names its agent; without one the person picks, as for a deleted agent.
  final agentId = edit.agentId;
  if (agentId == null || agentId.isEmpty) {
    return const ArtifactEditFork(reason: ArtifactForkReason.agentUnavailable);
  }
  return ArtifactEditEdit(agentId: agentId, sessionId: edit.sessionId);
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
