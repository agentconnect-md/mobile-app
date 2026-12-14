import 'package:flutter/material.dart';

import '../../core/api/models.dart';
import '../../core/api/workspace.dart';
import '../../core/webchat/task_reply.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import 'task_widgets.dart';
import 'thread_widgets.dart';

/// Built for one Web coordinator from its current summaries and tasks.
/// A live post alone cannot tell us which coordinator published it.
class CoordinatorResults {
  CoordinatorResults({
    required Iterable<ThreadSummary> threads,
    required Iterable<AgentTask> tasks,
    required this.openThread,
    required this.openTask,
    this.hidden = const {},
    this.onDelivery,
  }) : _threads = {for (final t in threads) ?t.task?.sessionId: t},
       _restrictedRoots = {
         for (final t in threads)
           if (!t.readable) t.rootId,
       },
       _tasks = {for (final t in tasks) ?t.sessionId: t};

  final Map<String, ThreadSummary> _threads;
  final Set<String> _restrictedRoots;
  final Map<String, AgentTask> _tasks;
  final Set<String> hidden;
  final void Function(String rootId) openThread;
  final void Function(AgentTask task) openTask;
  final VoidCallback? onDelivery;

  bool knows(TaskReply reply) => _threads.containsKey(reply.sessionId) || _tasks.containsKey(reply.sessionId);

  /// History is authoritative even when the root is on an unloaded page or
  /// the daemon didn't supply an outward id. Never navigate by taskId.
  TaskResult resolve(TaskReply reply, {String? root}) {
    final id = reply.sessionId;
    final summary = _threads[id];
    final task = _tasks[id];
    // An unreadable summary can omit the outward id as well as the title.
    // A thread mark can restrict access, never establish ownership.
    final readable =
        !_restrictedRoots.contains(root) &&
        summary?.readable != false &&
        task?.visible != false &&
        !hidden.contains(id);
    if (!readable) return TaskResult(reply.messageId, null, readable: false);
    final title = [
      summary?.task?.title,
      task?.title,
      reply.title,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).firstOrNull;
    return TaskResult(
      reply.messageId,
      title,
      thread: summary?.task,
      task: task,
      onOpen: summary != null && summary.rootId.isNotEmpty
          ? () => openThread(summary.rootId)
          : id == null
          ? null
          : () => openTask(task ?? AgentTask(sessionId: id, title: title ?? '', state: 'done', threaded: true)),
    );
  }
}

class TaskResult {
  const TaskResult(this.messageId, this.title, {this.thread, this.task, this.onOpen, this.readable = true});
  final String messageId;
  final String? title;
  final ThreadTask? thread;
  final AgentTask? task;
  final VoidCallback? onOpen;
  final bool readable;
}

/// The published answer above its task. Attachments and artifact links keep
/// their own gestures. Only the task row opens the thread.
class TaskResultCard extends StatelessWidget {
  const TaskResultCard({super.key, required this.result, required this.content});
  final TaskResult result;
  final List<Widget> content;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final status = switch (result) {
      TaskResult(readable: false) => null,
      TaskResult(thread: final t?) => threadTaskStateLabel(l, t),
      TaskResult(task: final t?) => taskStateLabel(l, t),
      _ => l.taskIdle,
    };
    return Material(
      color: p.agentBubble,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.agentBubbleBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: content),
          ),
          Divider(height: 1, color: p.agentBubbleBorder),
          InkWell(
            onTap: result.onOpen,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Text(
                            result.readable ? result.title ?? l.untitled : l.taskThread,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                          ),
                          if (status != null)
                            Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: p.secondary),
                            ),
                        ],
                      ),
                    ),
                    if (!result.readable || result.onOpen != null) ...[
                      const SizedBox(width: 8),
                      Icon(
                        result.readable ? AppIcons.chevronRight : AppIcons.lockOutline,
                        size: 16,
                        color: p.secondary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
