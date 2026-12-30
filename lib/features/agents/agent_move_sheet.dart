import 'package:flutter/material.dart';

import '../../core/api/agent_mcp.dart';
import '../../core/api/agent_move.dart';
import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/adaptive.dart';
import '../../ui/errors.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'agent_console.dart';
import 'agent_editor.dart';
import 'agent_run_sheet.dart';
import 'choice_sheet.dart';
import 'edit_sheet.dart';

enum MoveState {
  idle,
  moving,

  /// Sent, and not known whether it happened. It is looked up, never sent again.
  unsure,
  done,
  failed,
}

/// One agent's move. The page holds it, so closing the sheet neither loses the result nor allows a second move.
class AgentMove extends ChangeNotifier {
  AgentMove(this.editor, {this.now = DateTime.now});
  final AgentEditor editor;
  final DateTime Function() now;

  MoveState state = MoveState.idle;
  MoveTarget? target;

  /// Why it failed; see [agentMoveError].
  Object? error;

  /// The last look at the agent while [MoveState.unsure] failed too.
  bool unread = false;
  bool checking = false;

  List<DaemonGroup> _groups = const [];
  DateTime? _sentAt;

  /// The server itself said the move broke off. Kept until a read shows where that left the agent.
  bool _brokeOff = false;
  bool _disposed = false;

  /// The server gives up long before this, so an agent still in its old place was not moved.
  static const _giveUp = Duration(minutes: 5);

  bool get busy => state == MoveState.moving || checking;

  /// Moves [from], as it was when [to] was chosen, unless it changed place since.
  Future<void> start(Agent from, MoveTarget to, List<DaemonGroup> groups) async {
    if (busy || state == MoveState.unsure) return;
    target = to;
    _groups = groups;
    _set(MoveState.moving);
    final Agent a;
    try {
      a = await editor.read();
    } catch (e) {
      return _fail(e); // nothing was sent
    }
    if (placeOf(a, groups) != placeOf(from, groups)) return _fail(const MovedElsewhere());
    _sentAt = now();
    _brokeOff = false;
    try {
      editor.put(await editor.client.moveAgent(editor.orgId, editor.agentId, to));
      _set(MoveState.done);
    } on ApiException catch (e) {
      final refused = e.status < 500 && e.status != 408 || e.code == 'ORG_STANDING_UNAVAILABLE';
      if (refused) return _fail(e);
      _brokeOff = e.status == 503 && _ownFailures.any((e.message ?? '').startsWith);
      await _look();
    } catch (_) {
      await _look();
    }
  }

  /// Looks again where the agent is after a move without an answer.
  Future<void> check() async {
    if (state != MoveState.unsure || checking) return;
    checking = true;
    _notify();
    await _look();
    checking = false;
    _notify();
  }

  /// How the server words a move it broke off ("target daemon bootstrap failed"). Any other 503 may be a gateway's,
  /// with the move still under way behind it.
  static const _ownFailures = [
    'source daemon cutover failed',
    'failed to record source coordinator retirement',
    'failed to release source session affinities',
    'failed to persist agent placement',
    'target bootstrap failed and target detach was not confirmed',
    'target daemon bootstrap failed',
    'target daemon repair failed',
    'agent definition did not stabilize',
    'agent placement changed during move',
    'agent registry definitions could not be',
  ];

  Future<void> _look() async {
    final Agent a;
    try {
      a = await editor.read();
    } catch (_) {
      unread = true;
      return _set(MoveState.unsure);
    }
    unread = false;
    final there = placeOf(a, _groups) == target!.place;
    if (there) return _brokeOff ? _fail(const MovedHalf()) : _set(MoveState.done);
    if (_brokeOff || now().difference(_sentAt!) > _giveUp) return _fail(const MoveFailed());
    _set(MoveState.unsure);
  }

  /// Forgets a result that was shown.
  void reset() {
    if (state == MoveState.done || state == MoveState.failed) {
      state = MoveState.idle;
      error = null;
    }
  }

  void _fail(Object e) {
    error = e;
    _set(MoveState.failed);
  }

  void _set(MoveState s) {
    state = s;
    if (s != MoveState.failed) error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The agent changed place between choosing a target and moving.
class MovedElsewhere implements Exception {
  const MovedElsewhere();
}

/// It is on the new daemon, which could not start it.
class MovedHalf implements Exception {
  const MovedHalf();
}

/// The server tried and it stayed where it was.
class MoveFailed implements Exception {
  const MoveFailed();
}

String moveTargetName(AppLocalizations l, MoveTarget t) => t.kind == MoveKind.cloud ? l.moveCloud : t.name;

String moveBlockText(AppLocalizations l, MoveTarget t) => switch (t.block!) {
      MoveBlock.approval => l.moveBlockApproval,
      MoveBlock.offline => l.moveBlockOffline,
      MoveBlock.outdated => l.moveBlockOutdated,
      MoveBlock.noneOnline => l.moveBlockNoneOnline,
      MoveBlock.emptyGroup => l.moveBlockEmpty,
      MoveBlock.memory => l.moveBlockMemory,
      MoveBlock.runtime => l.moveBlockRuntime(runtimeName(t.blockedBy) ?? '—'),
      MoveBlock.model => l.moveBlockModel(t.blockedBy ?? '—'),
      MoveBlock.mcp => l.moveBlockMcp(t.blockedBy ?? '—'),
      MoveBlock.full => l.moveBlockFull,
    };

/// Why the agent was not moved, in this app's words, and whether the console can help with it.
(String, bool) agentMoveError(AppLocalizations l, Object e, {required String from, required String to}) {
  if (e is MovedElsewhere) return (l.moveErrElsewhere, false);
  if (e is MovedHalf) return (l.moveErrHalf(to), true);
  if (e is MoveFailed) return (l.moveErrFailed(from), true);
  if (e is! ApiException) return (errorText(l, e), false);
  final m = e.message ?? '';
  bool says(String s) => m.contains(s);
  (String, bool) target(String reason, [bool console = false]) =>
      (l.moveErrTarget(to, reason.isEmpty ? reason : reason[0].toLowerCase() + reason.substring(1)), console);
  return switch (e.status) {
    402 => (l.moveErrFunding, true),
    503 => (l.moveErrFundingUnknown, false),
    403 => (agentEditError(l, e), false),
    404 when says('daemon not found') || says('member set not found') || says('agent not found') => (l.moveErrGone, false),
    409 when says('source daemon does not support') => (l.moveLeaveOutdated(from), false),
    409 when says('source daemon') => (l.moveLeaveOffline(from), false),
    409 when says('keeps its memory on the daemon') => (l.moveErrTarget(to, l.moveBlockMemory), true),
    409 when says('target daemon is not ready') => target(l.moveBlockOffline),
    409 when says('no daemon in the target') => target(l.moveBlockNoneOnline),
    409 when says('agent capacity') => target(l.moveBlockFull),
    409 when says('does not support agent moves') || says('managed skills') || says('variables and secrets') =>
      target(l.moveBlockOutdated),
    409 when says('does not support model') => target(l.moveErrModelGone, true),
    409 when says('does not support runtime') => target(l.moveErrRuntimeGone, true),
    409 when says('MCP') => target(l.moveErrMcpGone, true),
    409 when says('refresh and retry') || says('in progress') => (l.moveErrBusy, false),
    _ => (l.moveErrOther, true),
  };
}

/// Chooses where an agent runs and moves it there. True when it was moved.
Future<bool?> showAgentMoveSheet(BuildContext context, AgentMove move, Agent agent) => showAppSheet<bool>(
      context: context,
      ownClose: true,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => AgentMoveSheet(move: move, agent: agent),
    );

class AgentMoveSheet extends StatefulWidget {
  const AgentMoveSheet({super.key, required this.move, required this.agent});
  final AgentMove move;
  final Agent agent;

  @override
  State<AgentMoveSheet> createState() => _AgentMoveSheetState();
}

class _AgentMoveSheetState extends State<AgentMoveSheet> {
  AgentMove get _move => widget.move;
  late Agent _agent = _move.editor.latest ?? widget.agent;
  List<DaemonFacts>? _daemons;
  List<DaemonGroup> _groups = const [];
  List<McpProvider> _providers = const [];
  Object? _loadError;
  String? _picked;

  @override
  void initState() {
    super.initState();
    if (_move.state == MoveState.done) _move.reset();
    _move.addListener(_moved);
    if (_move.state == MoveState.unsure) _move.check();
    _load();
  }

  @override
  void dispose() {
    _move.removeListener(_moved);
    // What was shown here is not news the next time.
    if (_move.state == MoveState.failed) _move.reset();
    super.dispose();
  }

  void _moved() {
    if (!mounted) return;
    if (_move.state == MoveState.done) return closeEditSheet(context);
    if (_move.state == MoveState.failed) {
      _picked = null;
      _load();
    }
    setState(() => _agent = _move.editor.latest ?? _agent);
  }

  Future<void> _load() async {
    final e = _move.editor;
    try {
      final agent = await e.read();
      final (daemons, groups) = await (e.client.daemonFacts(e.orgId), e.client.daemonGroups(e.orgId)).wait;
      // Only to tell a server of the organization from one on the daemon.
      final providers = (agent.mcpServers ?? const []).isEmpty
          ? const <McpProvider>[]
          : await e.client.mcpProviders(e.orgId).then((p) => p, onError: (_) => const <McpProvider>[]);
      if (!mounted) return;
      setState(() {
        _agent = agent;
        _daemons = daemons;
        _groups = groups;
        _providers = providers;
        _loadError = null;
      });
    } catch (err) {
      if (mounted) setState(() => _loadError = err);
    }
  }

  Future<void> _confirm(MoveTarget to, String from) async {
    final l = AppLocalizations.of(context);
    final name = moveTargetName(l, to);
    final ok = await confirmDialog(
      context,
      title: l.moveConfirmTitle(_agent.label, name),
      body: _agent.memoryFollows ? l.moveConfirmBodyMemory(from, name) : l.moveConfirmBody(from, name),
      cancel: l.cancel,
      confirm: l.moveAction,
      destructive: true,
    );
    if (ok == true && mounted) await _move.start(_agent, to, _groups);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final all = _daemons;
    final targets =
        all == null ? const <MoveTarget>[] : moveTargets(_agent, daemons: all, groups: _groups, providers: _providers);
    final here = placeOf(_agent, _groups);
    final current = targets.where((t) => t.place == here).firstOrNull;
    final from = current == null ? _agent.daemonName ?? l.moveCurrentDaemon : moveTargetName(l, current);
    final leave = all == null ? null : leaveBlock(_agent, all);
    final picked = targets.where((t) => t.place == _picked && t.place != here && t.block == null).firstOrNull;
    final to = _move.target == null ? '' : moveTargetName(l, _move.target!);
    Text note(String t) => Text(t, style: TextStyle(fontSize: 13, color: p.secondary, height: 1.4));

    final unsure = _move.state == MoveState.unsure;
    final (String?, bool) failure = switch (_move.state) {
      MoveState.failed => agentMoveError(l, _move.error!, from: from, to: to),
      MoveState.unsure => (_move.unread ? l.moveUnsureOffline : l.moveUnsure(from), false),
      _ => (null, false),
    };
    final leaveText = switch (leave) {
      MoveBlock.offline => l.moveLeaveOffline(from),
      MoveBlock.outdated => l.moveLeaveOutdated(from),
      _ => null,
    };

    final List<Widget> body;
    if (all == null && _loadError == null) {
      body = const [Padding(padding: EdgeInsets.all(32), child: Center(child: Spinner()))];
    } else if (all == null) {
      body = [
        note('${l.moveErrLoad}. ${errorText(l, _loadError!)}'),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
              onPressed: () {
                setState(() => _loadError = null);
                _load();
              },
              child: Text(l.tryAgain)),
        ),
      ];
    } else {
      body = [
        if (leaveText != null && _move.state == MoveState.idle) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(AppIcons.errorOutline, size: 18, color: p.paused),
            const SizedBox(width: 8),
            Expanded(child: Text(leaveText, style: const TextStyle(fontSize: 14, height: 1.4))),
          ]),
          const SizedBox(height: 12),
        ],
        GroupCard(children: [
          for (final t in targets)
            ChoiceRow(
              choice: Choice(
                t.place,
                moveTargetName(l, t),
                detail: [
                  // With a reason why not, that is what matters.
                  if (t.kind == MoveKind.cloud && t.block == null) l.moveCloudBody,
                  if (t.kind == MoveKind.group && t.block == null) l.moveGroupBody(t.daemons),
                  if (t.place == here) l.moveHere,
                ].join(' '),
                note: t.block == null ? null : moveBlockText(l, t),
                enabled: t.block == null && (leave == null || t.place == here),
              ),
              selected: t.place == (picked?.place ?? here),
              onTap: _move.busy || unsure ? null : () => setState(() => _picked = t.place),
            ),
        ]),
        const SizedBox(height: 12),
        note(targets.every((t) => t.place == here) ? l.moveNone : l.moveNote),
        if (_move.state == MoveState.moving) ...[const SizedBox(height: 12), note(l.moveMoving)],
        if (failure.$2 && hasAgentConsole(AppScope.of(context))) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => openAgentConsole(context, _agent.id),
              icon: Icon(AppIcons.openInNew, size: 18),
              label: Text(l.openInConsole),
            ),
          ),
        ],
      ];
    }
    return EditSheet(
      title: l.moveTitle,
      busy: _move.busy,
      error: failure.$1,
      saveLabel: unsure ? l.moveCheck : l.moveAction,
      onSave: unsure
          ? _move.check
          : picked == null || leave != null
              ? null
              : () => _confirm(picked, from),
      children: body,
    );
  }
}
