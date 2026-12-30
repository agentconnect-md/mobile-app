import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/approvals.dart';
import '../../core/approvals_controller.dart';
import '../../core/api/models.dart';
import '../../core/artifacts/cache.dart';
import '../../core/auth/app_state.dart';
import '../../core/console_links.dart';
import '../../core/last_read_store.dart';
import '../../core/read_state.dart';
import '../../core/session_titles.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/errors.dart';
import '../../ui/format.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../approvals/approval_card.dart';
import '../chat/bubbles.dart';
import '../../core/api/workspace.dart';
import '../chat/chat_view.dart';
import '../chat/mentions.dart';
import '../chat/run_settings.dart';
import '../desktop/session_panel.dart';
import 'coordinator_actions.dart';
import 'task_widgets.dart';
import 'task_results.dart';
import 'thread_screen.dart';
import 'thread_widgets.dart';
import 'workspace_sheet.dart';
import '../pull_request/merge_bar.dart';
import '../pull_request/instructions.dart';
import '../pull_request/pull_request_probe.dart';
import 'session_details.dart';
import 'session_header_bar.dart';
import 'session_rename.dart';
import 'share_sheet.dart';
import '../nav.dart';
import 'participants_sheet.dart';
import 'session_tile.dart';
import 'transcript.dart';
import 'merged_transcript.dart';
import 'transcript_pager.dart';
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/platform.dart';

/// One conversation: header (agent · place · state, link to the original
/// platform), transcript, approvals waiting in it, and the message box.
/// Several agents in one conversation: a switcher between their sessions.
class SessionScreen extends StatefulWidget {
  const SessionScreen(
      {super.key,
      required this.conversation,
      this.focusSeq,
      this.fillRequestId,
      this.threadRoot,
      this.firstMessage,
      this.focusSessionId});
  final Conversation conversation;

  /// The member session to open focused on (a push or link about one agent of the conversation).
  final String? focusSessionId;

  /// Sent once the chat is open (the Home ask box opening the member's
  /// coordinator conversation).
  final String? firstMessage;

  /// A message a link names (`#msg=<seq>`): older pages load until it's in.
  /// With [threadRoot], the message is in that thread.
  final int? focusSeq;

  /// A thread a link names (`?thread=<rootId>`): opened over the conversation
  /// once it has loaded, so Back lands on the conversation.
  final String? threadRoot;

  /// A Fill card a link names (`?fill=<requestId>`), opened in the chat.
  final String? fillRequestId;
  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<SessionScreen> with WidgetsBindingObserver {
  late SessionRow _session = widget.conversation.sessions
          .where((x) => x.sessionId == widget.focusSessionId)
          .firstOrNull ??
      widget.conversation.primary;
  late TranscriptReader _pager = _newPager();
  bool _loading = true;
  bool _offline = false;
  Object? _error;
  bool _loadingOlder = false;
  StreamSubscription<dynamic>? _sub;
  Timer? _debounce;
  bool _started = false;
  bool _threadOpened = false;
  List<AgentTask> _tasks = [];
  Set<String> _hiddenTasks = {};
  int _taskRequest = 0;

  /// The session's detail: the conversation it is a task of.
  SessionInfo? _info;

  /// A multi-agent webchat conversation's primary agent, once a session detail names it.
  String? _primaryAgent;

  /// What Rename changes here, once the server says this caller may; null hides it.
  RenameTarget? _rename;
  bool _renameAsked = false;
  SessionTitles? _titles;

  /// [SessionTitles.tick] when this page opened: its rows were read before any later rename.
  int _titlesAsOf = 0;

  void _renamed() {
    if (!mounted) return;
    final last = _titles?.last;
    setState(() {
      if (last != null && last.sessionId == _rename?.sessionId) _rename = _rename!.withTitle(last.title);
    });
    _publish();
  }

  /// The conversation under the title it has now.
  Conversation get _titled => _titles?.apply(widget.conversation, _titlesAsOf) ?? widget.conversation;

  /// A conversation of several sessions has one title when the server gives it (a webchat primary's, or a person's
  /// rename), whichever agent is in focus; otherwise the focused session's own. Null: none yet.
  String? get _title {
    String? text(String? t) => t == null || t.trim().isEmpty ? null : t.trim();
    final conv = _titled;
    final target = _rename;
    final own = conv.sessions.where((x) => x.sessionId == _session.sessionId).firstOrNull ?? _session;
    return text(conv.serverTitle) ??
        // Opened from one session of several (a link, a notification): the title a rename changes.
        (conv.sessions.length == 1 && (target?.several ?? false) ? text(target!.title) : null) ??
        text(own.title) ??
        conv.title;
  }

  Future<void> _loadRename(SessionInfo info) async {
    if (_renameAsked) return;
    _renameAsked = true;
    final app = AppScope.read(context);
    try {
      final target = await findRenameTarget(app.client, app.current!.orgId,
          sessionId: _session.sessionId, info: info, memberCount: widget.conversation.memberCount);
      if (!mounted || target == null) return;
      setState(() => _rename = target);
      _publish();
    } catch (_) {
      // Not known now: not offered. The next detail read asks again.
      _renameAsked = false;
    }
  }

  Future<void> _renameSession() => renameSession(context, _rename!, shown: _title);

  /// The person picked an agent (or a link named one): the primary no longer takes the focus when it becomes known.
  late bool _picked = widget.focusSessionId != null;

  /// A webchat conversation of several agents reads one timeline merged from every member (design §5.13).
  bool get _merged => _members0.length > 1 && widget.conversation.sessions.every((x) => x.isWebchat);

  /// One current session per agent, the most recently active (merged-conversation-view.md §6).
  List<SessionRow> get _members0 {
    final by = <String, SessionRow>{};
    for (final x in widget.conversation.sessions) {
      final had = by[x.agentId];
      final t = x.lastActivityAt, h = had?.lastActivityAt;
      if (had == null || (t != null && (h == null || t.isAfter(h)))) by[x.agentId] = x;
    }
    return by.values.toList();
  }

  /// Makes [sessionId]'s agent the focus: whose workspace, tasks and details show. In a merged timeline the
  /// transcript stays; otherwise it is that session's.
  void _focus(String sessionId, {bool picked = true}) {
    if (picked) _picked = true;
    if (sessionId == _session.sessionId) return;
    setState(() {
      _session = widget.conversation.sessions.firstWhere((x) => x.sessionId == sessionId);
      _info = null;
      _tasks = [];
      _hiddenTasks = {};
    });
    if (!_merged) _load();
    _loadInfo();
    _newProbe();
    _loadTasks();
    _publish();
  }

  /// A chat thread several agents answered in (not a merged webchat timeline): a message continues one member's
  /// session, picked above the box (design §5.6, web's recipient chip).
  List<SessionRow> get _recipients =>
      _merged ? const [] : [for (final x in _members0) if (x.canContinue && !x.isWebchat) x];

  Future<void> _pickRecipient() async {
    final app = AppScope.read(context);
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
      for (final x in _recipients)
        MenuAction(x.sessionId, AppIcons.smartToyOutlined, app.orgData?.agent(x.agentId)?.label ?? x.agentName),
    ]);
    if (pick != null && mounted) _focus(pick);
  }

  /// The conversation's agents for its header and participants sheet, the primary first once known.
  List<RoomMember> _members(AppState app) => [
        for (final x in widget.conversation.sessions)
          RoomMember(session: x, agent: app.orgData?.agent(x.agentId), focused: x.sessionId == _session.sessionId),
      ]..sort((a, b) => (b.agentId == _primaryAgent ? 1 : 0) - (a.agentId == _primaryAgent ? 1 : 0));

  /// The people who wrote in the loaded transcript, by sender id.
  Map<String, String> _humans() {
    final humans = <String, String>{};
    final agentIds = _agentIds;
    for (final i in _items) {
      final id = i.sender;
      if (i.kind != ItemKind.user || id == null || agentIds.contains(id) || id.startsWith('hook:') || id == 'cron') {
        continue;
      }
      humans.putIfAbsent(id, () => (i.senderName?.trim().isNotEmpty ?? false) ? i.senderName!.trim() : id);
    }
    return humans;
  }

  void _openParticipants() {
    final app = AppScope.read(context);
    // Reopened, a conversation's agents stay as they are (design §5.1); its owner is told why.
    showParticipants(context,
        agents: _members(app),
        people: _humans().values.toList(),
        onFocus: (id) => _focus(id),
        addOnlyAtCreation: _info?.ownsConversation == true && !_session.coordinator);
  }

  /// The focused session's pull request (mobile-pr-panel.md §3.1); null for a coordinator, whose page has none.
  PullRequestProbe? _pr;

  /// A probe for the session shown now; a switch of session starts a new one.
  void _newProbe() {
    _pr?.removeListener(_prChanged);
    _pr?.dispose();
    _pr = null;
    _prBranchStale = true;
    final s = _session;
    final app = AppScope.read(context);
    final agent = app.orgData?.agent(s.agentId);
    // A known agent with no git checkout has no pull request to read.
    if (s.coordinator || (agent != null && agent.workspace == null)) return;
    final org = app.current!.orgId;
    final id = s.sessionId;
    _pr = PullRequestProbe(({bool refresh = false}) => app.client.pullRequest(org, id, refresh: refresh))
      ..setForeground(_looking)
      ..addListener(_prChanged);
    // The list's hint says none is linked and no session branch of its own could name one: no read on open; a
    // turn's end still reads, since the turn may link one (§5.5, decision 6).
    if (s.pullRequestLinked == false && !s.ownWorktree) return;
    _pr!.start();
  }

  /// The pull request's writes for the session shown now.
  PullRequestActions? get _prActions {
    if (_pr == null) return null;
    final app = AppScope.read(context);
    final org = app.current!.orgId;
    final id = _session.sessionId;
    return PullRequestActions(
      merge: (head) => app.client.mergePullRequest(org, id, expectedHeadOid: head),
      setAutoMerge: (on) => app.client.setPullRequestAutoMerge(org, id, on),
      canWrite: app.canWrite,
      turns: _prTurns ? _chatHandle : null,
    );
  }

  /// The chat on screen, for the pull request's one-tap turns (Auto-fix, Create pull request).
  final _chatHandle = ChatHandle();

  /// Whether this session's pull-request turns are offered: the caller may send here, to one agent (§4.3).
  bool get _prTurns =>
      (_info?.canContinue ?? false) && widget.conversation.sessions.length <= 1 && !_session.coordinator;

  /// The session's own branch is read again before the next "none" (after a turn, it may have an upstream).
  bool _prBranchStale = true;
  bool _prBranchLoading = false;

  /// No pull request yet: offer Create pull request where the console does — the session's own worktree of a
  /// GitHub checkout that Git can read, in a session the caller may send in (§3.1).
  Future<void> _loadPrBranch() async {
    final probe = _pr;
    final s = _session;
    final app = AppScope.read(context);
    final agent = app.orgData?.agent(s.agentId);
    if (probe == null || _prBranchLoading || !_prBranchStale) return;
    if (agent?.workspace?.provider != 'github' || !s.ownWorktree || !_prTurns) return;
    _prBranchLoading = true;
    _prBranchStale = false;
    final org = app.current!.orgId;
    try {
      final g = await app.client.gitStatus(org, s.agentId, sessionId: s.sessionId);
      String? base;
      try {
        base = await app.client.gitBase(org, s.agentId, s.sessionId);
      } catch (_) {}
      if (!mounted || probe != _pr) return;
      probe.branch = g.isRepo ? PrBranch(branch: g.branch, tracking: g.tracking, base: baseBranchOf(base)) : null;
    } catch (_) {
      // No readable checkout: no Create action, as the console.
    } finally {
      _prBranchLoading = false;
    }
  }

  bool? _prWasShown;
  void _prChanged() {
    if (!mounted) return;
    if (_pr?.answer == PrAnswer.none) _loadPrBranch();
    final shown = _pr?.shown ?? false;
    // The Mac's panel lists its tabs from the published workspace; its count follows the read.
    _publish();
    if (shown != _prWasShown) setState(() => _prWasShown = shown);
  }

  /// The member's read state, synced with the console: told what this
  /// screen shows (the conversation's sessions and the tasks shown in it).
  ReadState? _reads;

  void _showRead() => _reads?.show(this, {
        for (final s in widget.conversation.sessions) s.sessionId,
        _session.sessionId,
        for (final t in _tasks) ?t.sessionId,
      });

  /// The loaded transcript: the newest page, and older pages asked for.
  List<TranscriptItem> get _items => _pager.items;

  /// Thread footers by root id; the timeline is read with `view=roots`.
  Map<String, ThreadSummary> get _threads => _pager.threads;
  bool get _threaded => _pager.roots;

  /// The last seq read in this session on this device before this visit (or
  /// before the app last came back to the front): the "New" divider goes
  /// above the first row after it. Null when it was never read here.
  int? _readMark;

  /// The merged timeline's read marks, by member session.
  Map<String, int?> _readMarks = const {};

  /// What was read before this visit of each member, for a merged timeline.
  Future<Map<String, int?>> _readMarksBefore() async => {
        for (final x in _members0) x.sessionId: await LastReadStore.instance.read(x.sessionId),
      };

  /// The view shows the latest row.
  bool _atLatest = false;

  /// The app is in front: what is on screen is being read.
  bool _looking = true;

  /// Records the conversation as read up to its last row, while the person
  /// is looking at the latest row. Only the session id and that seq are kept.
  void _markRead() {
    if (!_atLatest || !_looking || _items.isEmpty) return;
    if (!_merged) {
      LastReadStore.instance.write(_session.sessionId, _items.last.seq);
      return;
    }
    final last = <String, int>{};
    for (final i in _items) {
      final src = i.source;
      if (src != null) last[src] = i.seq;
    }
    last.forEach(LastReadStore.instance.write);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _pr?.setForeground(state == AppLifecycleState.resumed);
    if (state != AppLifecycleState.resumed) {
      _looking = false;
      return;
    }
    if (_looking) return;
    _looking = true;
    // Coming back is when the divider moves: to what was read before leaving.
    final pager = _pager;
    if (_merged) {
      _readMarksBefore().then((marks) {
        if (!mounted || pager != _pager) return;
        setState(() => _readMarks = marks);
        _markRead();
      });
      return;
    }
    LastReadStore.instance.read(_session.sessionId).then((mark) {
      if (!mounted || pager != _pager) return;
      setState(() => _readMark = mark);
      _markRead();
    });
  }

  /// A pager for the session shown now; a switch of session starts a new one.
  TranscriptReader _newPager() {
    final session = _session;
    final app = AppScope.read(context);
    if (_merged) {
      return MergedPager([
        for (final m in _members0)
          MergeSource(
              m,
              TranscriptPager(({cursor, after}) => _page(app.client, app.current!.orgId, m, cursor: cursor, after: after),
                  _agentIds)),
      ]);
    }
    return TranscriptPager(
        ({cursor, after}) => _page(app.client, app.current!.orgId, session, cursor: cursor, after: after),
        _agentIds, slack: session.platform == 'slack' && session.coordinator);
  }

  /// The daemon answered 409 to `view=roots`: the flat view and task cards.
  final Set<String> _noRoots = {};

  /// Reads the roots view on platforms with supported threads, with a flat
  /// transcript fallback on older daemons.
  Future<MessagePage> _page(ApiClient client, String org, SessionRow session,
      {String? cursor, String? after}) async {
    final id = session.sessionId;
    // A forward read takes the larger page, as the console does.
    final limit = after == null ? 50 : 200;
    if ((session.isWebchat || (session.platform == 'slack' && session.coordinator)) && !_noRoots.contains(id)) {
      try {
        return await client.messages(org, id, cursor: cursor, after: after, limit: limit, roots: true);
      } on ApiException catch (e) {
        if (e.status != 409) rethrow;
        _noRoots.add(id);
        if (session.platform == 'slack') {
          // Roots cursors belong to the roots view. Start flat history at its newest page.
          return client.messages(org, id, limit: limit);
        }
      }
    }
    return client.messages(org, id, cursor: cursor, after: after, limit: limit);
  }

  void _openThread(String rootId, Agent? agent) => openThread(
        context,
        session: _session,
        rootId: rootId,
        agentIds: _agentIds,
        summary: _threads[rootId],
        agent: agent,
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final app = AppScope.read(context);
    WidgetsBinding.instance.addObserver(this);
    _reads = app.reads;
    _titles = app.orgData?.titles?..addListener(_renamed);
    _titlesAsOf = _titles?.tick ?? 0;
    _showRead();
    _sub = app.live?.events.listen((e) {
      final ids = widget.conversation.sessions.map((s) => s.sessionId);
      if (e.kind != 'connected' && e.sessionId != null && !ids.contains(e.sessionId)) return;
      if (e.sessionId != null) _activity++;
      _refreshSoon();
    });
    _load();
    _loadTasks();
    _loadInfo();
    _newProbe();
    _publish();
  }

  /// Signals that this conversation moved, during this visit.
  int _activity = 0;

  void _refreshSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        _load(silent: true);
        _loadTasks();
      }
    });
  }

  Future<void> _loadInfo() async {
    final app = AppScope.read(context);
    final id = _session.sessionId;
    try {
      final info = await app.client.sessionInfo(app.current!.orgId, id);
      if (mounted && id == _session.sessionId) {
        setState(() => _info = info);
        _publish();
        unawaited(_loadRename(info));
        // A multi-agent conversation opens on its primary: its transcript is the most complete (design §5.6).
        final primary = info.primaryAgentId;
        if (primary != null && _primaryAgent == null) {
          _primaryAgent = primary;
          final at = widget.conversation.sessions.where((x) => x.agentId == primary).firstOrNull;
          if (!_picked && at != null && at.sessionId != _session.sessionId) {
            _focus(at.sessionId, picked: false);
          } else if (mounted) {
            setState(() {});
          }
        }
        // The caller's right to send decides whether a session without a pull request offers to open one.
        if (_pr?.answer == PrAnswer.none) _loadPrBranch();
      }
    } catch (_) {}
  }

  /// The Mac's side panel beside this conversation; null on phones (and for
  /// a conversation pushed on top of another page).
  SessionPanel? get _panel {
    final panel = SessionPanelScope.maybeOf(context);
    return panel != null && (ModalRoute.of(context)?.isFirst ?? false) ? panel : null;
  }

  /// Gives the side panel this session's workspace and tasks.
  void _publish() {
    final s = _session;
    final panel = _panel;
    if (panel != null && !panel.artifactsEnabled) {
      ArtifactsAvailability.of(AppScope.read(context).client).then((on) => panel.artifactsEnabled = on);
    }
    _panel?.publish(
      PanelWorkspace(
        ref: WorkspaceRef(
          agentId: s.agentId,
          agentName: s.agentName,
          sessionId: s.sessionId,
          agent: AppScope.read(context).orgData?.agent(s.agentId),
          title: _title,
          conversationId: s.webchatConversationId,
        ),
        tasks: _tasks,
        threads: _threadList,
        onOpenThread: (root) => _openThread(root, AppScope.read(context).orgData?.agent(s.agentId)),
        onFollowUpEnded: (task) => _followUpEnded(s.sessionId, task),
        pullRequest: _pr,
        pullRequestActions: _prActions,
        // As the console opens them: a coordinator on its tasks, a task's page on its files.
        opensOn: s.coordinator
            ? PanelTab.tasks
            : (_info?.task ?? false)
            ? PanelTab.files
            : null,
      ),
    );
  }

  /// The conversation's threads, the latest reply first (none on a flat transcript).
  List<ThreadSummary> get _threadList {
    if (!_threaded) return const [];
    final list = _threads.values.where((t) => t.rootId.isNotEmpty).toList();
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    list.sort((a, b) => (b.lastReplyAt ?? never).compareTo(a.lastReplyAt ?? never));
    return list;
  }

  /// Tasks this session started; none when the daemon can't say (409) or on errors.
  Future<void> _loadTasks() async {
    final app = AppScope.read(context);
    final request = ++_taskRequest;
    List<AgentTask> tasks;
    try {
      final rows = await app.client.tasks(app.current!.orgId, _session.agentId, _session.sessionId);
      tasks = rows.where((row) => row.visible).toList();
      if (!mounted || request != _taskRequest) return;
      _hiddenTasks = {for (final row in rows) if (!row.visible) ?row.sessionId};
    } catch (_) {
      tasks = [];
    }
    if (!mounted || request != _taskRequest) return;
    setState(() => _tasks = tasks);
    _publish();
    _showRead();
  }

  void _followUpEnded(String sessionId, AgentTask task) {
    if (!mounted || _session.sessionId != sessionId) return;
    final followUpId = task.followUp?.id;
    final taskSessionId = task.sessionId;
    setState(() {
      _tasks = [
        for (final row in _tasks)
          if (row.followUp != null &&
              ((followUpId != null && row.followUp!.id == followUpId) ||
                  (taskSessionId != null && row.sessionId == taskSessionId)))
            row.ended()
          else
            row,
      ];
    });
    _publish();
    _loadTasks();
  }

  void _openTask(AgentTask t, Agent? agent) =>
      openTaskThread(context, t,
          agent: agent,
          agentId: _session.agentId,
          agentName: _session.agentName,
          conversationId: _session.webchatConversationId);

  /// Transcript entries with each task card under the message that started it;
  /// tasks whose message isn't loaded go at the end.
  /// [placed] collects the tasks drawn so far; [rest] false leaves the others
  /// for a later part of the transcript.
  List<Entry> _withTasks(List<Entry> entries, Agent? agent, {Set<AgentTask>? placed, bool rest = true}) {
    final drawn = placed ?? <AgentTask>{};
    final out = <Entry>[];
    for (final e in entries) {
      out.add(e);
      if (e is AgentEntry && e.result == null && e.postId != null) {
        for (final t in _tasks.where((t) => t.openedForMessageId == e.postId)) {
          drawn.add(t);
          out.add(TaskEntry(t, t.sessionId == null ? null : () => _openTask(t, agent)));
        }
      }
    }
    if (!rest) return out;
    for (final t in _tasks.where((t) => !drawn.contains(t))) {
      out.add(TaskEntry(t, t.sessionId == null ? null : () => _openTask(t, agent)));
    }
    return out;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _titles?.removeListener(_renamed);
    _pr?.removeListener(_prChanged);
    _pr?.dispose();
    _chatHandle.dispose();
    _reads?.hide(this);
    _sub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  /// Approvals waiting in this conversation: every member session's, the oldest first (design §5.7).
  List<Approval> _pendingHere(ApprovalsController? approvals) {
    if (approvals == null) return const [];
    final ids = {for (final x in widget.conversation.sessions) x.sessionId, _session.sessionId};
    final out = [for (final id in ids) ...approvals.forSession(id)];
    final never = DateTime.fromMillisecondsSinceEpoch(0);
    out.sort((a, b) => (a.createdAt ?? never).compareTo(b.createdAt ?? never));
    return out;
  }

  /// The list says the member is in a turn (`prompting`; its activity state can still read idle), or it was
  /// active moments ago, so a reply may still be streaming when the conversation opens.
  static bool _mayBeWriting(SessionRow x) {
    if (x.status == 'prompting' || x.state == ActivityState.working) return true;
    final at = x.lastActivityAt;
    return at != null && DateTime.now().difference(at) < const Duration(minutes: 2);
  }

  /// The saved transcript stops before an answer: a question, a step. Then a reply may be on its way however old the
  /// list row is, and an agent that is only starting up sends no sign of it. A question of the agent's connects when it
  /// is answered.
  bool get _unanswered =>
      _items.isNotEmpty && const {ItemKind.user, ItemKind.reasoning, ItemKind.tool}.contains(_items.last.kind);

  Set<String> get _agentIds => widget.conversation.sessions.map((s) => s.agentId).toSet();

  Future<bool> _load({bool silent = false}) async {
    if (!silent) {
      // A full load starts over, also after a switch to another agent's session.
      setState(() {
        _loading = true;
        _pager = _newPager();
        _atLatest = false;
      });
    }
    final pager = _pager;
    // What was read before this visit, taken before the visit marks it read.
    final readBefore = silent ? null : LastReadStore.instance.read(_session.sessionId);
    final marksBefore = silent || !_merged ? null : _readMarksBefore();
    try {
      // A refresh keeps the older pages loaded so far.
      await (silent && pager.items.isNotEmpty ? pager.refresh() : pager.loadNewest());
      final mark = await readBefore;
      final marks = await marksBefore;
      if (!mounted || pager != _pager) return false;
      setState(() {
        if (!silent) _readMark = mark;
        if (marks != null) _readMarks = marks;
        _offline = false;
        _error = null;
        _loading = false;
      });
      _markRead();
      _publish();
      if (!silent) _seekFocus();
      _openLinkedThread();
      // A member that couldn't be read says nothing about its rows.
      return pager is! MergedPager || pager.offline.isEmpty;
    } catch (e) {
      if (!mounted || pager != _pager) return false;
      if (silent && _items.isNotEmpty) return false;
      setState(() {
        _loading = false;
        if (e is ApiException && e.status == 503) {
          _offline = true;
        } else {
          _error = e;
        }
      });
    }
    return false;
  }

  /// The linked message when it's on the main timeline (not in a thread).
  int? get _mainFocus => widget.threadRoot == null ? widget.focusSeq : null;

  /// Opens the thread a link names, once.
  void _openLinkedThread() {
    final root = widget.threadRoot;
    if (root == null || _threadOpened) return;
    if (_session.platform == 'slack' && (!_threaded || slackThreadId(root) == null)) return;
    _threadOpened = true;
    final agent = AppScope.read(context).orgData?.agent(_session.agentId);
    openThread(
      context,
      session: _session,
      rootId: root,
      agentIds: _agentIds,
      summary: _threads[root],
      agent: agent,
      focusSeq: widget.focusSeq,
    );
  }

  /// Pages back through history until the linked message is loaded.
  Future<void> _seekFocus() async {
    final seq = _mainFocus;
    if (seq == null) return;
    final pager = _pager;
    var guard = 0;
    while (mounted && pager == _pager && pager.hasOlder && !_items.any((i) => i.seq <= seq && (i.source == null || i.source == (widget.focusSessionId ?? _session.sessionId))) && guard++ < 100) {
      if (!await _loadOlder()) break; // that page failed
    }
  }

  Future<void> _share(String title) => showShareSession(context,
      session: _session, title: title, agent: AppScope.read(context).orgData?.agent(_session.agentId));

  /// Run details. Duration and tool calls are read from the transcript, so
  /// they are given only when it is complete (see [completeTranscript]).
  void _details() => showSessionDetails(
        context,
        session: _session,
        agent: AppScope.read(context).orgData?.agent(_session.agentId),
        transcript: _loading ? null : completeTranscript(_items, morePages: _pager.hasOlder, rootsView: _threaded),
      );

  /// The header's less-used actions, behind its "more" button.
  Future<void> _more({required String? url, required bool canRename}) async {
    final l = AppLocalizations.of(context);
    final pick = await showActionMenu<String>(context, cancel: l.cancel, actions: [
      if (canRename) MenuAction('rename', AppIcons.driveFileRenameOutline, l.sessionRename),
      MenuAction('details', AppIcons.infoOutline, l.details),
      if (url != null) MenuAction('open', AppIcons.openInNew, l.openIn(sourceName(l, widget.conversation.source))),
    ]);
    if (!mounted) return;
    switch (pick) {
      case 'rename':
        await _renameSession();
      case 'details':
        _details();
      case 'open':
        await launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication);
    }
  }

  /// Adds the next older page; every tap goes one page further back, until
  /// the start of the conversation. False when the page failed (the button
  /// stays available).
  Future<bool> _loadOlder() async {
    final pager = _pager;
    if (!pager.hasOlder || _loadingOlder) return false;
    setState(() => _loadingOlder = true);
    final ok = await pager.loadOlder();
    if (mounted) setState(() => _loadingOlder = false);
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final conv = widget.conversation;
    final s = _session;
    final agent = app.orgData?.agent(s.agentId);
    final title = _title ?? l.untitled;
    // A sign-in without write access can't save one.
    final canRename = _rename != null && app.canWrite;
    final url = s.threadUrl ?? conv.threadUrl;
    final state = s.state;
    final stateText = switch (state) {
      ActivityState.working => l.stateRunning,
      ActivityState.awaiting => l.stateWaiting,
      ActivityState.idle => l.stateIdle,
    };
    final place = conv.place ?? sourceName(l, conv.source);
    final approvals = app.approvals;
    final canShare = consoleUri(app, '-', 'sessions') != null;

    Widget body;
    if (_loading) {
      body = const Center(child: Spinner());
    } else if (_offline) {
      body = StateView(
          icon: AppIcons.cloudOff,
          title: l.offlineTitle(s.agentName),
          body: l.offlineBody,
          actionLabel: l.tryAgain,
          onAction: _load);
    } else if (_error != null && _items.isEmpty) {
      body = StateView(
          icon: AppIcons.errorOutline, title: errorText(l, _error!), actionLabel: l.tryAgain, onAction: _load);
    } else {
      // Older pages are a list of their own, so adding one leaves the rest in place.
      final earlier = _pager.earlier;
      final recent = _pager.recent;
      DateTime? startOf(List<TranscriptItem> part) => part.isEmpty ? null : part.first.ts ?? s.lastActivityAt;
      final placed = <AgentTask>{};
      final results = s.isWebchat && s.coordinator && !s.subsession && _agentIds.length == 1
          ? CoordinatorResults(
              threads: _threads.values,
              tasks: _tasks,
              hidden: _hiddenTasks,
              onDelivery: _refreshSoon,
              openThread: (root) => _openThread(root, agent),
              openTask: (task) => _openTask(task, agent),
            )
          : null;
      final hideTaskPosts = s.isWebchat && s.subsession;
      List<Entry> project(List<TranscriptItem> rows) {
        if (hideTaskPosts) rows = rows.where((i) => i.taskReply == null).toList();
        return _threaded
            ? threadedEntries(rows, _threads, (root) => _openThread(root, agent),
                slack: s.platform == 'slack', results: results)
            : entriesFromTranscript(rows, results: results);
      }
      // "New" goes above the first row that arrived since this was last read here.
      final newSeq = newDividerSeq(_items, _readMark);
      final newRow = _merged
          ? mergedNewDivider(_items, _readMarks)
          : (newSeq == null ? null : _items.where((i) => i.seq == newSeq).firstOrNull);
      List<Entry> part(List<TranscriptItem> items, {required bool rest}) {
        final first = startOf(items);
        final cut = newRow == null ? -1 : items.indexWhere((i) => identical(i, newRow));
        final entries = cut < 0
            ? project(items)
            : [
                ...project(items.sublist(0, cut)),
                NewDividerEntry(timeUs: items[cut].timeUs),
                ...project(items.sublist(cut)),
              ];
        return [
          // The divider leads when the part starts with the new rows.
          if (cut == 0) entries.removeAt(0),
          if (first != null) TimeEntry(listTime(first)),
          ...(_threaded ? entries : _withTasks(entries, agent, placed: placed, rest: rest)),
        ];
      }

      final older = part(earlier, rest: false);
      final header = part(recent, rest: true);
      // One member's record: say so when it isn't the primary's (a merged timeline is everyone's).
      if (!_merged && _primaryAgent != null && s.agentId != _primaryAgent) {
        final note = NoticeEntry(l.viewingRecordOf(agent?.label ?? s.agentName));
        (older.isEmpty ? header : older).insert(0, note);
      }
      // A member whose record can't be read now (its machine is offline) is named; one hidden from this
      // person (403/404) is left out quietly.
      final pager = _pager;
      if (pager is MergedPager) {
        for (final m in pager.sources.where((m) => pager.offline.contains(m.session.sessionId))) {
          header.insert(0, NoticeEntry(l.recordUnavailable(app.orgData?.agent(m.session.agentId)?.label ?? m.session.agentName)));
        }
      }
      body = ListenableBuilder(
        listenable: approvals ?? ValueNotifier(0),
        builder: (context, _) => ChatView(
          // A merged timeline keeps one chat whichever agent is the focus.
          key: ValueKey(_merged ? 'conversation:${conv.key}' : s.sessionId),
          handle: _chatHandle,
          coordinatorActions: s.isWebchat && s.coordinator && !s.subsession && conv.sessions.length == 1
              ? CoordinatorActions(
                  sessionId: s.sessionId,
                  agentId: s.agentId,
                  threads: _threads,
                  items: _items,
                  tasks: _tasks,
                  openThread: (root) => _openThread(root, agent),
                  openTask: (task) => _openTask(task, agent),
                )
              : null,
          agent: agent,
          agentId: s.agentId,
          agentName: s.agentName,
          sessionId: s.sessionId,
          platform: s.platform,
          // The box stays the same one whichever agent of a merged timeline it writes to.
          draftKey: _merged && !s.isWebchat ? 'm:${conv.key}' : null,
          firstMessage: widget.firstMessage,
          focusSeq: _mainFocus,
          focusSource: _merged ? (widget.focusSessionId ?? _session.sessionId) : null,
          // Only the session the link names: not another agent's in the switcher.
          fillRequestId: s.sessionId == (widget.focusSessionId ?? widget.conversation.primary.sessionId)
              ? widget.fillRequestId
              : null,
          conversationId: s.webchatConversationId,
          recipient: _recipients.length > 1 && _recipients.any((x) => x.sessionId == s.sessionId)
              ? (busy) => RecipientChip(name: agent?.label ?? s.agentName, onTap: busy ? null : _pickRecipient)
              : null,
          // A webchat conversation's members are its roster until the chat connects and `ready` says.
          roster: s.isWebchat ? _agentIds.toList() : const [],
          byAuthor: _agentIds.length > 1,
          onRoster: conv.sessions.length > 1 ? _openParticipants : null,
          // A webchat conversation opened while an agent may still be writing picks the reply up live.
          attachOnOpen: s.isWebchat && (_activity > 0 || _unanswered || conv.sessions.any(_mayBeWriting)),
          activity: _activity,
          usage: s.usage,
          model: s.model ?? agent?.model,
          onReload: () => _load(silent: true),
          onTurnDone: () {
            _load(silent: true);
            _loadTasks();
            _prBranchStale = true;
            _pr?.turnEnded();
          },
          runDefaults: RunDefaults(
              model: s.model ?? agent?.model, effort: s.effort, permissionMode: s.permissionMode, agent: agent),
          header: header,
          results: results,
          hideTaskPosts: hideTaskPosts,
          older: older,
          onAtLatest: (at) {
            _atLatest = at;
            _markRead();
          },
          earlier: _pager.hasOlder
              ? Center(
                  child: TextButton(
                      onPressed: _loadingOlder ? null : _loadOlder,
                      child: Text(_loadingOlder ? l.loadingShort : l.loadEarlier)))
              : null,
          trailing: [
            for (final a in _pendingHere(approvals))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ApprovalCard(key: ValueKey(a.id), approval: a, controller: approvals!),
              ),
          ],
        ),
      );
    }

    // The side panel's button (the Mac), or the workspace sheet's.
    Widget panelButton(SessionPanel panel) => ListenableBuilder(
          listenable: panel,
          builder: (context, _) => HeaderButton(
            tooltip: panel.shown ? l.hideSidePanel : l.showSidePanel,
            selected: panel.shown,
            onPressed: panel.toggle,
            icon: AppIcons.viewSidebarOutlined,
            badge: panel.shown ? null : _tasks.where((t) => t.running).length,
          ),
        );

    // The Mac: one row as on the web console's session page.
    if (isMacOS) {
      final humans = _humans();
      return Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(SessionHeaderBar.height + 1),
          child: ListenableBuilder(
            listenable: approvals ?? ValueNotifier(0),
            builder: (context, _) => SessionHeaderBar(
              title: title,
              state: state,
              source: conv.source,
              place: conv.place,
              url: url,
              coordinator: s.coordinator,
              parentId: _info?.parentId,
              parentTitle: _info?.parentTitle,
              agents: [
                for (final x in conv.sessions)
                  HeaderAgent(session: x, agent: app.orgData?.agent(x.agentId), focused: x.sessionId == s.sessionId),
              ],
              people: [for (final e in humans.entries) (e.key, e.value)],
              onFocus: (id) => _focus(id),
              approvals: _pendingHere(approvals),
              controller: approvals,
              onRename: canRename ? _renameSession : null,
              onDetails: _details,
              onShare: canShare ? () => _share(title) : null,
              trailing: _panel == null ? null : panelButton(_panel!),
            ),
          ),
        ),
        body: body,
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: navTitleSpacing(context),
        toolbarHeight: 60,
        title: Column(crossAxisAlignment: navTitleAlign, children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(mainAxisSize: MainAxisSize.min, children: [
            StatusDot(color: sessionDot(p, state), size: 8),
            const SizedBox(width: 6),
            Flexible(
              child: Text([s.agentName, place, stateText].where((x) => x.isNotEmpty).join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
            ),
            if (s.coordinator) ...[
              const SizedBox(width: 6),
              Tooltip(
                message: l.coordinatorTip,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.hubOutlined, size: 12, color: p.brandText),
                  const SizedBox(width: 3),
                  Text(l.sessionCoordinator, style: TextStyle(fontSize: 12, color: p.brandText)),
                ]),
              ),
            ],
          ]),
        ]),
        actions: [
          // Several agents: their faces open the participants sheet, where one is picked as the focus.
          if (conv.sessions.length > 1) RoomFaces(agents: _members(app), onTap: _openParticipants),
          // A task's page: back to the conversation it belongs to, as the console's header does.
          if (_info?.parentId case final parent?)
            IconButton(
              tooltip: l.taskOfOpen(_info?.parentTitle?.trim().isNotEmpty == true ? _info!.parentTitle!.trim() : l.untitled),
              onPressed: () => openSessionPage(context, parent),
              icon: Icon(AppIcons.subdirectoryArrowRight),
            ),
          if (_panel case final panel?)
            // The workspace is in the side panel; this shows or hides it.
            panelButton(panel)
          else
            IconButton(
              tooltip: l.workspaceTooltip,
              onPressed: () => openWorkspace(
                context,
                WorkspaceRef(
                    agentId: s.agentId,
                    agentName: s.agentName,
                    sessionId: s.sessionId,
                    agent: agent,
                    title: title,
                    conversationId: s.webchatConversationId),
                tasks: _tasks,
                threads: _threadList,
                onOpenThread: (root) => _openThread(root, agent),
                onFollowUpEnded: (task) => _followUpEnded(s.sessionId, task),
                pullRequest: _pr,
                pullRequestActions: _prActions,
              ),
              icon: Badge(
                isLabelVisible: _tasks.any((t) => t.running),
                label: Text('${_tasks.where((t) => t.running).length}'),
                backgroundColor: p.online,
                child: Icon(AppIcons.inventory2Outlined),
              ),
            ),
          // Share has a button of its own, as in the console.
          if (canShare)
            IconButton(tooltip: l.shareSession, onPressed: () => _share(title), icon: Icon(AppIcons.iosShare)),
          // Rename, Details and "Open in …" share one button; Details alone gets its own.
          if (url == null && !canRename)
            IconButton(tooltip: l.details, onPressed: _details, icon: Icon(AppIcons.infoOutline))
          else
            IconButton(
              tooltip: l.moreActions,
              onPressed: () => _more(url: url, canRename: canRename),
              icon: Icon(AppIcons.moreVert),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: body,
    );
  }
}
