import 'models.dart';

/// The agent's Computers (`computerUse` on `GET /agents`): the ones granted to it, and whether it takes a managed one from the pool.
class AgentComputers {
  const AgentComputers({this.computerIds = const [], this.managed = false});
  final List<String> computerIds;
  final bool managed;
  bool get any => computerIds.isNotEmpty || managed;

  static AgentComputers? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final ids = asList(m['computers']).whereType<String>().toList();
    final managed = m['managed'] is Map;
    if (ids.isEmpty && !managed) return null;
    return AgentComputers(computerIds: ids, managed: managed);
  }
}

/// Who holds a desktop's control lease (`ComputerDto.lease`).
class ComputerLease {
  const ComputerLease({required this.agentId, required this.sessionId, this.agentName});
  final String agentId;
  final String sessionId;
  final String? agentName;

  static ComputerLease? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final agentId = asStr(m['agentId']);
    if (agentId == null) return null;
    return ComputerLease(agentId: agentId, sessionId: asStr(m['sessionId']) ?? '', agentName: asStr(m['agentName']));
  }
}

/// One agent desktop on a Computer with per-agent desktops (computer-use.md §3.9).
class ComputerDesktop {
  const ComputerDesktop({required this.id, required this.agentId, required this.status, this.lease});
  final String id;
  final String agentId;
  final String status;
  final ComputerLease? lease;

  static ComputerDesktop? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    if (id == null) return null;
    return ComputerDesktop(
      id: id,
      agentId: asStr(m['agentId']) ?? '',
      status: asStr(m['status']) ?? 'offline',
      lease: ComputerLease.fromJson(m['lease']),
    );
  }
}

/// A Computer as `GET /computers/{id}` reads it, with only what watching needs.
class Computer {
  const Computer({
    required this.id,
    required this.name,
    required this.status,
    this.kind,
    this.allocation,
    this.ownerAgentId,
    this.poolSessionId,
    this.lease,
    this.desktops,
    this.stoppedAt,
    this.stoppedByUserId,
  });
  final String id;
  final String name;

  /// online, offline, locked, paused, human_in_control, busy, sleeping or revoked.
  final String status;

  /// `self_hosted` or `managed`.
  final String? kind;

  /// A managed computer's allocation: `per-agent`, `ephemeral` or `manual`.
  final String? allocation;
  final String? ownerAgentId;
  final String? poolSessionId;
  final ComputerLease? lease;

  /// Its agent desktops; null while agents share one desktop.
  final List<ComputerDesktop>? desktops;
  final DateTime? stoppedAt;
  final String? stoppedByUserId;

  /// Nothing to watch: the desktop is not connected, asleep or revoked.
  bool get watchable => status != 'offline' && status != 'revoked' && status != 'sleeping';

  /// The agent desktop of [agentId], if this Computer gives agents their own.
  ComputerDesktop? desktopOf(String? agentId) =>
      agentId == null ? null : desktops?.where((d) => d.agentId == agentId).firstOrNull;

  static Computer? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    if (id == null) return null;
    return Computer(
      id: id,
      name: asStr(m['name']) ?? '',
      status: asStr(m['status']) ?? 'offline',
      kind: asStr(m['kind']),
      allocation: asStr(m['allocation']),
      ownerAgentId: asStr(m['ownerAgentId']),
      poolSessionId: asStr(m['poolSessionId']),
      lease: ComputerLease.fromJson(m['lease']),
      desktops: m['desktops'] is List
          ? asList(m['desktops']).map(ComputerDesktop.fromJson).whereType<ComputerDesktop>().toList()
          : null,
      stoppedAt: asDate(m['stoppedAt']),
      stoppedByUserId: asStr(m['stoppedByUserId']),
    );
  }

  /// The pool computers that belong to [agentId] in this session, as the console's dock picks them.
  static List<Computer> managedOf(Iterable<Computer> all, String agentId, String? sessionId) => all
      .where((c) =>
          c.ownerAgentId == agentId &&
          (c.allocation == 'per-agent' || (c.allocation == 'ephemeral' && sessionId != null && c.poolSessionId == sessionId)))
      .toList();
}

/// A short-lived viewer credential (`POST /computers/{id}/viewer?mode=view`). The token is a secret: memory only, never logged.
class ViewerGrant {
  const ViewerGrant({
    required this.token,
    required this.expiresInMs,
    required this.mode,
    required this.relays,
    this.stunUrls = const [],
    this.iceServers = const [],
    this.directMedia = true,
  });
  final String token;
  final int expiresInMs;
  final String mode;
  final List<String> relays;
  final List<String> stunUrls;
  final List<Map<String, dynamic>> iceServers;
  final bool directMedia;

  static ViewerGrant fromJson(dynamic j) {
    final m = asMap(j);
    final token = asStr(m['token']);
    if (token == null || token.isEmpty) throw const FormatException('viewer grant');
    final ms = m['expiresInMs'];
    return ViewerGrant(
      token: token,
      expiresInMs: ms is num ? ms.toInt() : 0,
      mode: asStr(m['mode']) ?? 'view',
      relays: asList(m['relays']).whereType<String>().toList(),
      stunUrls: asList(m['stunUrls']).whereType<String>().toList(),
      iceServers: asList(m['iceServers']).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList(),
      directMedia: m['directMedia'] != false,
    );
  }

  @override
  String toString() => 'ViewerGrant(${relays.length} relays)';
}

/// A member of the organization (`GET /members`), for naming who took over a Computer.
class Member {
  const Member({required this.userId, this.name, this.email});
  final String userId;
  final String? name;
  final String? email;
  String? get label => (name != null && name!.isNotEmpty) ? name : email;

  static Member? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['userId']);
    if (id == null) return null;
    return Member(userId: id, name: asStr(m['name']), email: asStr(m['email']));
  }
}
