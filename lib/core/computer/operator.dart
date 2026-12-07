import '../api/computers.dart';
import 'viewer_session.dart';

/// Who is operating a Computer, as the status line names it (mobile-computer-viewer.md §2.4).
enum OperatorKind {
  /// An agent session holds the lease.
  agent,

  /// A member took over from the console.
  member,

  /// This member took over, on another device: the desktop knows them only as `console:<userId>`.
  youElsewhere,

  /// The machine's own user paused it.
  local,

  /// Stopped from the console (`stoppedAt`).
  stopped,

  /// Nobody holds it.
  idle,
}

class ComputerOperator {
  const ComputerOperator(this.kind, [this.name]);
  final OperatorKind kind;

  /// The agent's or member's name; null when it cannot be resolved (the screen says "an agent" / "a member").
  final String? name;

  @override
  bool operator ==(Object other) => other is ComputerOperator && other.kind == kind && other.name == name;
  @override
  int get hashCode => Object.hash(kind, name);
  @override
  String toString() => 'ComputerOperator($kind, $name)';
}

const _consolePrefix = 'console:';

/// Resolves the raw identities a desktop reports, from the live [status] when watching and else the [computer] row.
ComputerOperator resolveOperator({
  ViewerStatus? status,
  Computer? computer,
  String? desktop,
  Map<String, String> agentNames = const {},
  Map<String, String> memberNames = const {},
  String? selfUserId,
}) {
  if (computer?.stoppedAt != null) {
    return ComputerOperator(OperatorKind.stopped, _member(computer!.stoppedByUserId, memberNames));
  }
  if (status != null) {
    if (status.inControl) return const ComputerOperator(OperatorKind.youElsewhere);
    final by = status.paused?.by;
    if (status.paused != null) {
      if (by == null || !by.startsWith(_consolePrefix)) return const ComputerOperator(OperatorKind.local);
      final userId = by.substring(_consolePrefix.length);
      if (userId == selfUserId) return const ComputerOperator(OperatorKind.youElsewhere);
      return ComputerOperator(OperatorKind.member, memberNames[userId]);
    }
    final agentId = status.leaseAgentId;
    if (agentId != null) {
      return ComputerOperator(OperatorKind.agent, agentNames[agentId] ?? _leaseOf(computer, desktop)?.agentName);
    }
    return const ComputerOperator(OperatorKind.idle);
  }
  if (computer == null) return const ComputerOperator(OperatorKind.idle);
  if (computer.status == 'human_in_control') return const ComputerOperator(OperatorKind.member);
  if (computer.status == 'paused') return const ComputerOperator(OperatorKind.local);
  final lease = _leaseOf(computer, desktop);
  if (lease != null) return ComputerOperator(OperatorKind.agent, agentNames[lease.agentId] ?? lease.agentName);
  return const ComputerOperator(OperatorKind.idle);
}

ComputerLease? _leaseOf(Computer? computer, String? desktop) {
  if (computer == null) return null;
  if (desktop != null && desktop != 'main') {
    return computer.desktops?.where((d) => d.id == desktop).firstOrNull?.lease;
  }
  return computer.lease;
}

String? _member(String? userId, Map<String, String> names) => userId == null ? null : names[userId];
