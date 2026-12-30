import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/api/models.dart';
import '../../core/api/runtime_models.dart';
import '../../core/auth/app_state.dart';
import '../../core/coordinator.dart' show roomCap;
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../nav.dart';

/// One agent of a conversation, as its header and participants sheet show it.
class RoomMember {
  const RoomMember({this.session, this.agent, this.focused = false, this.primary = false})
      : assert(session != null || agent != null);

  /// The agent's session in this conversation; null on a new chat's page, which has none yet.
  final SessionRow? session;
  final Agent? agent;
  final bool focused;

  /// The agent the conversation was created with: never removed.
  final bool primary;

  String get agentId => session?.agentId ?? agent!.id;
  String get name => agent?.label ?? session!.agentName;
}

/// What the participants sheet may change: only a conversation still on its new-chat page (design §5.1).
class RosterActions {
  const RosterActions({required this.onAdd, required this.onRemove, this.lockedReason, this.full = false});

  /// Opens the add picker (the sheet has closed).
  final VoidCallback onAdd;

  /// Removes a member the person confirmed removing (the sheet has closed).
  final ValueChanged<RoomMember> onRemove;

  /// Why nothing can change right now; null: it can.
  final String? lockedReason;

  /// The roster is at the cap.
  final bool full;
}

/// "Sonnet 5.6 · daemon": the model this conversation's session runs on, else the agent's, and the agent's daemon.
String agentRunsOn(BuildContext context, SessionRow? session, Agent? agent) {
  final model = session?.model ?? agent?.model;
  final offered = AppScope.of(context).orgData?.modelsOf(agent) ?? const [];
  return [if (model != null) modelName(model, offered), agent?.daemonName].whereType<String>().join(' · ');
}

/// The conversation's agents and people (design §5.6); [edit] adds and removes, [addOnlyAtCreation] says why not.
Future<void> showParticipants(BuildContext context,
    {required List<RoomMember> agents,
    required List<String> people,
    ValueChanged<String>? onFocus,
    RosterActions? edit,
    bool addOnlyAtCreation = false}) {
  return showAppSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) => _ParticipantsSheet(
        agents: agents, people: people, onFocus: onFocus, edit: edit, addOnlyAtCreation: addOnlyAtCreation),
  );
}

class _ParticipantsSheet extends StatelessWidget {
  const _ParticipantsSheet(
      {required this.agents, required this.people, this.onFocus, this.edit, this.addOnlyAtCreation = false});
  final List<RoomMember> agents;
  final List<String> people;
  final ValueChanged<String>? onFocus;
  final RosterActions? edit;
  final bool addOnlyAtCreation;

  /// Asks before removing [a]; on yes the sheet closes and the removal starts.
  Future<bool> _confirmRemove(BuildContext context, RoomMember a) async {
    final l = AppLocalizations.of(context);
    final ok = await confirmDialog(context,
            title: l.removeAgentTitle(a.name),
            body: l.removeAgentBody,
            cancel: l.cancel,
            confirm: l.remove,
            destructive: true) ??
        false;
    return ok && context.mounted;
  }

  void _removed(BuildContext context, RoomMember a) {
    Navigator.of(context).pop();
    edit?.onRemove(a);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final edit = this.edit;
    final locked = edit?.lockedReason;
    Widget section(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(text.toUpperCase(), style: mono(context, size: 11, color: p.tertiary)),
        );
    Widget agentRow(RoomMember a) {
      final removable = edit != null && !a.primary;
      final focusable = onFocus != null && a.session != null && agents.length > 1 && !a.focused;
      final tile = ListTile(
        minTileHeight: 52,
        leading:
            AgentAvatar(iconUrl: a.agent?.iconUrl, runtime: a.agent?.runtime, name: a.name, size: 30, showDot: false),
        title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: a.focused && (a.session?.model ?? a.agent?.model) != null
            ? Text(agentRunsOn(context, a.session, a.agent),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12))
            : null,
        selected: a.focused && agents.length > 1,
        onTap: focusable
            ? () {
                Haptics.selection();
                Navigator.of(context).pop();
                onFocus?.call(a.session!.sessionId);
              }
            : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (a.focused && agents.length > 1)
            Semantics(label: l.focusedAgent, child: Icon(AppIcons.check, size: 18, color: p.brandText)),
          if (a.agent != null)
            IconButton(
              tooltip: l.openAgentNamed(a.name),
              onPressed: () {
                // Closed at once (not maybePop), so the closing sheet can't take the agent page with it.
                Navigator.of(context).pop();
                openAgent(context, a.agent!);
              },
              icon: Icon(AppIcons.northEast, size: 18),
            ),
          // The Mac has no swipe: removing is a button.
          if (removable && isMacOS)
            IconButton(
              tooltip: locked ?? l.removeAgentNamed(a.name),
              onPressed: locked != null
                  ? null
                  : () async {
                      if (await _confirmRemove(context, a) && context.mounted) _removed(context, a);
                    },
              icon: Icon(AppIcons.close, size: 18),
            ),
        ]),
      );
      if (!removable || isMacOS) return tile;
      // Phones: swipe left to remove; screen readers get the same as an action.
      return Semantics(
        customSemanticsActions: locked != null
            ? null
            : {
                CustomSemanticsAction(label: l.removeAgentNamed(a.name)): () async {
                  if (await _confirmRemove(context, a) && context.mounted) _removed(context, a);
                },
              },
        child: Dismissible(
          key: ValueKey('member:${a.agentId}'),
          direction: locked != null ? DismissDirection.none : DismissDirection.endToStart,
          confirmDismiss: (_) => _confirmRemove(context, a),
          onDismissed: (_) => _removed(context, a),
          background: Container(
            color: p.errorSoft,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(l.remove, style: TextStyle(color: p.error, fontWeight: FontWeight.w600)),
          ),
          child: tile,
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          section(l.headerAgents),
          for (final a in agents) agentRow(a),
          if (edit != null)
            ListTile(
              key: const ValueKey('add-agent'),
              minTileHeight: 52,
              enabled: locked == null && !edit.full,
              leading: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.border)),
                child: Icon(AppIcons.add, size: 18, color: p.secondary),
              ),
              title: Text(l.addAgentToRoom),
              subtitle: locked != null || edit.full
                  ? Text(locked ?? l.roomCapNote(roomCap), style: TextStyle(fontSize: 12, color: p.secondary))
                  : null,
              onTap: () {
                // Closed at once, before the picker opens: an async pop could close the picker instead.
                Navigator.of(context).pop();
                edit.onAdd();
              },
            ),
          if (people.isNotEmpty) ...[
            section(l.headerPeopleSection),
            for (final name in people)
              ListTile(
                minTileHeight: 48,
                leading: PersonFace(name: name, size: 30),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          if (addOnlyAtCreation)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(l.addAgentsAtCreation, style: TextStyle(fontSize: 13, color: p.secondary)),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

/// A person's initial in a circle.
class PersonFace extends StatelessWidget {
  const PersonFace({super.key, required this.name, required this.size});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.sunken, shape: BoxShape.circle, border: Border.all(color: p.canvas, width: 1.5)),
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: TextStyle(fontSize: size * 0.42, fontWeight: FontWeight.w600, color: p.secondary)),
    );
  }
}

/// The phone header's button for a conversation of several agents: the focused agent's face, up to two more,
/// and "+N" for the rest. Opens the participants sheet.
class RoomFaces extends StatelessWidget {
  const RoomFaces({super.key, required this.agents, required this.onTap});
  final List<RoomMember> agents;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final focused = agents.firstWhere((a) => a.focused, orElse: () => agents.first);
    final others = agents.where((a) => !identical(a, focused)).toList();
    Widget face(RoomMember a) => Container(
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.canvas, width: 1.5)),
          child: AgentAvatar(iconUrl: a.agent?.iconUrl, runtime: a.agent?.runtime, name: a.name, size: 24, showDot: false),
        );
    return Semantics(
      button: true,
      label: l.conversationAgentsLabel(agents.length, agents.map((a) => a.name).join(', ')),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            // The label names the agents; the faces' initials would only repeat them.
            child: ExcludeSemantics(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
              face(focused),
              for (final a in others.take(2)) Transform.translate(offset: const Offset(-6, 0), child: face(a)),
              if (others.length > 2)
                Transform.translate(
                  offset: const Offset(-4, 0),
                  child: Text('+${others.length - 2}', style: mono(context, size: 11, color: p.secondary)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
