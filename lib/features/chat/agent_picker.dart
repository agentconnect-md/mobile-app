import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/coordinator.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';
import 'new_room.dart';

/// Agents you can chat with from the app (active, web chat on).
List<Agent> chatAgents(List<Agent>? all) =>
    (all ?? const <Agent>[]).where((a) => a.active && a.webchat).toList();

/// The agents of [mine], the person's own chats, latest first: those most likely wanted again.
List<Agent> recentAgents(List<Agent> agents, List<Conversation>? mine, {int max = 4}) {
  final chats = [...?mine]
    ..sort((a, b) => (b.lastActivity ?? DateTime(1970)).compareTo(a.lastActivity ?? DateTime(1970)));
  final out = <Agent>[];
  for (final c in chats) {
    for (final s in c.sessions) {
      if (out.length == max) return out;
      final a = agents.where((a) => a.id == s.agentId).firstOrNull;
      if (a != null && !out.contains(a)) out.add(a);
    }
  }
  return out;
}

/// Bottom sheet to choose an agent (null when dismissed); with [roster], one to add to those agents.
Future<Agent?> pickAgent(BuildContext context, {String? selectedId, List<String>? roster}) {
  final app = AppScope.read(context);
  return showAppSheet<Agent>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => AppScope(state: app, child: _Picker(selectedId: selectedId, roster: roster)),
  );
}

/// The agents a new chat starts with (Mac New Chat): tapping a row starts with it, "+" gathers several.
Future<List<Agent>?> pickAgents(BuildContext context) {
  final app = AppScope.read(context);
  return showAppSheet<List<Agent>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => AppScope(state: app, child: const _Picker(several: true)),
  );
}

class _Picker extends StatefulWidget {
  const _Picker({this.selectedId, this.roster, this.several = false});
  final String? selectedId;
  final List<String>? roster;
  final bool several;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  /// [_Picker.several]: the agents gathered so far, primary first.
  final List<Agent> _chosen = [];

  String _query = '';

  void _toggle(Agent a) => setState(() {
        if (!_chosen.any((c) => c.id == a.id)) {
          _chosen.add(a);
        } else {
          _chosen.removeWhere((c) => c.id == a.id);
        }
      });

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final data = AppScope.of(context).orgData;
    return ListenableBuilder(
      listenable: data ?? ValueNotifier(0),
      builder: (context, _) {
        final machines = data?.machines;
        final roster = widget.roster;
        final adding = roster != null;
        final q = _query.trim().toLowerCase();
        final agents = [
          for (final a in chatAgents(data?.agents))
            if (q.isEmpty || a.label.toLowerCase().contains(q)) a,
        ];
        final gathering = widget.several && _chosen.isNotEmpty;
        final full = (adding ? roster.length : _chosen.length) >= roomCap;
        // The sheet stands on the keyboard, and stays clear of the status bar above it (48: its drag handle).
        final screen = MediaQuery.sizeOf(context).height;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        // On the Mac it is a dialog (its margins and close button: 92), which a low window gives more than its share.
        final room = isMacOS ? screen - 92 : screen - keyboard - MediaQuery.viewPaddingOf(context).top - 48;
        final h = min(max(screen * 0.6, 400.0), max(0.0, room));
        Widget body;
        if (data?.agents == null && data?.agentsError == null) {
          body = const Center(child: Spinner());
        } else if (data?.agentsError != null && data?.agents == null) {
          body = StateView(
              icon: AppIcons.errorOutline,
              title: l.agentsErrorTitle,
              actionLabel: l.tryAgain,
              onAction: () => data?.refresh());
        } else if (agents.isEmpty && q.isNotEmpty) {
          body = Center(child: Text(l.noMatches, style: TextStyle(color: p.secondary)));
        } else if (agents.isEmpty) {
          body = StateView(icon: AppIcons.smartToyOutlined, title: l.noAgentsTitle, body: l.noAgentsBody);
        } else {
          Widget tile(Agent a) {
            final member = adding && roster.contains(a.id);
            final chosen = _chosen.any((c) => c.id == a.id);
            final block = adding || widget.several ? roomBlock(a, machines) : null;
            final details = [a.model, a.daemonName].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
            // Why it can't join shows where joining is the point: adding, or once several are being gathered.
            final why = member
                ? l.inRoom
                : block != null && (adding || gathering)
                    ? roomBlockShort(l, block)
                    : details;
            final VoidCallback? onTap = member || (adding && (block != null || full))
                ? null
                : gathering
                    ? (block != null || (full && !chosen) ? null : () => _toggle(a))
                    : () => Navigator.pop(context, widget.several ? [a] : a);
            return ListTile(
              key: ValueKey('agent:${a.id}'),
              minTileHeight: 56,
              enabled: onTap != null || member,
              leading: Opacity(
                opacity: onTap == null && !member ? 0.5 : 1,
                child: AgentAvatar(
                    iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 30, dot: healthColor(p, a.health)),
              ),
              title: Text(a.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(why,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: why == details ? mono(context, size: 12) : TextStyle(fontSize: 12, color: p.secondary)),
              trailing: member || chosen || (!widget.several && a.id == widget.selectedId)
                  ? (widget.several
                      ? IconButton(
                          tooltip: l.removeAgentNamed(a.label),
                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                          onPressed: () => _toggle(a),
                          icon: Icon(AppIcons.check, color: p.accent))
                      : Icon(AppIcons.check, color: p.accent))
                  : widget.several
                      ? IconButton(
                          tooltip: block != null ? roomBlockShort(l, block) : l.addAgentToRoom,
                          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                          onPressed: block != null || full ? null : () => _toggle(a),
                          icon: Icon(AppIcons.add, color: p.secondary))
                      : null,
              onTap: onTap,
            );
          }

          // The ones this person talked to last come first; the rest stay in alphabetical order.
          final recent = q.isEmpty ? recentAgents(agents, data?.myChats) : const <Agent>[];
          final rest = [
            for (final a in agents)
              if (!recent.contains(a)) a,
          ];
          Widget heading(String text) => Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                child: Semantics(
                  header: true,
                  child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.secondary)),
                ),
              );
          body = ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            if (recent.isNotEmpty) ...[
              heading(l.recentAgents),
              GroupCard(children: [for (final a in recent) tile(a)]),
              if (rest.isNotEmpty) ...[const SizedBox(height: 16), heading(l.allAgents)],
            ],
            if (rest.isNotEmpty) GroupCard(children: [for (final a in rest) tile(a)]),
            if (adding || gathering)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.roomCapNote(roomCap),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: p.tertiary)),
              ),
          ]);
        }
        final problems = [
          for (final MapEntry(key: id, value: b) in rosterBlocks(_chosen, machines).entries)
            roomBlockText(l, b, _chosen.firstWhere((a) => a.id == id).label),
        ];
        return Container(
          height: h + keyboard,
          padding: EdgeInsets.only(bottom: keyboard),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(adding ? l.addAgentToRoom : l.chooseAgent,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              ),
            ),
            if ((data?.agents ?? const []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  key: const ValueKey('agent-search'),
                  // The Mac: ready to type in. A phone's keyboard would cover the list.
                  autofocus: isMacOS,
                  onChanged: (v) => setState(() => _query = v),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: l.searchAgents,
                    isDense: true,
                    prefixIcon: Icon(AppIcons.search, size: 20, color: p.tertiary),
                    filled: true,
                    fillColor: p.surface,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                  ),
                ),
              ),
            Expanded(child: body),
            if (gathering)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    // Many or long names scroll here, the latest in view, and leave the list its room.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: max(52, h * 0.25)),
                      child: SingleChildScrollView(
                        reverse: true,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          RosterChips(
                              roster: _chosen, onRemove: _toggle, flagged: {...rosterBlocks(_chosen, machines).keys}),
                          if (problems.isNotEmpty) RosterProblems(lines: problems),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: problems.isEmpty ? () => Navigator.pop(context, List<Agent>.of(_chosen)) : null,
                      child: Text(l.startRoom(_chosen.length)),
                    ),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}
