import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/api/workspace.dart';
import '../../core/webchat/chat_controller.dart';
import '../../core/webchat/task_call.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../chat/bubbles.dart';
import 'thread_widgets.dart';
import 'transcript.dart';

enum CoordinatorActionKind { starting, created, handed }

class CoordinatorAction {
  const CoordinatorAction(this.kind, {this.title, this.state, this.onOpen});

  final CoordinatorActionKind kind;
  final String? title;
  final ThreadTask? state;
  final VoidCallback? onOpen;
}

/// Inputs all belong to the open, single-agent Web coordinator conversation.
class CoordinatorActions {
  CoordinatorActions({
    required this.sessionId,
    required this.agentId,
    required this.threads,
    required this.items,
    required this.tasks,
    required this.openThread,
    required this.openTask,
  });

  final String sessionId;
  final String agentId;
  final Map<String, ThreadSummary> threads;
  final List<TranscriptItem> items;
  final List<AgentTask> tasks;
  final void Function(String) openThread;
  final void Function(AgentTask) openTask;

  bool _here(TranscriptItem row) => row.source == null || row.source == sessionId;

  Iterable<({String id, String title, String? status})> liveTools(
    List<LiveItem> live, {
    required String? activeTurnId,
  }) sync* {
    for (final row in live) {
      final id = row.key;
      if (row.kind == LiveKind.tool &&
          id != null &&
          (row.agentId == null || row.agentId == agentId) &&
          (row.toolSessionId == null || row.toolSessionId == sessionId) &&
          isCoordinatorSendMessage(row.text, id)) {
        final stillRunning = row.status == 'running' || row.status == 'in_progress';
        final ended = row.turnId != null && row.turnId != activeTurnId;
        yield (id: id, title: row.text, status: stillRunning && ended ? null : row.status);
      }
    }
  }

  bool redactsTool(ToolEntry tool, {String? liveId}) {
    final id = tool.toolCallId ?? liveId;
    return id != null &&
        (tool.agentId == null || tool.agentId == agentId) &&
        isCoordinatorSendMessage(tool.title, id);
  }

  /// Project each timeline part in display order, sharing the source IDs
  /// already drawn in earlier pages. Keep the original entries and their timing.
  List<Entry> Function(Iterable<Entry>) projector(
    Map<String, ({String? status, TaskCall? call})> live, {
    Map<Entry, LiveItem> liveSources = const {},
  }) {
    final byId = {for (final e in live.entries) e.key: e.value.call};
    final userRoots = <String, TranscriptItem>{};
    for (final row in items.where(_here)) {
      if (row.kind == ItemKind.user && row.thread == null && row.postId != null) {
        userRoots[row.postId!] = row;
      }
      final id = row.toolCallId;
      if (row.kind != ItemKind.tool ||
          row.sender != agentId ||
          id == null ||
          !isCoordinatorSendMessage(row.text, id)) {
        continue;
      }
      final call = coordinatorTaskCall(
        title: row.text,
        id: id,
        status: row.toolStatus,
        body: row.body,
        truncated: row.truncated,
      );
      // A terminal transcript row is authoritative. A valid completed live read
      // can already be newer than a saved running snapshot of the same call.
      final savedInFlight = const {'running', 'in_progress', 'pending'}.contains(row.toolStatus);
      final observed = live[id];
      if (row.toolStatus == 'completed' &&
          (row.body == null || row.truncated) &&
          observed?.call?.phase == TaskCallPhase.created) {
        // A shortened history preview cannot erase a verified full body.
        continue;
      }
      if (!savedInFlight || observed == null || (observed.status == 'running' && observed.call == null)) {
        byId[id] = call;
      }
    }
    final calls = <String, TaskCall>{};
    for (final call in byId.values.whereType<TaskCall>()) {
      if (calls[call.messageId]?.phase == TaskCallPhase.created && call.phase == TaskCallPhase.starting) continue;
      calls[call.messageId] = call;
    }
    final tasksByRoot = <String, AgentTask>{};
    for (final task in tasks) {
      if (task.visible &&
          task.sessionId != null &&
          task.openedForMessageId != null &&
          (task.parentSessionId == null || task.parentSessionId == sessionId) &&
          (task.kind == null || task.kind == 'delegated') &&
          task.followUp == null) {
        tasksByRoot.putIfAbsent(task.openedForMessageId!, () => task);
      }
    }

    final actionRoots = <String, CoordinatorAction>{};
    final userMessages = {...userRoots.keys, for (final item in liveSources.values) ?item.postId};
    final seen = <String>{};
    return (rows) {
      final agentRoots = {
        for (final row in rows)
          if (row is ThreadFooterEntry && row.summary.task != null) row.summary.rootId,
      };
      final out = <Entry>[];
      for (final row in rows) {
        switch (row) {
          case UserEntry():
            final root = row.postId ?? liveSources[row]?.postId;
            if (root != null && !seen.add(root)) continue;
            out.add(row);
            if (root == null) continue;
            final action = _action(root, userRoots[root]?.handedTo, calls[root], tasksByRoot[root]);
            if (action != null) {
              actionRoots[root] = action;
              out.add(CoordinatorActionEntry(action));
            }
          case AgentEntry(postId: final root?) when !userMessages.contains(root) && agentRoots.contains(root):
            out.add(row);
            if (seen.add(root)) {
              final action = _fromThread(threads[root]!);
              actionRoots[root] = action;
              out.add(CoordinatorActionEntry(action));
            }
          case HandedEntry(sourceRoot: final root?) when actionRoots[root]?.kind == CoordinatorActionKind.handed:
            break;
          case ThreadFooterEntry(:final summary) when actionRoots.containsKey(summary.rootId):
            if (summary.replies > 0) out.add(ThreadFooterEntry(summary, row.onOpen, repliesOnly: true));
          case TaskEntry(:final task)
              when identical(tasksByRoot[task.openedForMessageId], task) &&
                  actionRoots.containsKey(task.openedForMessageId):
            break;
          default:
            out.add(row);
        }
      }
      return out;
    };
  }

  CoordinatorAction? _action(String root, String? handedTo, TaskCall? call, AgentTask? task) {
    if (handedTo != null && threads[handedTo]?.task != null) {
      return _fromThread(threads[handedTo]!, handed: true);
    }
    final own = threads[root];
    if (own?.task != null) return _fromThread(own!, call: call);
    if (own?.readable == false) return null;
    if (task != null) {
      return CoordinatorAction(
        CoordinatorActionKind.created,
        title: task.title,
        state: ThreadTask(state: task.state),
        onOpen: () => openTask(task),
      );
    }
    if (call == null) return null;
    return CoordinatorAction(
      call.phase == TaskCallPhase.starting ? CoordinatorActionKind.starting : CoordinatorActionKind.created,
      title: call.title,
    );
  }

  CoordinatorAction _fromThread(ThreadSummary summary, {bool handed = false, TaskCall? call}) {
    final task = summary.task!;
    final starting = task.starting && call?.phase != TaskCallPhase.created;
    return CoordinatorAction(
      handed
          ? CoordinatorActionKind.handed
          : starting
          ? CoordinatorActionKind.starting
          : CoordinatorActionKind.created,
      title: summary.readable ? task.title ?? call?.title : null,
      state: ThreadTask(state: task.state, starting: starting),
      onOpen: summary.readable ? () => openThread(summary.rootId) : null,
    );
  }
}

class CoordinatorActionCard extends StatelessWidget {
  const CoordinatorActionCard({super.key, required this.action, required this.agent});

  final CoordinatorAction action;
  final Agent? agent;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final title = action.title;
    final state =
        action.state ??
        ThreadTask(
          state: action.kind == CoordinatorActionKind.starting ? 'open' : 'idle',
          starting: action.kind == CoordinatorActionKind.starting,
        );
    final caption = switch (action.kind) {
      CoordinatorActionKind.starting => l.coordinatorStartTask,
      CoordinatorActionKind.created => l.coordinatorStartedTask,
      CoordinatorActionKind.handed => l.coordinatorSentToTask,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AgentAvatar(
            iconUrl: agent?.iconUrl,
            runtime: agent?.runtime,
            name: agent?.label ?? '',
            size: 24,
            showDot: false,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Material(
              color: p.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: p.border),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: action.onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(caption, style: const TextStyle(fontWeight: FontWeight.w600)),
                              if (title != null && title.isNotEmpty)
                                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  StatusDot(
                                    color: state.running
                                        ? p.online
                                        : state.state == 'failed'
                                        ? p.error
                                        : p.idle,
                                    size: 8,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      state.state == 'idle' ? l.taskIdle : threadTaskStateLabel(l, state),
                                      style: TextStyle(fontSize: 12, color: p.secondary),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (action.onOpen != null) ...[
                          const SizedBox(width: 8),
                          Icon(AppIcons.chevronRight, size: 16, color: p.secondary),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
