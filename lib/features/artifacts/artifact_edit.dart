import 'package:flutter/material.dart';

import '../../core/api/artifacts.dart';
import '../../core/api/models.dart';
import '../../core/artifacts/cache.dart';
import '../../core/artifacts/edit.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../nav.dart';
import 'artifact_open.dart';

// Open session and Fork (artifacts.md §11.7, D49; mobile-artifacts.md §3, §5.1): the viewer's More and the Artifacts
// page's row menu. A share-link viewer never offers either (P13), and a view-only sign-in neither (mobile-artifacts.md §6).

/// The button [a] gets at [shown] for the open account: none without write access or on a meeting's notes, and
/// no Fork for an organization Viewer, who may make no artifact (the CP's verdict is about the latest revision, so an
/// older one needs this too).
ArtifactEditButton artifactEditButtonFor(AppState app, Artifact a, int shown) {
  if (!app.canWrite || a.meetingId != null) return const ArtifactEditNone();
  final button = artifactEditButton(a.edit, a.latestRevision, shown, roles: a.sharing != null);
  return button is ArtifactEditFork && app.orgViewer ? const ArtifactEditNone() : button;
}

/// The menu entry for [b], or null where neither button shows.
MenuAction<T>? artifactEditMenuAction<T>(AppLocalizations l, ArtifactEditButton b, T value) => switch (b) {
      ArtifactEditNone() => null,
      ArtifactEditEdit() => MenuAction(value, AppIcons.forumOutlined, l.artifactOpenSession),
      ArtifactEditFork() => MenuAction(value, AppIcons.forkRight, l.artifactFork),
    };

/// The agents the open account can see: the organization's list when loaded, else read now (empty on failure).
Future<List<Agent>> _agents(AppState app) async {
  final known = app.orgData?.agents;
  if (known != null) return known;
  final org = app.current?.orgId;
  if (org == null) return const [];
  try {
    return await app.client.agents(org);
  } catch (_) {
    return const [];
  }
}

/// Starts Edit or Fork for [a] at the [shown] revision; true once a fork was made.
Future<bool> beginArtifactEdit(BuildContext context, Artifact a, int shown) async {
  final app = AppScope.read(context);
  final l = AppLocalizations.of(context);
  switch (artifactEditButtonFor(app, a, shown)) {
    case ArtifactEditNone():
      return false;
    case ArtifactEditEdit(:final sessionId?):
      // The server found the person's own last conversation on this artifact (D49).
      await openSessionPage(context, sessionId, reuseOpen: true);
      return false;
    case ArtifactEditEdit(:final agentId, :final pick):
      final agents = await _agents(app);
      if (!context.mounted) return false;
      var agent = agentId == null ? null : agents.where((x) => x.id == agentId).firstOrNull;
      // No default agent, or one missing from the list: the person picks another they can use (§11.7).
      agent ??= await showArtifactEditAgentSheet(context,
          artifact: a, reason: pick ?? ArtifactPickReason.agentUnavailable, agents: agents);
      if (agent == null || !context.mounted) return false;
      openNewWebChat(context, agent,
          draft: artifactEditDraft(l, artifactId: a.id, latestRevision: a.latestRevision));
      return false;
    case ArtifactEditFork(:final reason, :final agentId):
      final agents = await _agents(app);
      if (!context.mounted) return false;
      final fork = await showArtifactForkSheet(context,
          artifact: a, revision: shown, reason: reason, agentId: agentId, agents: agents);
      if (fork != null) ArtifactCache.changed(fork.artifact.id, fork.artifact);
      if (fork == null || !context.mounted) return fork != null;
      final f = fork.artifact;
      final agent = agents.where((x) => x.id == fork.agentId).firstOrNull;
      // Without the agent in the list the fork still opens, in its viewer.
      if (agent == null) {
        openArtifact(context, f.id, title: f.title);
      } else {
        openNewWebChat(context, agent, draft: artifactEditDraft(l, artifactId: f.id, latestRevision: f.latestRevision));
      }
      return true;
  }
}

/// Edit with an agent the person picks, when the CP names none or it is not in their list; the pick, or null.
Future<Agent?> showArtifactEditAgentSheet(
  BuildContext context, {
  required Artifact artifact,
  required ArtifactPickReason reason,
  required List<Agent> agents,
}) {
  final app = AppScope.read(context);
  return showAppSheet<Agent>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => AppScope(
      state: app,
      child: ArtifactEditAgentSheet(artifact: artifact, reason: reason, agents: agents),
    ),
  );
}

/// Why there is no default agent, the agents to choose from, and Open chat.
class ArtifactEditAgentSheet extends StatefulWidget {
  const ArtifactEditAgentSheet({super.key, required this.artifact, required this.reason, required this.agents});
  final Artifact artifact;
  final ArtifactPickReason reason;
  final List<Agent> agents;

  @override
  State<ArtifactEditAgentSheet> createState() => _ArtifactEditAgentSheetState();
}

class _ArtifactEditAgentSheetState extends State<ArtifactEditAgentSheet> {
  late final _choices = _sortedAgents(widget.agents);
  Agent? _picked;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final title = widget.artifact.title.isEmpty ? l.untitled : widget.artifact.title;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.editPickTitle(title),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            switch (widget.reason) {
              ArtifactPickReason.noAgent => l.editPickNoAgent,
              ArtifactPickReason.agentDeleted => l.editPickAgentDeleted,
              ArtifactPickReason.agentUnavailable => l.editPickAgentUnavailable,
            },
            style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          Text(l.editPick, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
          const SizedBox(height: 8),
          if (_choices.isEmpty)
            Text(l.editPickNoAgents, style: TextStyle(fontSize: 13, color: p.tertiary))
          else
            _AgentChoices(agents: _choices, picked: _picked?.id, onPick: (a) => setState(() => _picked = a)),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _picked == null ? null : () => Navigator.pop(context, _picked),
              child: Text(l.editPickOpen),
            ),
          ]),
        ],
      ),
    );
  }
}

List<Agent> _sortedAgents(List<Agent> agents) =>
    [...agents]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

/// The agents to pick from, one row each with a check on the picked one (not color alone).
class _AgentChoices extends StatelessWidget {
  const _AgentChoices({required this.agents, required this.picked, required this.onPick, this.enabled = true});
  final List<Agent> agents;
  final String? picked;
  final ValueChanged<Agent> onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return GroupCard(children: [
      for (final a in agents)
        Semantics(
          selected: picked == a.id,
          inMutuallyExclusiveGroup: true,
          child: ListTile(
            minTileHeight: 52,
            enabled: enabled,
            leading: AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 28, showDot: false),
            title: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: picked == a.id ? Icon(AppIcons.check, color: p.accent) : null,
            onTap: () => onPick(a),
          ),
        ),
    ]);
  }
}

/// The fork confirmation; the fork once made, or null when closed.
Future<ArtifactFork?> showArtifactForkSheet(
  BuildContext context, {
  required Artifact artifact,
  required int revision,
  required ArtifactForkReason reason,
  required String? agentId,
  required List<Agent> agents,
}) {
  final app = AppScope.read(context);
  return showAppSheet<ArtifactFork>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => AppScope(
      state: app,
      child: ArtifactForkSheet(artifact: artifact, revision: revision, reason: reason, agentId: agentId, agents: agents),
    ),
  );
}

/// Why it is a fork, an agent when one must be picked, and retries that reuse this confirmation's key.
class ArtifactForkSheet extends StatefulWidget {
  const ArtifactForkSheet({
    super.key,
    required this.artifact,
    required this.revision,
    required this.reason,
    required this.agentId,
    required this.agents,
  });
  final Artifact artifact;

  /// The revision shown, which the fork copies.
  final int revision;
  final ArtifactForkReason reason;

  /// The fork's agent; null when the person picks one.
  final String? agentId;
  final List<Agent> agents;

  @override
  State<ArtifactForkSheet> createState() => _ArtifactForkSheetState();
}

class _ArtifactForkSheetState extends State<ArtifactForkSheet> {
  late final _attempt = ForkAttempt(mustPick: widget.agentId == null);
  late final _choices = _sortedAgents(widget.agents);
  String? _picked;
  bool _busy = false;

  bool get _canConfirm => !_busy && !_attempt.blocked && (!_attempt.mustPick || _picked != null);

  Future<void> _confirm() async {
    if (!_canConfirm) return;
    final app = AppScope.read(context);
    setState(() {
      _busy = true;
      _attempt.refused = null;
    });
    try {
      final fork = await app.client.forkArtifact(app.current!.orgId, widget.artifact.id,
          revision: widget.revision, agentId: _attempt.agentFor(_picked), idempotencyKey: _attempt.key);
      if (mounted) Navigator.pop(context, fork);
    } catch (e) {
      _attempt.fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _reasonText(AppLocalizations l) => switch (widget.reason) {
        ArtifactForkReason.older => l.forkOlder(widget.revision),
        ArtifactForkReason.agentDeleted => l.forkAgentDeleted(widget.revision),
        ArtifactForkReason.agentUnavailable => l.forkAgentUnavailable(widget.revision),
        ArtifactForkReason.noChange => l.forkNoChange(widget.revision),
      };

  String _refusalText(AppLocalizations l, ForkRefusalMessage m) => switch (m) {
        ForkRefusalMessage.agentRequired => l.forkErrorAgentRequired,
        ForkRefusalMessage.agentInvalid => l.forkErrorAgentInvalid,
        ForkRefusalMessage.changed => l.forkErrorChanged,
        ForkRefusalMessage.sourceGone => l.forkErrorSourceGone,
        ForkRefusalMessage.notFound => l.forkErrorNotFound,
        ForkRefusalMessage.orgLimit => l.forkErrorOrgLimit,
        ForkRefusalMessage.conflict => l.shareFailed,
        ForkRefusalMessage.notEnabled => l.forkErrorNotEnabled,
        ForkRefusalMessage.readOnly => l.readOnlyGrant,
        ForkRefusalMessage.orgViewer => l.artifactOrgViewer,
        ForkRefusalMessage.copyFailed => l.forkErrorCopyFailed,
        ForkRefusalMessage.failed => l.forkErrorFailed,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final refused = _attempt.refused;
    final producer = widget.agentId == null ? null : widget.agents.where((a) => a.id == widget.agentId).firstOrNull;
    final title = widget.artifact.title.isEmpty ? l.untitled : widget.artifact.title;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.forkTitle(title),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(_reasonText(l), style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4)),
          const SizedBox(height: 16),
          if (_attempt.mustPick) ...[
            Text(l.forkPick, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.secondary)),
            const SizedBox(height: 8),
            if (_choices.isEmpty)
              Text(l.forkNoAgents, style: TextStyle(fontSize: 13, color: p.tertiary))
            else
              _AgentChoices(
                  agents: _choices, picked: _picked, enabled: !_busy, onPick: (a) => setState(() => _picked = a.id)),
          ] else
            Text(producer != null ? l.forkOpensWith(producer.label) : l.forkOpensBeside,
                style: TextStyle(fontSize: 12.5, color: p.tertiary, height: 1.4)),
          if (refused != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(_refusalText(l, refused.message), style: TextStyle(fontSize: 13, color: p.error)),
              ),
            ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.cancel)),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _canConfirm ? _confirm : null,
              child: Text(_busy ? l.forkForking : (refused?.retry ?? false) ? l.tryAgain : l.artifactFork),
            ),
          ]),
        ],
      ),
    );
  }
}
