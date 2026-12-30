import 'package:flutter/material.dart';

import '../../core/api/agent_move.dart';
import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../files/agent_workspace_screen.dart';
import '../meetings/agent_meetings_card.dart';
import '../nav.dart';
import '../../ui/icons.dart';
import 'agent_basics_sheet.dart';
import 'agent_console.dart';
import 'agent_editor.dart';
import 'agent_mcp_screen.dart';
import 'agent_move_sheet.dart';
import 'agent_run_sheet.dart';

/// Agent detail: description, "Chat with", status/model/runtime/daemon, its
/// workspace, channels and recent sessions. Those who may edit the agent change
/// its name, description, model, permission mode and MCP servers here, and find the rest in the console.
class AgentDetailScreen extends StatefulWidget {
  const AgentDetailScreen({super.key, required this.agent});
  final Agent agent;

  @override
  State<AgentDetailScreen> createState() => _AgentDetailScreenState();
}

class _AgentDetailScreenState extends State<AgentDetailScreen> with WidgetsBindingObserver {
  AgentEditor? _editor;

  /// Edits not saved yet, kept while this page is open: a sheet closes by swiping it down.
  final _basics = BasicsDraft();
  final _run = RunDraft();
  AgentMove? _move;

  /// The organization's groups of daemons, read only for an agent that is on one or in Cloud; null until read.
  List<DaemonGroup>? _groups;

  /// This agent's sessions with their own worktree, shared with its workspace page.
  WorktreeList? _worktrees;

  Agent get agent => widget.agent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Back from the console (or anywhere): the agent may have been changed there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _editor?.refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_worktrees != null) return;
    final app = AppScope.read(context);
    _editor = AgentEditor(app.client, app.current!.orgId, agent.id, data: app.orgData)
      ..addListener(_changed)
      ..addListener(_readGroups)
      ..refresh();
    _worktrees = WorktreeList(app.client, app.current!.orgId, agent.id)..addListener(_changed);
    _worktrees!.more();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Names the place of an agent that no single daemon runs. After each read or change of the agent: it may have moved.
  Future<void> _readGroups() async {
    final e = _editor!;
    if (e.latest?.placementKind != 'set') return;
    try {
      final groups = await e.client.daemonGroups(e.orgId);
      if (mounted) setState(() => _groups = groups);
    } catch (_) {
      // The place then stays unnamed, or keeps the name it had.
    }
  }

  /// Where [a] runs, as the web console names it (`agentDaemonLabel`); null when that is not known.
  String? _place(AppLocalizations l, Agent a) {
    if (a.placementKind == 'pool') return l.moveCloud;
    if (a.placementKind != 'set') return a.daemonName;
    final groups = _groups;
    if (groups == null) return null;
    // Cloud is a group that is in no organization's list.
    return groups.where((g) => g.id == a.setId).firstOrNull?.name ?? l.moveCloud;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _editor?.removeListener(_changed);
    _editor?.removeListener(_readGroups);
    _move?.dispose();
    _editor?.dispose();
    _worktrees?.removeListener(_changed);
    _worktrees?.dispose();
    super.dispose();
  }

  /// Shows an editing sheet and says so when it saved.
  Future<void> _edit(Future<bool?> Function() sheet, {String? done}) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = done ?? AppLocalizations.of(context).agentEditSaved;
    if (await sheet() == true && mounted) messenger.showSnackBar(SnackBar(content: Text(saved)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final data = app.orgData;
    return ListenableBuilder(
      listenable: data ?? ValueNotifier(0),
      builder: (context, _) {
        final a = data?.agent(agent.id) ?? _editor?.latest ?? agent;
        final canEdit = app.canWrite && a.canEdit;
        final sessions = (data?.recent ?? const <Conversation>[])
            .where((c) => c.sessions.any((s) => s.agentId == a.id))
            .toList();
        final status = switch (a.health) {
          AgentHealth.online => l.online,
          AgentHealth.paused => l.paused,
          AgentHealth.offline => l.offline,
        };
        final canChat = a.active && a.webchat;
        final wt = _worktrees?.worktrees ?? const <SessionRow>[];
        Widget field(String k, String? v, {VoidCallback? onTap}) {
          final row = Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                // The value goes under its label when larger text leaves no room beside it.
                Expanded(
                  child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 16, children: [
                    Text(k, style: mono(context, size: 13, color: p.ink)),
                    Text(v == null || v.isEmpty ? '—' : v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mono(context, size: 13, color: p.ink)),
                  ]),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(AppIcons.chevronRight, size: 18, color: p.tertiary),
                ],
              ]),
            );
          if (onTap == null) return row;
          return Semantics(
            button: true,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: Center(child: row)),
            ),
          );
        }

        final editRun =
            canEdit ? () => _edit(() => showAgentRunSheet(context, _editor!, a, _run)) : null;
        return Scaffold(
          appBar: AppBar(title: Text(a.label)),
          body: ListView(padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 16, 16, 24)), children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AgentAvatar(
                  iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 52, dot: healthColor(p, a.health)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a.label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                  if ((a.description ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(a.description!, style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4)),
                  ],
                ]),
              ),
              if (canEdit)
                IconButton(
                  tooltip: l.agentEditBasics,
                  onPressed: () => _edit(() => showAgentBasicsSheet(context, _editor!, a, _basics)),
                  icon: Icon(AppIcons.driveFileRenameOutline, size: 20, color: p.secondary),
                ),
            ]),
            if (canChat) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => openNewChat(context, a),
                icon: Icon(AppIcons.addCommentOutlined, size: 20),
                label: Text(l.chatWith(a.label)),
              ),
            ],
            const SizedBox(height: 14),
            GroupCard(children: [
              field(l.fieldStatus, status),
              field(l.fieldModel, a.modelByDecision ? l.agentByDecision : a.model, onTap: editRun),
              field(l.fieldRuntime, runtimeName(a.runtime), onTap: editRun),
              if (a.hasPermissionMode)
                field(l.agentPermissionMode, permissionModeName(l, a.runtime, a.permissionMode), onTap: editRun),
              field(l.fieldDaemon, _place(l, a),
                  onTap: canEdit && a.placed
                      ? () => _edit(() => showAgentMoveSheet(context, _move ??= AgentMove(_editor!), a),
                          done: l.moveDone)
                      : null),
              if (canEdit && a.mcpServers != null)
                field(l.mcpTitle, '${a.mcpServers!.length}',
                    onTap: () => push(context, AgentMcpScreen(editor: _editor!, agent: a))),
            ]),
            const SizedBox(height: 14),
            AppCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => push(context, AgentWorkspaceScreen(agent: a, worktrees: _worktrees!)),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(children: [
                    Icon(AppIcons.accountTreeOutlined, size: 20, color: p.secondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(l.workspaceTitle, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                        if (a.workspace != null || wt.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              ?a.workspace?.label,
                              // Only the sessions read so far: "2+ worktrees" while older ones remain.
                              if (wt.isNotEmpty)
                                (_worktrees!.hasMore ? l.worktreeCountMore(wt.length) : l.worktreeCount(wt.length)),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mono(context, size: 12),
                          ),
                        ],
                      ]),
                    ),
                    Icon(AppIcons.chevronRight, color: p.tertiary),
                  ]),
                ),
              ),
            ),
            AgentMeetingsCard(agent: a),
            if (a.webchat) ...[
              SectionHeader(l.channels),
              GroupCard(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    const BrandMark(size: 14),
                    const SizedBox(width: 10),
                    Text(l.webChat, style: mono(context, size: 13, color: p.ink)),
                    const SizedBox(width: 6),
                    Text(l.always, style: mono(context, size: 13, color: p.ink)),
                  ]),
                ),
              ]),
            ],
            SectionHeader(l.recentSessions, trailing: '${sessions.length}'),
            if (sessions.isEmpty)
              AppCard(child: Text(l.noRecentSessions, style: TextStyle(color: p.secondary)))
            else
              GroupCard(children: [
                for (final c in sessions.take(10))
                  InkWell(
                    onTap: () => openConversation(context, c),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        StatusDot(color: c.state == ActivityState.idle ? null : p.online, size: 8),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(c.title ?? l.untitled,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                            Text(c.place ?? sourceName(l, c.source),
                                style: mono(context, size: 12)),
                          ]),
                        ),
                        Text(listTime(c.lastActivity), style: mono(context, size: 12)),
                      ]),
                    ),
                  ),
              ]),
            if (canEdit && hasAgentConsole(app)) ...[
              const SizedBox(height: 24),
              AgentConsoleCard(onTap: () => openAgentConsole(context, a.id)),
            ],
          ]),
        );
      },
    );
  }
}
