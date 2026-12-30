import 'package:flutter/foundation.dart';

import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/api/runtime_catalog.dart';
import '../../core/coordinator.dart';
import '../../core/org_data.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/errors.dart';

/// Reads and saves one agent for its page and editing sheets, and keeps the lists' copy of it up to date.
class AgentEditor extends ChangeNotifier {
  AgentEditor(this.client, this.orgId, this.agentId, {this.data});
  final ApiClient client;
  final String orgId;
  final String agentId;
  final OrgData? data;
  bool _disposed = false;

  /// The agent as last read or saved here; null until then.
  Agent? latest;

  /// Counts the answers to saves and moves.
  int _writes = 0;

  /// Reads the agent. A save or move answered meanwhile is newer than what this read may hold, so it stays.
  Future<Agent> read() async {
    final writes = _writes;
    final a = await client.agent(orgId, agentId);
    return writes == _writes ? _take(a) : latest!;
  }

  /// [read] for the page: a failure keeps what is shown.
  Future<void> refresh() async {
    try {
      await read();
    } catch (_) {}
  }

  /// Saves the [changes] made to [base]; see [ApiClient.updateAgent] for a change made meanwhile.
  Future<Agent> save(Agent base, Map<String, Object?> changes) async =>
      put(await client.updateAgent(orgId, agentId, changes, base: base.lastModifiedAt));

  /// The daemon that answers for [a]: its own, or an online one of its group or of Cloud. Null when none is visible.
  Machine? sourceOf(Agent a) {
    final machines = data?.machines;
    return machines == null ? null : capabilitySource(a, machines);
  }

  /// What [a] can choose from where it runs; empty when it runs nowhere.
  Future<DaemonReport> report(Agent a) async {
    final id = sourceOf(a)?.id ?? a.daemonId;
    return id == null ? const DaemonReport() : await client.daemonReport(orgId, id);
  }

  /// Takes the agent as a save or a move answered it.
  Agent put(Agent a) {
    _writes++;
    return _take(a);
  }

  Agent _take(Agent a) {
    latest = a;
    data?.putAgent(a);
    if (!_disposed) notifyListeners();
    return a;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Someone else changed the agent after it was read, or a change or move of it is under way: read it again.
bool isAgentConflict(Object e) => e is ApiException && e.status == 409;

/// Why a change to an agent was not saved. The person's edits are still in the sheet.
String agentEditError(AppLocalizations l, Object e) {
  if (e is ApiException) {
    if (e.status == 403 && (e.message?.contains('MCP provider') ?? false)) return l.mcpErrNoAccess;
    // Viewers get a 403 that also says "read-only", but signing in again would not help them.
    if (e.status == 403) {
      return e.readOnlyGrant && !(e.message?.contains('viewers') ?? false) ? l.readOnlyGrant : l.agentErrNoEdit;
    }
    if (e.status == 409) return e.code == ApiClient.agentChanged ? l.agentErrChanged : l.agentErrBusy;
    if (e.status == 400) return l.agentErrRefused;
  }
  return errorText(l, e);
}

/// When a change to [a] reaches its conversations.
String agentAppliesText(AppLocalizations l, Agent a) =>
    a.health == AgentHealth.offline ? l.agentAppliesOnline : l.agentAppliesNextTurn;
