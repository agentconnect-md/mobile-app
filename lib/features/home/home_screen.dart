import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../core/auth/native.dart';
import '../../core/coordinator.dart' show RoomBlock, roomCap;
import '../../core/org_data.dart';
import '../../core/read_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../approvals/approval_card.dart';
import '../artifacts/artifacts_page.dart';
import '../chat/agent_picker.dart';
import '../chat/new_room.dart';
import '../infra/infra_screen.dart';
import '../nav.dart';
import '../schedules/schedule_detail_screen.dart';
import '../schedules/schedule_row.dart';
import '../schedules/schedules_screen.dart';
import '../settings/org_switcher.dart';
import '../sessions/access_notice.dart';
import '../sessions/session_tile.dart';
import '../../ui/icons.dart';
import '../../ui/platform.dart';
import '../../ui/adaptive.dart';
import '../../ui/desktop_keys.dart';

/// Header · greeting · approvals waiting · ask box · stats · recent sessions ·
/// offline daemons.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onTab});

  /// Switches the shell tab (2 Sessions, 3 Infra on the Mac).
  final ValueChanged<int> onTab;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _ask = TextEditingController();
  String? _agentId;

  void _openInfra() {
    if (isMacOS) {
      widget.onTab(3);
    } else {
      push<void>(context, const InfraScreen());
    }
  }

  /// Agents added beside the agent choice, in pick order (design §5.11).
  final List<String> _members = [];

  @override
  void initState() {
    super.initState();
    _ask.addListener(() => setState(() {}));
    if (kDebugMode) _debugOpen();
  }

  /// Debug builds only (`-acDebugOpen 1`): open a recent conversation for screenshots.
  Future<void> _debugOpen() async {
    final n = await Native.debugOpen();
    if (n == null || n < 1) return;
    for (var i = 0; i < 40; i++) {
      if (!mounted) return;
      final recent = AppScope.read(context).orgData?.recent;
      if (recent != null && recent.length >= n) {
        openConversation(context, recent[n - 1]);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  @override
  void dispose() {
    _ask.dispose();
    _artifactsRefresh.dispose();
    super.dispose();
  }

  Agent? _agent(List<Agent> agents) {
    for (final a in agents) {
      if (a.id == _agentId) return a;
    }
    // Default: the built-in general agent, else the first online one.
    for (final a in agents) {
      if (a.builtin && a.health == AgentHealth.online) return a;
    }
    for (final a in agents) {
      if (a.health == AgentHealth.online) return a;
    }
    return agents.isEmpty ? null : agents.first;
  }

  /// Pull to refresh reads Recent artifacts again too.
  final _artifactsRefresh = ArtifactsRefresh();

  Future<void> _refresh() async {
    final app = AppScope.read(context);
    await Future.wait([
      _artifactsRefresh.run(),
      if (app.orgData != null) app.orgData!.refresh(),
      if (app.approvals != null) app.approvals!.refresh(silent: true),
    ]);
  }

  /// The agent choice, then the agents added beside it.
  List<Agent> _roster(List<Agent> agents, Agent? agent) => [
        ?agent,
        for (final id in _members)
          if (id != agent?.id) ?agents.where((a) => a.id == id).firstOrNull,
      ];

  /// Removing the first chip makes the next one the primary.
  void _remove(Agent a, Agent? primary) => setState(() {
        if (a.id == primary?.id && _members.isNotEmpty) {
          _agentId = _members.removeAt(0);
        } else {
          _members.remove(a.id);
        }
      });

  void _send(List<Agent> roster) {
    final t = _ask.text.trim();
    if (roster.isEmpty || t.isEmpty) return;
    _ask.clear();
    FocusScope.of(context).unfocus();
    if (roster.length > 1) {
      setState(_members.clear);
      openNewRoom(context, roster, firstMessage: t);
    } else {
      openNewChat(context, roster.first, firstMessage: t);
    }
  }

  String _greeting(AppLocalizations l, String name) {
    final first = name.trim().split(RegExp(r'\s+')).first;
    final part = greetingPart(DateTime.now());
    if (first.isEmpty) {
      return switch (part) {
        'morning' => l.greetMorningPlain,
        'afternoon' => l.greetAfternoonPlain,
        _ => l.greetEveningPlain,
      };
    }
    return switch (part) {
      'morning' => l.greetMorning(first),
      'afternoon' => l.greetAfternoon(first),
      _ => l.greetEvening(first),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final data = app.orgData;
    final approvals = app.approvals;
    final acc = app.current!;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 16,
        // The Mac's sidebar already names the organization (and holds
        // appearance and Settings): the bar is the destination's title.
        title: isMacOS
            ? rootTitle(l.tabHome)
            : Row(children: [
                const BrandMark(size: 22),
                const SizedBox(width: 4),
                // The organization name opens the switcher (agentconnect `mobile-devices-qr-login.md` §6.3).
                Flexible(
                  child: Semantics(
                    button: true,
                    label: l.switchOrganization,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showOrgSwitcher(context),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(
                              child: Text(acc.orgName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(width: 4),
                            Icon(AppIcons.expandMore, size: 18, color: p.secondary),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
        actions: [
          ListenableBuilder(
            listenable: approvals ?? ValueNotifier(0),
            builder: (context, _) {
              final n = approvals?.pendingCount ?? 0;
              return IconButton(
                tooltip: l.approvalsTooltip,
                onPressed: () => openApprovals(context),
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: Icon(AppIcons.shieldOutlined),
                ),
              );
            },
          ),
          if (!isMacOS)
            IconButton(
              tooltip: l.switchAppearance,
              onPressed: () => app.toggleTheme(Theme.of(context).brightness),
              icon: Icon(Theme.of(context).brightness == Brightness.dark
                  ? AppIcons.lightModeOutlined
                  : AppIcons.darkModeOutlined),
            ),
          if (isMacOS)
            const SizedBox(width: 8)
          else
          Padding(
            padding: const EdgeInsets.only(right: 12, left: 2),
            child: Semantics(
              button: true,
              label: l.accountMenu,
              child: InkResponse(
                onTap: () => openSettings(context),
                radius: 22,
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: p.brandSoft,
                  child: Text(initials(acc.userName),
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600, color: p.brandText)),
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([data, approvals, app.reads]),
        builder: (context, _) {
          final agents = chatAgents(data?.agents);
          final agent = _agent(agents);
          final roster = _roster(agents, agent);
          final blocks = rosterBlocks(roster, data?.machines);
          final pending = (approvals?.pending ?? const [])
              .where((a) => !(approvals?.dismissedOnHome.contains(a.id) ?? false))
              .toList();
          // My chats (the member's own web chats, as the console's Home) or
          // All; unread first within what was loaded, as the console does.
          final mine = app.recentScope == RecentScope.mine && acc.userId.isNotEmpty;
          final source = mine ? data?.myChats : data?.recent;
          final sourceError = mine ? data?.myChatsError : data?.recentError;
          final unread = data?.unread ?? (Conversation c) => false;
          final recent = unreadFirst(source ?? const <Conversation>[], unread).take(3).toList();
          final offline = data?.offlineMachines ?? const <Machine>[];
          return RefreshIndicator.adaptive(
            onRefresh: _refresh,
            child: ListView(
              padding: readablePadding(context, const EdgeInsets.fromLTRB(16, 18, 16, 24)),
              children: [
                Text(_greeting(l, acc.userName),
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                if (pending.isNotEmpty) ...[
                  SectionHeader(
                    l.needsApproval,
                    leading: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(AppIcons.shieldOutlined, size: 16, color: p.paused),
                    ]),
                    action: l.all,
                    onAction: () => openApprovals(context),
                  ),
                  ApprovalCard(
                    key: ValueKey(pending.first.id),
                    approval: pending.first,
                    controller: approvals!,
                    onOpenSession: () => openSession(context, sessionOfApproval(pending.first)),
                    onDismiss: () => setState(() => approvals.dismissedOnHome.add(pending.first.id)),
                  ),
                  if (pending.length > 1)
                    Center(
                      child: TextButton(
                        onPressed: () => openApprovals(context),
                        child: Text(l.moreWaiting(pending.length - 1)),
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                _AskBox(
                  controller: _ask,
                  roster: roster,
                  blocks: blocks,
                  onPick: () async {
                    final a = await pickAgent(context, selectedId: agent?.id);
                    if (a != null) setState(() => _agentId = a.id);
                  },
                  onAdd: agent == null || roster.length >= roomCap
                      ? null
                      : () async {
                          final a = await pickAgent(context, roster: [for (final r in roster) r.id]);
                          if (a != null && mounted) setState(() => _members.add(a.id));
                        },
                  onRemove: (a) => _remove(a, agent),
                  onSend: () => _send(roster),
                ),
                const SizedBox(height: 12),
                _Stats(data: data),
                SectionHeader(l.recentSessions, action: l.all, onAction: () => widget.onTab(2)),
                if (acc.userId.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: Segmented<RecentScope>(
                          items: [(RecentScope.mine, l.recentMine), (RecentScope.all, l.recentAll)],
                          value: app.recentScope,
                          onChanged: app.setRecentScope,
                        ),
                      ),
                    ),
                  ),
                if (source == null && sourceError == null)
                  const Padding(
                      padding: EdgeInsets.all(24), child: Center(child: Spinner()))
                else if (recent.isEmpty)
                  AppCard(
                    child: Text(
                        sourceError != null
                            ? l.convErrorTitle
                            : mine
                                ? l.noMyChats
                                : l.noRecentSessions,
                        style: TextStyle(color: p.secondary)),
                  )
                else
                  GroupCard(children: [
                    for (final c in recent)
                      SessionTile(
                          conversation: c, unread: unread(c), onTap: () => openConversation(context, c)),
                  ]),
                // About the org-wide list only: the member's own web chats have no access checks.
                if (!mine && data?.degraded == true)
                  for (final line in accessNoticeLines(l, data!.accessIssues))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(line, style: TextStyle(color: p.paused, fontSize: 13)),
                    ),
                // Keep the quick links to recent artifacts on phones.
                if (!isMacOS) ArtifactsEnabled(builder: (_) => RecentArtifacts(refresh: _artifactsRefresh)),
                if (data?.schedules != null) ...[
                  SectionHeader(l.schedulesTitle,
                      action: l.all, onAction: () => push(context, const SchedulesScreen())),
                  _UpcomingSchedules(data: data!),
                ],
                if (!isMacOS || offline.isNotEmpty)
                  SectionHeader(l.infraSection, action: l.details, onAction: _openInfra),
                if (offline.isNotEmpty)
                  AppCard(
                    onTap: _openInfra,
                    child: Row(children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                            color: p.errorSoft, borderRadius: BorderRadius.circular(8)),
                        child: Icon(AppIcons.warningAmberRounded, color: p.error, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(l.daemonsOffline(offline.length),
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                          Text(
                              l.daemonsOfflineBody(
                                  offline.length, offline.map((m) => m.name).join(', ')),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: p.secondary)),
                        ]),
                      ),
                      Icon(AppIcons.chevronRight, color: p.tertiary),
                    ]),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final a = parts.first.characters.first;
  final b = parts.length > 1 ? parts.last.characters.first : '';
  return (a + b).toUpperCase();
}

class _AskBox extends StatelessWidget {
  const _AskBox({
    required this.controller,
    required this.roster,
    required this.blocks,
    required this.onPick,
    required this.onAdd,
    required this.onRemove,
    required this.onSend,
  });
  final TextEditingController controller;
  final List<Agent> roster;

  /// Agents of a multi-agent roster that can't join, by id: sending waits until they can or are removed.
  final Map<String, RoomBlock> blocks;
  final VoidCallback onPick;
  final VoidCallback? onAdd;
  final ValueChanged<Agent> onRemove;
  final VoidCallback onSend;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final agent = roster.firstOrNull;
    final canSend = agent != null && blocks.isEmpty && controller.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
        boxShadow: [BoxShadow(color: p.shadow, blurRadius: 3, offset: const Offset(0, 1))],
      ),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // The Mac: Return sends, Shift-Return is a new line.
        sendOnReturn(
          text: controller,
          onSend: onSend,
          child: TextField(
            controller: controller,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: agent == null
                  ? l.askAnyAgent
                  : roster.length > 1
                      ? l.askAgents(roster.length)
                      : l.askAgent(agent.label),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            ),
          ),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          const SizedBox(width: 6),
          Expanded(
            child: RosterChips(
                roster: roster, onPick: onPick, onAdd: onAdd, onRemove: onRemove, flagged: {...blocks.keys}),
          ),
          Padding(padding: const EdgeInsets.only(bottom: 2), child: SendButton(enabled: canSend, onPressed: onSend)),
        ]),
        if (blocks.isNotEmpty)
          RosterProblems(lines: [
            for (final a in roster)
              if (blocks[a.id] case final b?) roomBlockText(l, b, a.label),
          ]),
      ]),
    );
  }
}

/// Square magenta send button (arrow up).
class SendButton extends StatelessWidget {
  const SendButton({super.key, required this.enabled, required this.onPressed});
  final bool enabled;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Semantics(
      button: true,
      enabled: enabled,
      label: l.send,
      child: Material(
        color: enabled ? p.accent : p.accent.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: enabled
              ? () {
                  Haptics.light();
                  onPressed();
                }
              : null,
          child: SizedBox(
              width: 40, height: 40, child: Icon(AppIcons.arrowUpward, color: Colors.white, size: 20)),
        ),
      ),
    );
  }
}

/// The next few scheduled runs, soonest first.
class _UpcomingSchedules extends StatelessWidget {
  const _UpcomingSchedules({required this.data});
  final OrgData data;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final all = data.schedules ?? const [];
    final upcoming = [
      for (final s in all)
        if (ScheduleReading(s).next case final next?) (s, next),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    if (upcoming.isEmpty) {
      return AppCard(
        child: Text(all.isEmpty ? l.schedulesEmptyTitle : l.schedulesNoUpcoming,
            style: TextStyle(color: p.secondary)),
      );
    }
    return GroupCard(children: [
      for (final (s, _) in upcoming.take(3))
        ScheduleRow(
          schedule: s,
          agent: s.agentId == null ? null : data.agent(s.agentId!),
          onTap: () => push(context, ScheduleDetailScreen(schedule: s)),
        ),
    ]);
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.data});
  final OrgData? data;

  static const _labelStyle = TextStyle(fontSize: 12);
  static const _bigStyle = TextStyle(fontSize: 20, fontWeight: FontWeight.w600);
  static const _smallStyle = TextStyle(fontSize: 14);

  /// Whether every word of [labels] and every [values] fits on one line of a tile [width] wide; larger text that
  /// would break a word ("Daemon / s up") stacks the tiles instead.
  static bool _fits(BuildContext context, double width, List<String> labels, List<String> values) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    double w(String text, TextStyle style) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = tp.width;
      tp.dispose();
      return width;
    }

    return labels.every((l) => l.split(RegExp(r'\s+')).every((word) => w(word, _labelStyle) <= width)) &&
        values.every((v) => w(v, _bigStyle) <= width);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final d = data;
    final agents = d?.agents;
    final machines = d?.fleet;
    final tiles = <(String, String, String?)>[
      (l.agentsOnline, agents == null ? '–' : '${d!.agentsOnline}', agents == null ? null : '/${agents.length}'),
      (l.runningNow, d?.recent == null ? '–' : '${d!.runningNow}', null),
      (l.daemonsUp, machines == null ? '–' : '${d!.machinesUp}', machines == null ? null : '/${machines.length}'),
    ];
    Widget value(String big, String? small) => Text.rich(TextSpan(children: [
          TextSpan(text: big, style: _bigStyle.copyWith(color: p.ink)),
          if (small != null) TextSpan(text: small, style: _smallStyle.copyWith(color: p.tertiary)),
        ]));
    Widget column((String, String, String?) t) => Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.$1, style: _labelStyle.copyWith(color: p.secondary)),
              const SizedBox(height: 4),
              value(t.$2, t.$3),
            ]),
          ),
        );
    // Stacked: the label leads and wraps between words, the figure trails.
    Widget row((String, String, String?) t) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: Text(t.$1, style: _labelStyle.copyWith(color: p.secondary))),
            const SizedBox(width: 12),
            value(t.$2, t.$3),
          ]),
        );
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: LayoutBuilder(builder: (context, box) {
        // Each of the three tiles: a third of the card less the two dividers and its 12 pt sides.
        final tile = (box.maxWidth - 2) / 3 - 24;
        final side = _fits(context, tile, [for (final t in tiles) t.$1], [for (final t in tiles) '${t.$2}${t.$3 ?? ''}']);
        if (!side) {
          return Column(children: [
            for (final (i, t) in tiles.indexed) ...[
              if (i > 0) Divider(height: 1, color: p.hairline),
              row(t),
            ],
          ]);
        }
        return IntrinsicHeight(
          child: Row(children: [
            column(tiles[0]),
            VerticalDivider(width: 1, color: p.hairline),
            column(tiles[1]),
            VerticalDivider(width: 1, color: p.hairline),
            column(tiles[2]),
          ]),
        );
      }),
    );
  }
}
