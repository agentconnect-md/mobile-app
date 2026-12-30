import 'agent_mcp.dart';
import 'models.dart';
import 'runtime_catalog.dart';

// Where an agent can move, by the server's own rules (agentconnect `PUT /agents/{id}/daemon`). The server still has the
// last word: it knows things the app does not, such as skills and organization secrets.

/// A daemon that takes part in moving an agent, as the target or as the one it leaves.
const agentMoveFeature = 'agent-move-v1';

/// A group of daemons (`GET /member-sets`): any one of them runs the agents placed on it.
class DaemonGroup {
  const DaemonGroup({required this.id, required this.name, this.daemonIds = const {}});
  final String id;
  final String name;
  final Set<String> daemonIds;

  static List<DaemonGroup> listFromJson(dynamic j) => [
        for (final m in asList(j).map(asMap))
          if ((asStr(m['setId']) ?? '').isNotEmpty)
            DaemonGroup(
                id: asStr(m['setId'])!,
                name: asStr(m['name']) ?? '',
                daemonIds: asList(m['memberDaemonIds']).whereType<String>().toSet()),
      ];
}

/// One daemon with what decides whether it can take an agent.
class DaemonFacts {
  const DaemonFacts({required this.machine, this.report = const DaemonReport(), this.full = false, this.canMove = true});
  final Machine machine;
  final DaemonReport report;

  /// It holds as many agents as it is set to.
  final bool full;

  /// Its version can move agents; also true while that is not known.
  final bool canMove;

  bool get online => machine.status == 'ready';

  /// [features]: by daemon id from the capabilities read; null when that read failed.
  static List<DaemonFacts> listFromJson(dynamic j, Map<String, Set<String>>? features) => [
        for (final row in asList(j))
          if ((asStr(asMap(row)['daemonId']) ?? '').isNotEmpty) DaemonFacts._of(asMap(row), features),
      ];

  factory DaemonFacts._of(Map<String, dynamic> m, Map<String, Set<String>>? features) {
    final machine = Machine.fromJson(m);
    final known = features?[machine.id] ?? (machine.features.isEmpty ? null : machine.features);
    final agents = asMap(m['load'])['agents'], max = m['maxAgents'];
    return DaemonFacts(
      machine: machine,
      report: DaemonReport.fromJson(m),
      full: agents is num && max is num && max > 0 && agents >= max,
      canMove: known?.contains(agentMoveFeature) ?? true,
    );
  }
}

enum MoveKind { cloud, group, daemon }

/// Why a target can't take the agent now.
enum MoveBlock {
  approval,
  offline,
  outdated,

  /// No daemon of the group, or of Cloud, is online.
  noneOnline,
  emptyGroup,

  /// The agent's memory is kept on its daemon, which a group or Cloud can't have.
  memory,
  runtime,
  model,
  mcp,
  full,
}

class MoveTarget {
  const MoveTarget({required this.kind, this.id = '', this.name = '', this.daemons = 0, this.block, this.blockedBy});
  final MoveKind kind;

  /// The daemon's or the group's id; Cloud has none.
  final String id;
  final String name;

  /// How many daemons a group has.
  final int daemons;
  final MoveBlock? block;

  /// The runtime, model or MCP server [block] is about.
  final String? blockedBy;

  /// Tells targets apart; see [placeOf].
  String get place => switch (kind) {
        MoveKind.cloud => 'cloud',
        MoveKind.group => 'group:$id',
        MoveKind.daemon => 'daemon:$id',
      };

  /// What the server is told. Never `force`: with the old daemon still running, two copies would answer.
  Map<String, Object?> get body => switch (kind) {
        MoveKind.cloud => {'placementKind': 'pool'},
        MoveKind.group => {'placementKind': 'set', 'setId': id},
        MoveKind.daemon => {'placementKind': 'daemon', 'daemonId': id},
      };
}

/// Where [a] is, as a [MoveTarget.place]; null when it is nowhere. Cloud is a group that is in no organization's list.
String? placeOf(Agent a, List<DaemonGroup> groups) {
  if (a.placementKind == 'pool') return 'cloud';
  if (a.placementKind == 'set') return groups.any((g) => g.id == a.setId) ? 'group:${a.setId}' : 'cloud';
  return a.daemonId == null ? null : 'daemon:${a.daemonId}';
}

/// Everything [a] could move to: Cloud when its daemons are visible, groups, then daemons, usable ones first.
List<MoveTarget> moveTargets(Agent a,
    {required List<DaemonFacts> daemons, List<DaemonGroup> groups = const [], List<McpProvider> providers = const []}) {
  final source = daemons.where((d) => d.machine.id == a.daemonId).firstOrNull;
  final orgServers = {for (final p in providers) p.name};

  (MoveBlock, String?)? why(DaemonFacts d) {
    if (d.machine.notApproved) return (MoveBlock.approval, null);
    if (!d.online) return (MoveBlock.offline, null);
    if (!d.canMove) return (MoveBlock.outdated, null);
    final profiles = d.report.profiles;
    final profile = profiles.where((p) => p.runtime == a.runtime).firstOrNull;
    if (profiles.isNotEmpty && profile == null) return (MoveBlock.runtime, a.runtime);
    if (a.model != null &&
        profile != null &&
        !profile.modelsCached &&
        profile.models.isNotEmpty &&
        !profile.models.contains(a.model)) {
      return (MoveBlock.model, a.model);
    }
    for (final name in a.mcpServers ?? const <String>[]) {
      final own = d.report.mcpServers[name];
      if (own == null && !orgServers.contains(name)) {
        // One this member can't see may still be the organization's; one on the old daemon only stays there.
        if (source?.report.mcpServers.containsKey(name) ?? false) return (MoveBlock.mcp, name);
        continue;
      }
      if (profile != null && !profile.takesMcp(own ?? 'http')) return (MoveBlock.mcp, name);
    }
    return d.full ? (MoveBlock.full, null) : null;
  }

  // Any one daemon that can take it is enough; when none can, the first one's reason.
  (MoveBlock, String?)? whyAll(Iterable<DaemonFacts> members) {
    final online = members.where((d) => d.online && !d.machine.notApproved);
    if (online.isEmpty) return (MoveBlock.noneOnline, null);
    if (a.memoryOnDaemon) return (MoveBlock.memory, null);
    final reasons = [for (final d in online) why(d)];
    return reasons.contains(null) ? null : reasons.first;
  }

  final here = placeOf(a, groups);
  MoveTarget target(MoveKind kind, (MoveBlock, String?)? w, {String id = '', String name = '', int daemons = 0}) {
    final t = MoveTarget(kind: kind, id: id, name: name, daemons: daemons, block: w?.$1, blockedBy: w?.$2);
    // Where it is already is shown, not judged.
    return t.place == here ? MoveTarget(kind: kind, id: id, name: name, daemons: daemons) : t;
  }

  final cloud = daemons.where((d) => d.machine.cloud).toList();
  int byName(MoveTarget x, MoveTarget y) => x.name.toLowerCase().compareTo(y.name.toLowerCase());
  int usable(MoveTarget t) => t.block == null ? 0 : 1;
  int order(MoveTarget x, MoveTarget y) => usable(x) != usable(y) ? usable(x) - usable(y) : byName(x, y);
  return [
    if (cloud.isNotEmpty || here == 'cloud') target(MoveKind.cloud, whyAll(cloud)),
    ...[
      for (final g in groups)
        target(
            MoveKind.group,
            g.daemonIds.isEmpty
                ? (MoveBlock.emptyGroup, null)
                : whyAll(daemons.where((d) => g.daemonIds.contains(d.machine.id))),
            id: g.id,
            name: g.name,
            daemons: g.daemonIds.length),
    ]..sort(order),
    ...[
      for (final d in daemons)
        if (!d.machine.cloud) target(MoveKind.daemon, why(d), id: d.machine.id, name: d.machine.name),
    ]..sort(order),
  ];
}

/// Why [a] can't leave the daemon it is on: that one takes part in the move. Null when it can, or when its daemon is
/// not visible or is one of a group.
MoveBlock? leaveBlock(Agent a, List<DaemonFacts> daemons) {
  if (a.placementKind == 'pool' || a.placementKind == 'set') return null;
  final d = daemons.where((d) => d.machine.id == a.daemonId).firstOrNull;
  if (d == null) return null;
  return !d.online ? MoveBlock.offline : (d.canMove ? null : MoveBlock.outdated);
}
