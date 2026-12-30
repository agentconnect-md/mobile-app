import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import '../../core/api/workspace.dart';
import '../../core/auth/app_state.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/errors.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../chat/bubbles.dart';
import '../../core/webchat/attachments.dart';
import '../chat/chat_view.dart';
import '../desktop/session_panel.dart';
import '../nav.dart';
import 'session_header_bar.dart';
import 'share_sheet.dart';
import 'transcript.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';

String taskStateLabel(AppLocalizations l, AgentTask t) {
  final f = t.followUp;
  if (f != null) return followUpStatusLabel(l, f.status);
  return switch (t.state) {
    'open' => l.taskRunning,
    'failed' => l.taskFailed,
    _ => t.threaded ? l.taskIdle : l.taskDone,
  };
}

/// A follow-up's status in words, as the console's.
String followUpStatusLabel(AppLocalizations l, String status) => switch (status) {
      'checking' => l.followUpChecking,
      'paused' => l.followUpPaused,
      'done' => l.followUpDone,
      'stopped' => l.followUpStopped,
      _ => l.followUpWaiting,
    };

/// A clock time today, else a short date with it ("3:00 PM", "Dec 9, 3:00 PM").
String followUpTime(DateTime t, {DateTime? now}) {
  final local = t.toLocal();
  final n = now ?? DateTime.now();
  final today = local.year == n.year && local.month == n.month && local.day == n.day;
  final time = DateFormat.jm().format(local);
  return today ? time : '${DateFormat.MMMd().format(local)}, $time';
}

/// A task row's line under its title. A follow-up reads as the console's
/// row: "Reminder · Posts 3:00 PM", "Comes back Dec 9, 3:00 PM",
/// "Next check 3:00 PM · last 9:12 AM"; any other task its state and start.
String taskMeta(AppLocalizations l, AgentTask t, {DateTime? now}) {
  final f = t.followUp;
  if (f == null) {
    return [
      taskStateLabel(l, t),
      if (t.startedAt != null) l.startedAgo(agoText(l, t.startedAt!, now: now)),
      if (t.summaryAt != null) l.summaryAgo(agoText(l, t.summaryAt!, now: now)),
    ].join(' · ');
  }
  final next = f.nextCheck;
  return [
    if (f.gettingToKnow) l.followUpGettingToKnow else if (f.reminder) l.followUpReminder,
    if (f.status == 'waiting' && next != null)
      switch (f.once) {
        'remind' => l.followUpPosts(followUpTime(next, now: now)),
        'do' => l.followUpComesBack(followUpTime(next, now: now)),
        _ => l.followUpNextCheck(followUpTime(next, now: now)),
      }
    else
      followUpStatusLabel(l, f.status),
    if (f.lastCheckAt != null) l.followUpLastCheck(followUpTime(f.lastCheckAt!, now: now)),
  ].join(' · ');
}

/// The mark before a task's title: a green dot while it runs, a clock while a
/// follow-up waits for its time, a hollow circle otherwise. The row's words
/// say the same, so state is never shown by color alone.
class TaskMark extends StatelessWidget {
  const TaskMark({super.key, required this.task, this.size = 9});
  final AgentTask task;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (task.running) return StatusDot(color: p.online, size: size);
    if (task.followUp?.status == 'waiting') {
      return SizedBox.square(
        dimension: size,
        child: OverflowBox(
          maxWidth: size + 4,
          maxHeight: size + 4,
          child: Icon(AppIcons.accessTime, size: size + 4, color: p.info),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.idle, width: 1.5)),
    );
  }
}

/// "● Find what blocks api 1.5      Running" + "↩ 3 replies".
class TaskCard extends StatelessWidget {
  const TaskCard({super.key, required this.task, this.onOpen});
  final AgentTask task;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final t = task;
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 2, 40, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Material(
          color: p.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10), side: BorderSide(color: p.border)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                TaskMark(task: t),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(t.title.isEmpty ? l.untitled : t.title,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                ),
                const SizedBox(width: 8),
                Text(taskStateLabel(l, t), style: TextStyle(fontSize: 12, color: p.tertiary)),
              ]),
            ),
          ),
        ),
        if (t.replies > 0 && onOpen != null)
          InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(AppIcons.reply, size: 15, color: p.brandText),
                const SizedBox(width: 4),
                Text(l.repliesCount(t.replies),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.brandText)),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Opens a task's own thread as a sheet (on the Mac, in the side panel
/// beside the conversation): its messages and a box whose replies go to that
/// task only.
Future<void> openTaskThread(BuildContext context, AgentTask task, {required Agent? agent, required String agentId, required String agentName, String? conversationId}) {
  final app = AppScope.read(context);
  final panel = SessionPanelScope.maybeOf(context);
  if (panel != null) {
    panel.showThread(Material(child: TaskThread(
            task: task, agent: agent, agentId: agentId, agentName: agentName, conversationId: conversationId)), app);
    return Future.value();
  }
  return showAppSheet<void>(
    context: context,
    ownClose: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => AppScope(
      state: app,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.86,
        child: TaskThread(
            task: task, agent: agent, agentId: agentId, agentName: agentName, conversationId: conversationId),
      ),
    ),
  );
}

class TaskThread extends StatefulWidget {
  const TaskThread({super.key, required this.task, required this.agent, required this.agentId, required this.agentName, this.conversationId});
  final AgentTask task;
  final Agent? agent;
  final String agentId;
  final String agentName;

  /// The coordinator's web conversation, when the opener knows it.
  final String? conversationId;
  @override
  State<TaskThread> createState() => _TaskThreadState();
}

class _TaskThreadState extends State<TaskThread> {
  List<TranscriptItem> _items = [];
  bool _loading = true;
  Object? _error;
  StreamSubscription<dynamic>? _sub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final app = AppScope.read(context);
      _sub = app.live?.events.listen((e) {
        if (e.sessionId == widget.task.sessionId || e.kind == 'connected') _load(silent: true);
      });
      _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<bool> _load({bool silent = false}) async {
    final id = widget.task.sessionId;
    if (id == null) {
      setState(() => _loading = false);
      return false;
    }
    final app = AppScope.read(context);
    try {
      final page = await app.client.messages(app.current!.orgId, id);
      if (!mounted) return false;
      setState(() {
        _items = buildTranscript(page.messages, {widget.agentId});
        _loading = false;
        _error = null;
      });
      return true;
    } catch (e) {
      if (!mounted || (silent && _items.isNotEmpty)) return false;
      setState(() {
        _loading = false;
        _error = e;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final t = widget.task;
    final meta = [taskStateLabel(l, t), if (t.startedAt != null) l.startedAgo(agoText(l, t.startedAt!))].join(' · ');
    Widget body;
    if (_loading) {
      body = const Center(child: Spinner());
    } else if (_error != null && _items.isEmpty) {
      body = StateView(
        icon: _error is ApiException && (_error as ApiException).status == 503 ? AppIcons.cloudOff : AppIcons.errorOutline,
        title: _error is ApiException && (_error as ApiException).status == 503
            ? l.offlineTitle(widget.agentName)
            : errorText(l, _error!),
        actionLabel: l.tryAgain,
        onAction: _load,
      );
    } else {
      body = ChatView(
        agent: widget.agent,
        agentId: widget.agentId,
        agentName: widget.agentName,
        sessionId: t.sessionId,
        taskConversationId: widget.conversationId,
        anyThread: true,
        hideTaskPosts: true,
        hint: l.replyInTask,
        footnote: l.replyInTaskNote,
        // A task's own thread mirrors nowhere: it takes images and files.
        attachPolicy: AttachPolicy.imagesAndFiles,
        header: entriesFromTranscript(_items.where((i) => i.taskReply == null).toList()),
        onTurnDone: () => _load(silent: true),
        onReload: () => _load(silent: true),
      );
    }
    // The Mac (the side panel): the conversation header's one row.
    if (isMacOS) {
      return Column(children: [
        SessionHeaderBar(
          title: t.title.isEmpty ? l.untitled : t.title,
          state: t.running ? ActivityState.working : ActivityState.idle,
          source: '',
          // As the console's thread panel: a 13 pt title and nothing beside it.
          compact: true,
          actions: [
            if (t.sessionId != null) ...[
              HeaderButton(
                tooltip: l.shareSession,
                icon: AppIcons.iosShare,
                onPressed: () => showShareSession(context,
                    session: SessionRow.fromJson(
                        {'sessionId': t.sessionId, 'agentId': widget.agentId, 'agentName': widget.agentName}),
                    title: t.title.isEmpty ? l.untitled : t.title,
                    agent: widget.agent),
              ),
              HeaderButton(
                tooltip: l.openTaskPage,
                icon: AppIcons.openInFull,
                iconSize: 13,
                onPressed: () => openSessionPage(context, t.sessionId!),
              ),
            ],
          ],
        ),
        Expanded(child: body),
      ]);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Row(children: [
          IconButton(onPressed: () => Navigator.pop(context), icon: Icon(AppIcons.chevronLeft)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title.isEmpty ? l.untitled : t.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              Row(children: [
                StatusDot(color: t.running ? p.online : null, size: 8),
                const SizedBox(width: 6),
                Flexible(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12))),
              ]),
            ]),
          ),
          if (t.sessionId != null)
            IconButton(
              tooltip: l.shareSession,
              onPressed: () => showShareSession(context,
                  session: SessionRow.fromJson(
                      {'sessionId': t.sessionId, 'agentId': widget.agentId, 'agentName': widget.agentName}),
                  title: t.title.isEmpty ? l.untitled : t.title,
                  agent: widget.agent),
              icon: Icon(AppIcons.iosShare),
            ),
          // Its own page, with its workspace (as the console's expand).
          if (t.sessionId != null)
            IconButton(
              tooltip: l.openTaskPage,
              onPressed: () => openSessionPage(context, t.sessionId!),
              // Corner to corner: drawn smaller to sit with the other glyphs.
              icon: Icon(AppIcons.openInFull, size: 17),
            ),
          IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              onPressed: () => Navigator.pop(context),
              icon: Icon(AppIcons.close)),
        ]),
      ),
      Divider(height: 1, color: p.hairline),
      Expanded(child: body),
    ]);
  }
}
