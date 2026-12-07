import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/coordinator.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Why an agent can't join, short (a picker row's subtitle).
String roomBlockShort(AppLocalizations l, RoomBlock b) => switch (b) {
      RoomBlock.offline => l.roomOfflineShort,
      RoomBlock.unsupported => l.roomUnsupportedShort,
    };

/// Why an agent can't join, as a sentence naming it (under the roster chips).
String roomBlockText(AppLocalizations l, RoomBlock b, String name) => switch (b) {
      RoomBlock.offline => l.roomOffline(name),
      RoomBlock.unsupported => l.roomUnsupported(name),
    };

final _uuid = RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}');

/// The server's refusal of a room or a change to it, agent ids written as names; [fallback] when it gave none.
String roomRefusalText(AppLocalizations l, String? message, String? Function(String agentId)? nameOf,
    {String? fallback}) {
  final m = message?.trim() ?? '';
  if (m.isEmpty) return fallback ?? l.roomRefusedFallback;
  return m.replaceAllMapped(_uuid, (x) => nameOf?.call(x[0]!) ?? x[0]!);
}

/// A new conversation's agents as chips (design §5.11): one is the agent choice, several are removable, "+" adds.
class RosterChips extends StatelessWidget {
  const RosterChips({
    super.key,
    required this.roster,
    required this.onRemove,
    this.onPick,
    this.onAdd,
    this.flagged = const {},
  });
  final List<Agent> roster;
  final ValueChanged<Agent> onRemove;
  final VoidCallback? onPick;

  /// Null hides "+" (no agent chosen yet, or the roster is full).
  final VoidCallback? onAdd;

  /// Agents that can't join as things stand: their chip carries a warning glyph.
  final Set<String> flagged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    Widget avatar(Agent a) =>
        AgentAvatar(iconUrl: a.iconUrl, runtime: a.runtime, name: a.label, size: 16, showDot: false);
    // A 34 pt chip inside a 44 pt target.
    Widget chip(
            {Key? key, required Widget child, required VoidCallback? onTap, required String label, bool warn = false}) =>
        Semantics(
          key: key,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Container(
                constraints: const BoxConstraints(minHeight: 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: warn ? p.error : p.border),
                ),
                child: child,
              ),
            ),
          ),
        );
    final one = roster.isEmpty || (roster.length == 1 && onPick != null);
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, children: [
      if (one)
        chip(
          onTap: onPick,
          label: roster.isEmpty ? l.chooseAgent : roster.first.label,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (roster.isNotEmpty) avatar(roster.first),
            const SizedBox(width: 6),
            Flexible(
              child: Text(roster.isEmpty ? l.chooseAgent : roster.first.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ),
            const SizedBox(width: 4),
            Icon(AppIcons.unfoldMore, size: 16, color: p.tertiary),
          ]),
        )
      else
        for (final a in roster)
          chip(
            key: ValueKey('chip:${a.id}'),
            onTap: () => onRemove(a),
            label: l.removeAgentNamed(a.label),
            warn: flagged.contains(a.id),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              avatar(a),
              const SizedBox(width: 6),
              Flexible(
                child: Text(a.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ),
              if (flagged.contains(a.id)) ...[
                const SizedBox(width: 4),
                Icon(AppIcons.warningAmberRounded, size: 14, color: p.error),
              ],
              const SizedBox(width: 4),
              Icon(AppIcons.close, size: 14, color: p.tertiary),
            ]),
          ),
      if (onAdd != null)
        IconButton(
          tooltip: l.addAgentToRoom,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: onAdd,
          icon: Icon(AppIcons.add, size: 18, color: p.secondary),
        ),
    ]);
  }
}

/// What keeps the chosen agents from starting a conversation together, one line each.
class RosterProblems extends StatelessWidget {
  const RosterProblems({super.key, required this.lines});
  final List<String> lines;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final t in lines)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 2, 10, 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(AppIcons.warningAmberRounded, size: 14, color: p.error),
            ),
            const SizedBox(width: 6),
            Expanded(child: Text(t, style: TextStyle(fontSize: 13, color: p.secondary))),
          ]),
        ),
    ]);
  }
}

/// The roster's blocks, by agent id (only agents that can't join); empty for a single agent.
Map<String, RoomBlock> rosterBlocks(List<Agent> roster, List<Machine>? machines) => roster.length < 2
    ? const {}
    : {
        for (final a in roster) a.id: ?roomBlock(a, machines),
      };
