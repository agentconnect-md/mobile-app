import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'chat_view.dart';

/// A new web chat with one agent, or with several ([roster]). The transcript lives in memory only.
class NewChatScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final a = agent;
    final agents = roster.length > 1 ? roster : [a];
    final multi = agents.length > 1;
    final names = agents.map((x) => x.label).join(', ');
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
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: multi
                ? Semantics(label: '${l.headerAgents}: $names', child: _Faces(agents: agents, size: 24))
                : AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 24, showDot: false),
          ),
        ],
      ),
      body: ChatView(
        agent: a,
        agentId: a.id,
        agentName: a.label,
        model: a.model,
        firstMessage: firstMessage,
        draft: draft,
        conversationId: conversationId,
        roster: multi ? [for (final x in agents) x.id] : const [],
        byAuthor: multi,
        headerSliver: firstMessage == null
            ? SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.55,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (multi)
                        _Faces(agents: agents, size: 48)
                      else
                        AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 48, showDot: false),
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
