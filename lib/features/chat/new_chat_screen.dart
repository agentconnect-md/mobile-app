import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/webchat/roster_edit.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../sessions/participants_sheet.dart';
import 'agent_picker.dart';
import 'bubbles.dart' show shortAgentId;
import 'chat_view.dart';

/// A new web chat with one agent, or with several ([roster]). The transcript lives in memory only.
class NewChatScreen extends StatefulWidget {
  const NewChatScreen(
      {super.key, required this.agent, this.firstMessage, this.draft, this.conversationId, this.roster = const []});

  /// The agent, or the primary of [roster].
  final Agent agent;

  /// Several agents, primary first: the chat creates a multi-agent conversation with them (design §5.11).
  final List<Agent> roster;

  /// Sent as the first message as soon as the chat opens.
  final String? firstMessage;

  /// Put in the message box, not sent: the person finishes it (an artifact's Edit with agent).
  final String? draft;

  /// The member's coordinator conversation to chat in (no session yet); null starts a fresh chat.
  final String? conversationId;

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  /// The agents may still change while this page is open; a coordinator conversation's never do (design §5.1).
  RosterEdit? _edit;

  @override
  void initState() {
    super.initState();
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (widget.conversationId == null && org != null) {
      final first = widget.roster.length > 1 ? widget.roster : [widget.agent];
      _edit = RosterEdit(client: app.client, orgId: org, roster: [for (final a in first) a.id])
        ..addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _edit?.removeListener(_changed);
    _edit?.dispose();
    super.dispose();
  }

  /// The conversation's agents now, primary first.
  List<Agent> _agents(AppState app) {
    final given = widget.roster.length > 1 ? widget.roster : [widget.agent];
    final edit = _edit;
    if (edit == null) return given;
    Agent of(String id) =>
        given.where((a) => a.id == id).firstOrNull ?? app.orgData?.agent(id) ?? Agent(id: id, name: shortAgentId(id));
    return [for (final id in edit.ids) of(id)];
  }

  void _openParticipants(List<Agent> agents) {
    final l = AppLocalizations.of(context);
    final edit = _edit!;
    showParticipants(context,
        agents: [for (final (i, a) in agents.indexed) RoomMember(agent: a, primary: i == 0)],
        people: const [],
        edit: RosterActions(
          onAdd: _pickToAdd,
          onRemove: (m) => edit.remove(m.agentId, notice: l.agentLeft(m.name)),
          lockedReason: edit.locked ? l.rosterWaitForReply : null,
          full: edit.full,
        ));
  }

  Future<void> _pickToAdd() async {
    final edit = _edit!;
    final a = await pickAgent(context, roster: edit.ids);
    if (a == null || !mounted) return;
    await edit.add(a.id, notice: AppLocalizations.of(context).agentJoined(a.label));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final a = widget.agent;
    final agents = _agents(app);
    final multi = agents.length > 1;
    final names = agents.map((x) => x.label).join(', ');
    final edit = _edit;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: navTitleSpacing(context),
        toolbarHeight: 60,
        title: Column(crossAxisAlignment: navTitleAlign, children: [
          Text(l.newChat, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(mainAxisSize: MainAxisSize.min, children: [
            StatusDot(color: null, size: 8),
            const SizedBox(width: 6),
            Flexible(
              child: Text('$names · ${l.webChat} · ${l.stateIdle}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
            ),
          ]),
        ]),
        actions: [
          if (edit != null)
            // The agents open the participants sheet, where they can be added and removed.
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: RoomFaces(
                agents: [for (final (i, x) in agents.indexed) RoomMember(agent: x, focused: i == 0, primary: i == 0)],
                onTap: () => _openParticipants(agents),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 14),
              // One agent or several, the faces are named for VoiceOver.
              child: Semantics(
                label: l.conversationAgentsLabel(agents.length, names),
                image: true,
                excludeSemantics: true,
                child: multi
                    ? _Faces(agents: agents, size: 24)
                    : AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 24, showDot: false),
              ),
            ),
        ],
      ),
      body: ChatView(
        agent: a,
        agentId: a.id,
        agentName: a.label,
        model: a.model,
        firstMessage: widget.firstMessage,
        draft: widget.draft,
        conversationId: widget.conversationId,
        roster: edit != null || multi ? [for (final x in agents) x.id] : const [],
        rosterEdit: edit,
        onRoster: edit == null ? null : () => _openParticipants(agents),
        byAuthor: multi,
        headerSliver: widget.firstMessage == null
            ? SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.55,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      // The names follow right under the faces.
                      ExcludeSemantics(
                        child: multi
                            ? _Faces(agents: agents, size: 48)
                            : AgentAvatar(
                                iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 48, showDot: false),
                      ),
                      const SizedBox(height: 14),
                      Text(names,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                      if (!multi && (a.description ?? '').isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(a.description!,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, color: p.secondary, height: 1.4)),
                      ],
                    ]),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// The agents' avatars, overlapping, primary first (up to three, then "+N").
class _Faces extends StatelessWidget {
  const _Faces({required this.agents, required this.size});
  final List<Agent> agents;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shown = agents.take(3).toList();
    final overlap = size / 4;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, a) in shown.indexed)
        Transform.translate(
          offset: Offset(-overlap * i, 0),
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.canvas, width: 1.5)),
            child: AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: size, showDot: false),
          ),
        ),
      if (agents.length > 3)
        Transform.translate(
          offset: Offset(-overlap * (shown.length - 1), 0),
          child: Text('+${agents.length - 3}', style: mono(context, size: size >= 40 ? 14 : 11, color: p.secondary)),
        ),
    ]);
  }
}
