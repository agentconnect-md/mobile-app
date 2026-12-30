import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/models.dart';
import '../../core/api/runtime_models.dart';
import '../../core/auth/app_state.dart';
import '../../core/webchat/legacy_task_calls.dart';
import '../../core/read_state.dart';
import '../../core/webchat/addressing.dart';
import '../../core/webchat/attach_tray.dart';
import '../../core/webchat/attachments.dart';
import '../../core/webchat/chat_controller.dart';
import '../../core/webchat/frames.dart' show PostFrame;
import '../../core/webchat/roster_edit.dart';
import '../../core/coordinator.dart' show capabilitySource, roomBlock;
import '../../core/draft_store.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/theme.dart';
import '../approvals/approval_parts.dart' show RunningSteps;
import '../home/home_screen.dart' show SendButton;
import '../sessions/task_results.dart';
import 'attachment_views.dart';
import 'bubbles.dart';
import 'mcp_approval_card.dart';
import 'agent_picker.dart' show chatAgents;
import 'new_room.dart' show roomBlockShort, roomRefusalText;
import 'composer_commands.dart';
import 'context_ring.dart';
import 'coordinator_live_turn.dart';
import 'live_turn.dart';
import 'mentions.dart';
import 'run_settings.dart';
import 'saved_questions.dart';
import 'transcript_scroll.dart';
import '../nav.dart' show openRotatedConversation;
import '../../ui/icons.dart';
import '../../ui/adaptive.dart';
import '../../ui/desktop_keys.dart';
import '../../ui/platform.dart';
import '../../ui/widgets.dart';
import '../sessions/coordinator_actions.dart';

/// A conversation surface: [header] entries (stored transcript, empty state),
/// then the live chat (in memory only), then the message box.
///
/// The live connection opens on the first send: reading a conversation does
/// not start a chat. A webchat session resumes its conversation; another
/// session continues by its session token; a 403/409 turns the box into a
/// read-only note.
class ChatView extends StatefulWidget {
  const ChatView({
    super.key,
    required this.agent,
    required this.agentId,
    required this.agentName,
    this.sessionId,
    this.conversationId,
    this.taskConversationId,
    this.header = const [],
    this.older = const [],
    this.earlier,
    this.onAtLatest,
    this.headerSliver,
    this.trailing = const [],
    this.firstMessage,
    this.draft,
    this.onTurnDone,
    this.onReload,
    this.coordinatorActions,
    this.model,
    this.hint,
    this.footnote,
    this.runDefaults,
    this.thread,
    this.anyThread = false,
    this.results,
    this.hideTaskPosts = false,
    this.focusSeq,
    this.focusSource,
    this.fillRequestId,
    this.attachPolicy,
    this.linkSessionId,
    this.linkThread,
    this.platform,
    this.continuationThread = false,
    this.readOnly = false,
    this.connectOnOpen = false,
    this.recipient,
    this.roster = const [],
    this.rosterEdit,
    this.onRoster,
    this.byAuthor = false,
    this.attachOnOpen = false,
    this.activity = 0,
    this.handle,
    this.draftController,
    this.draftKey,
    this.usage,
  });

  /// The session's last reported usage: the context ring's numbers until the
  /// live session reports its own.
  final SessionUsage? usage;

  /// The session whose transcript seqs the header's messages carry, for their
  /// share links (default [sessionId]); a task-held thread writes to the task
  /// but shows the coordinator's rows.
  final String? linkSessionId;
  final String? linkThread;

  /// Where the conversation is (`slack`, `webchat`, …), which decides how its messages' Markdown is read.
  final String? platform;

  /// Resolve the grant and relay capability before enabling sends.
  final bool connectOnOpen;

  /// Above the box in a chat thread several agents answered in: which one the message continues (design §5.6).
  /// Given whether a turn runs, since the choice can't change then.
  final Widget Function(bool busy)? recipient;

  /// The conversation's agents as known before the chat connects (its `ready` roster wins once it does).
  final List<String> roster;

  /// A conversation still on its new-chat page, whose agents may change (design §5.1 `canEditRoster`); else null.
  final RosterEdit? rosterEdit;

  /// Opens the conversation's participants; the roster summary that stands in for run settings calls it.
  final VoidCallback? onRoster;

  /// Several agents wrote here (a chat thread several agents answered in, too): each message shows its author.
  final bool byAuthor;

  /// A reply may be being written right now: connect on open and pick it up (`attach`), instead of waiting
  /// for a first send.
  final bool attachOnOpen;

  /// Goes up whenever the server says this conversation moved: a reply started elsewhere is then looked for (`attach`)
  /// while nothing runs here.
  final int activity;

  /// Lets the screen around the chat post a standalone turn (a pull request's Auto-fix) and know when it can.
  final ChatHandle? handle;
  final bool readOnly;
  final bool continuationThread;

  /// An optional caller-owned controller that stays stable for this view's key.
  final MentionTextController? draftController;

  /// Names the box its unsent text is kept under, where the session or conversation it writes to may change.
  final String? draftKey;

  /// The thread this box writes in (see [ChatController.thread]).
  final String? thread;

  /// A task's own continuation (see [ChatController.anyThread]).
  final bool anyThread;

  final CoordinatorResults? results;
  final bool hideTaskPosts;

  /// A message a link names: scrolled to and briefly highlighted once shown.
  final int? focusSeq;

  /// The member session [focusSeq] belongs to in a merged timeline, whose seqs repeat across members.
  final String? focusSource;

  /// [e] is the message a link names.
  bool _isFocus(Entry e) {
    if (focusSeq == null || entrySeq(e) != focusSeq) return false;
    final want = focusSource, src = entrySource(e);
    return want == null || src == null || src == want;
  }

  /// A Fill card a link names (`?fill=<requestId>`): the chat connects and
  /// asks for it (`fill_open`) as soon as the view opens.
  final String? fillRequestId;

  /// What the box may attach. Null: a new chat or a web chat takes images and
  /// files; another session's continuation asks the server
  /// (`continuationAttachments`).
  final AttachPolicy? attachPolicy;

  /// Message box placeholder (default "Message `agent`…").
  final String? hint;

  /// Small text under the box instead of the run chips ("Goes to this task only").
  final String? footnote;

  /// Shows the model / permission chips and the run settings sheet.
  final RunDefaults? runDefaults;
  final Agent? agent;
  final String agentId;
  final String agentName;
  final String? sessionId;

  /// For a webchat session: the conversation to resume (see [ChatController]).
  final String? conversationId;

  /// For a task's own thread: the coordinator's conversation, where the task's questions wait.
  final String? taskConversationId;
  final List<Entry> header;

  /// Entries from pages older than the one the view opened on, oldest first.
  /// Kept apart from [header] so adding a page leaves the view where it is.
  final List<Entry> older;

  /// Shown above everything (the "Load earlier messages" button).
  final Widget? earlier;

  /// Told whether the view shows the latest row, when it opens and whenever
  /// that changes: the conversation counts as read up to there.
  final ValueChanged<bool>? onAtLatest;

  /// Shown instead of [header] when set (e.g. the new-chat intro).
  final Widget? headerSliver;

  /// Widgets after the transcript (in-session approval cards).
  final List<Widget> trailing;
  final String? firstMessage;

  /// Text the message box opens with, not sent (ignored with [draftController]).
  final String? draft;
  final VoidCallback? onTurnDone;

  /// Reads the stored transcript again; false when that failed.
  final Future<bool> Function()? onReload;
  final CoordinatorActions? coordinatorActions;
  final String? model;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> with WidgetsBindingObserver {
  late final _text = widget.draftController ?? MentionTextController(text: widget.draft);
  final _field = FocusNode();

  /// The `@` mention being typed (multi-agent rooms only), and the @ list row the keyboard is on.
  ({int start, String query})? _mention;
  int _mentionIndex = 0;

  /// The `/` skill last picked: its owner narrows the send while its token still leads.
  CommandPick? _commandPick;
  final _list = GlobalKey<TranscriptScrollState>();
  ChatController? _chat;
  bool _wasBusy = false;
  final _focusKey = GlobalKey();

  /// The "New" divider's row: the view opens on it when it is off screen.
  final _newKey = GlobalKey();
  int? _focused;
  bool _highlight = false;

  /// Brings the linked message into view once it's in [ChatView.header].
  void _maybeFocus() {
    final seq = widget.focusSeq;
    if (seq == null || _focused == seq) return;
    if (!widget.header.any(widget._isFocus) && !widget.older.any(widget._isFocus)) return;
    _focused = seq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _focusKey.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 300));
      setState(() => _highlight = true);
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _highlight = false);
      });
    });
  }

  AttachTray? _tray;

  // The box's unsent text and attachments ([DraftStore]): who is signed in, and the box they are kept under.
  AppState? _app;
  String? _owner;
  late String? _box = _boxNow();
  String? _keptText;

  /// Its conversation, once it has one; else its session, else the agents a new chat is with: what was meant for one
  /// agent never comes up in a room with more. A thread has its own. Null: a new chat that opened with a message or
  /// text of its own (from Home, an artifact), which leaves what was typed for a new chat before alone.
  String? _boxNow() {
    if (widget.draftKey case final key?) return key;
    final conversation = widget.conversationId ?? ((_chat?.items.isNotEmpty ?? false) ? _chat?.conversationId : null);
    final session = widget.sessionId;
    if ((conversation == null || conversation.isEmpty) && session == null && _prefilled) return null;
    final base = conversation != null && conversation.isNotEmpty
        ? 'c:$conversation'
        : session != null
            ? 's:$session'
            : _newBox;
    return widget.thread == null || widget.anyThread ? base : '$base/t:${widget.thread}';
  }

  bool get _prefilled => widget.firstMessage != null || (widget.draft ?? '').trim().isNotEmpty;

  /// A new chat's box, whichever agent was picked first.
  String get _newBox => 'n:${({widget.agentId, ...widget.roster}.toList()..sort()).join(',')}';

  /// Its account is still signed in: signing out forgot its drafts.
  bool get _keeps => _owner != null && (_app?.accounts.any((a) => DraftStore.ownerOf(a) == _owner) ?? false);

  /// Puts what was typed here before back into an empty box. Text the page opens with stays.
  void _restoreText() {
    if (widget.readOnly) return;
    _app = AppScope.read(context);
    final account = _app!.current;
    if (account == null) return;
    _owner = DraftStore.ownerOf(account);
    _keptText = _text.text;
    if (_text.text.isNotEmpty || widget.firstMessage != null) return;
    final store = DraftStore.instance;
    void restore() {
      final box = _box;
      final kept = box == null ? null : store.read(_owner!, box);
      if (kept == null || _text.text.isNotEmpty) return;
      _keptText = kept;
      _setDraft(kept);
    }

    if (store.loaded) return restore();
    unawaited(store.load().then((_) {
      if (mounted) restore();
    }));
  }

  void _keepText() {
    _keptText = _text.text;
    final box = _box;
    if (_keeps && box != null) DraftStore.instance.write(_owner!, box, _text.text);
  }

  /// A chat that got its conversation keeps its draft there from now on.
  void _syncBox() {
    final now = _boxNow();
    if (now == _box) return;
    final before = _box;
    // Agents added or removed before the first message, and something waits for just those already: neither may be lost.
    if (before != null &&
        before.startsWith('n:') &&
        (now?.startsWith('n:') ?? false) &&
        _keeps &&
        DraftStore.instance.has(_owner!, now!)) {
      Set<String> agents(String box) => box.substring(2).split(',').toSet();
      // Only added (an @ pick does it mid-sentence): what is being written stays in view and in its box, which nobody
      // new sees. Otherwise the boxes change places, so nothing meant for the ones left is kept for the one removed.
      final writing = _text.text.trim().isNotEmpty || !(_tray?.isEmpty ?? true);
      if (writing && agents(now).containsAll(agents(before))) return;
      return _swapBox(before, now);
    }
    _box = now;
    if (!_keeps) return;
    if (before != null) DraftStore.instance.write(_owner!, before, '');
    if (now != null && _text.text.isNotEmpty) DraftStore.instance.write(_owner!, now, _text.text);
  }

  /// Puts away what is unsent for [from] and takes out what waits for [to].
  void _swapBox(String from, String to) {
    final store = DraftStore.instance;
    final owner = _owner!;
    store.write(owner, from, _text.text);
    _box = to;
    final text = store.read(owner, to) ?? '';
    _keptText = text;
    _setDraft(text);
    if (_tray case final tray?) {
      final kept = store.unstash(owner, to);
      _tray = _newTray(tray.orgId, tray.uploads, tray.transfer);
      if (kept != null) _tray!.adopt(kept);
      _tray!.addListener(_onTray);
      tray.removeListener(_onTray);
      store.stash(owner, from, tray);
    }
  }

  AttachTray _newTray(String org, bool uploads, FileTransferConfig? transfer) => AttachTray(
        client: AppScope.read(context).client,
        orgId: org,
        agentId: widget.agentId,
        uploads: uploads,
        transfer: transfer,
      );

  void _onTray() {
    if (mounted) setState(() {});
  }

  /// The page closes: its attachments stay with its text. A new chat that never got its conversation leaves both for the
  /// next one with these agents, unless something waits there already.
  void _closeBox() {
    final tray = _tray;
    tray?.removeListener(_onTray);
    final store = DraftStore.instance;
    var box = _box;
    if (box == null && _keeps && !store.has(_owner!, _newBox)) {
      box = _newBox;
      if (_text.text != widget.draft) store.write(_owner!, box, _text.text);
    }
    if (tray == null) return;
    _keeps && box != null ? store.stash(_owner!, box, tray) : tray.dispose();
  }

  void _onDraftChanged() {
    if (_text.text.trimLeft().startsWith('/')) _loadSkills();
    _syncMention();
    if (_text.text != _keptText) _keepText();
    setState(() {});
  }

  /// Finds the `@` mention at the caret; text still composing after the `@` neither filters nor closes the list.
  void _syncMention() {
    final v = _text.value;
    final sel = v.selection;
    ({int start, String query})? next;
    if ((_multi || _editable) && sel.isValid && sel.isCollapsed) {
      final composing = v.isComposingRangeValid && !v.composing.isCollapsed && v.composing.start < sel.baseOffset;
      next = (composing ? mentionQueryAt(v.text, v.composing.start) : null) ?? mentionQueryAt(v.text, sel.baseOffset);
    }
    if (next?.start != _mention?.start || next?.query != _mention?.query) _mentionIndex = 0;
    _mention = next;
  }

  /// The room's members as the composer names them, primary first.
  List<MentionCandidate> _members() {
    final app = AppScope.read(context);
    final c = _chat;
    final ids = c != null && c.roster.isNotEmpty ? [for (final p in c.roster) p.agentId] : widget.roster;
    MentionCandidate member(String id) {
      final a = app.orgData?.agent(id);
      return MentionCandidate(id, a?.label ?? shortAgentId(id), a);
    }
    return [for (final id in ids) member(id)];
  }

  List<RosterName> _rosterNames() => [for (final m in _members()) RosterName(m.agentId, m.name)];

  /// The agents may still change here (design §5.1 `canEditRoster`).
  bool get _editable => widget.rosterEdit != null;

  /// What the @ list offers for the text after `@`: the members, then agents a pick would add (while it can).
  List<MentionCandidate> _mentionMatches() {
    final m = _mention;
    if (m == null || !(_multi || _editable)) return const [];
    final q = m.query.toLowerCase();
    final members = _members();
    final out = [for (final c in members) if (c.name.toLowerCase().contains(q)) c];
    final edit = widget.rosterEdit;
    if (edit == null || !edit.canAdd) return out;
    final l = AppLocalizations.of(context);
    final data = AppScope.read(context).orgData;
    final inRoom = {for (final c in members) c.agentId};
    for (final a in chatAgents(data?.agents)) {
      if (inRoom.contains(a.id) || !a.label.toLowerCase().contains(q)) continue;
      final block = roomBlock(a, data?.machines);
      out.add(MentionCandidate(a.id, a.label, a, adds: true, blocked: block == null ? null : roomBlockShort(l, block)));
    }
    return out;
  }

  /// Replaces the whole `@` token with `@Name ` and keeps typing after it.
  void _pickMention(MentionCandidate c) {
    final m = _mention;
    if (m == null || !c.pickable) return;
    final t = _text.text;
    if (m.start >= t.length || t[m.start] != '@') return;
    final end = mentionSpanEnd(t, m.start);
    final inserted = '@${c.name} ';
    final next = t.substring(0, m.start) + inserted + t.substring(end);
    _mention = null;
    _text.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: m.start + inserted.length));
    _field.requestFocus();
    if (c.adds) _join(c, m.start, inserted);
  }

  /// Adds [c], picked from the @ list; if it can't join, the `@Name ` it put in goes back out unless edited since.
  Future<void> _join(MentionCandidate c, int start, String inserted) async {
    final edit = widget.rosterEdit;
    if (edit == null) return;
    final after = _text.text;
    final ok = await edit.add(c.agentId, notice: AppLocalizations.of(context).agentJoined(c.name));
    if (ok || !mounted || _text.text != after || !after.startsWith(inserted, start)) return;
    _text.value = TextEditingValue(
        text: after.substring(0, start) + after.substring(start + inserted.length),
        selection: TextSelection.collapsed(offset: start));
  }

  /// The "@" button: an `@` at the caret, which opens the list.
  void _insertAt() {
    final v = _text.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final before = v.text.substring(0, sel.start);
    // Glued to a word an `@` addresses no one: a space goes first.
    final inserted = before.isNotEmpty && isMentionNameChar(before[before.length - 1]) ? ' @' : '@';
    _text.value = TextEditingValue(
        text: before + inserted + v.text.substring(sel.end),
        selection: TextSelection.collapsed(offset: before.length + inserted.length));
    _field.requestFocus();
  }

  /// Hardware keys while the @ list is open: ↑↓ move, Return or Tab picks, Esc closes; a composing IME keeps them.
  KeyEventResult _mentionKey(FocusNode _, KeyEvent e) {
    final matches = _mentionMatches();
    if (matches.isEmpty || e is KeyUpEvent) return KeyEventResult.ignored;
    final v = _text.value;
    if (v.isComposingRangeValid && !v.composing.isCollapsed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final n = matches.length;
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      final step = k == LogicalKeyboardKey.arrowDown ? 1 : n - 1;
      // Dimmed rows are skipped.
      var i = _mentionIndex.clamp(0, n - 1);
      for (var tries = 0; tries < n; tries++) {
        i = (i + step) % n;
        if (matches[i].pickable) break;
      }
      setState(() => _mentionIndex = i);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.tab) {
      if (e is KeyDownEvent) _pickMention(matches[_mentionIndex.clamp(0, n - 1)]);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      setState(() => _mention = null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// A standalone turn may go now: the chat may send and nothing runs or waits in it.
  bool get _standaloneReady {
    if (widget.readOnly) return false;
    final c = _chat;
    if (widget.connectOnOpen && c?.conn != ChatConn.ready) return false;
    return c == null || c.standaloneIdle;
  }

  bool _sendStandalone(String text) {
    if (!_standaloneReady) return false;
    return _ensure().sendStandalone(text);
  }

  void _attachHandle(ChatHandle? h) => h?._attach(() => _standaloneReady, _sendStandalone);

  /// When the app left the front (phones), to tell the chat how long it was away.
  DateTime? _awaySince;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) DraftStore.instance.flushPending();
    // The Mac app is never suspended: its socket stays watched.
    if (isMacOS) return;
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _awaySince ??= DateTime.now();
      case AppLifecycleState.resumed:
        final since = _awaySince;
        _awaySince = null;
        if (since != null) _chat?.foreground(DateTime.now().difference(since));
      default:
    }
  }

  late final _questions = SavedQuestions(
    sessionId: () => widget.sessionId,
    taskConversation: () => widget.taskConversationId,
    readSession: (id) async {
      final app = AppScope.read(context);
      return (await app.client.session(app.current!.orgId, id)).$1;
    },
    chat: () => _chat,
    openChat: _ensure,
    conversationChat: (conversation, session, agent) {
      final app = AppScope.read(context);
      return ChatController(
        client: app.client,
        orgId: app.current!.orgId,
        agentId: agent ?? widget.agentId,
        sessionId: session,
        conversationId: conversation,
      )..connect();
    },
    // A task's question can wait in its coordinator's conversation, whatever this chat may do.
    canAnswer: () =>
        !widget.readOnly &&
        AppScope.read(context).canWrite &&
        (widget.anyThread || _chat?.conn != ChatConn.readOnly),
    reload: () async => await widget.onReload?.call() ?? false,
    changed: () {
      if (mounted) setState(() {});
    },
  );

  void _syncQuestions() =>
      _questions.sync(widget.older.followedBy(widget.header), _chat?.items ?? const []);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(_syncQuestions);
    });
    _attachHandle(widget.handle);
    _restoreText();
    _text.addListener(_onDraftChanged);
    widget.rosterEdit?.addListener(_onRosterEdit);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadModels();
      if (!mounted || widget.readOnly) return;
      if (widget.connectOnOpen || widget.attachOnOpen) _ensure();
      _initAttach();
    });
    final fill = widget.fillRequestId;
    if (fill != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensure().openFill(fill);
      });
    }
    final first = widget.firstMessage;
    if (first != null && first.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _send(first));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _taskCalls?.dispose();
    _questions.dispose();
    widget.handle?._detach(_sendStandalone);
    _reads?.hide(this);
    _quiet?.cancel();
    _chat?.removeListener(_onChat);
    _chat?.dispose();
    _closeBox();
    DraftStore.instance.flushPending();
    _text.removeListener(_onDraftChanged);
    widget.rosterEdit?.removeListener(_onRosterEdit);
    if (widget.draftController == null) _text.dispose();
    _field.dispose();
    super.dispose();
  }

  void _onRosterEdit() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ChatView old) {
    super.didUpdateWidget(old);
    _syncBox();
    final was = old.runDefaults?.agent ?? old.agent;
    if (was?.daemonId != _runAgent?.daemonId || was?.runtime != _runAgent?.runtime) _loadModels();
    if (old.coordinatorActions?.sessionId != widget.coordinatorActions?.sessionId ||
        old.coordinatorActions?.agentId != widget.coordinatorActions?.agentId) {
      _taskCalls?.dispose();
      _taskCalls = null;
      _observedReady = _coordinatorReady = false;
    }
    if (old.handle != widget.handle) {
      old.handle?._detach(_sendStandalone);
      _attachHandle(widget.handle);
    }
    if (old.rosterEdit != widget.rosterEdit) {
      old.rosterEdit?.removeListener(_onRosterEdit);
      widget.rosterEdit?.addListener(_onRosterEdit);
    }
    // The session refreshes its transcript when a turn ends; once that holds
    // the live turn, the stored rows take the live copy's place.
    if (widget.results == null || old.sessionId != widget.sessionId) _pendingResults.clear();
    if (_pendingResults.isNotEmpty) {
      for (final e in widget.older.followedBy(widget.header).whereType<AgentEntry>()) {
        _pendingResults.remove(e.result?.messageId);
      }
    }
    _syncQuestions();
    _settle();
    if (old.activity != widget.activity && widget.attachOnOpen) {
      // Connecting and asking both notify, which can't happen during a build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensure().probe();
      });
    }
  }

  // Independent of the ordinary live tail: dropping a settled turn must
  // never drop an unsaved publication or resurrect it after a reconnect.
  final _pendingResults = <String, PostFrame>{};

  void _onTaskPost(PostFrame post) {
    final reply = post.taskReply!;
    final results = widget.results;
    if (results == null || _pendingResults.containsKey(reply.messageId)) return;
    if (widget.older.followedBy(widget.header).whereType<AgentEntry>().any(
        (e) => e.result?.messageId == reply.messageId)) {
      return;
    }
    // Refresh even for an unknown task. Only the saved history can admit it.
    results.onDelivery?.call();
    if (results.knows(reply)) setState(() => _pendingResults[reply.messageId] = post);
  }

  Iterable<AgentEntry> _liveResults(CoordinatorResults results) sync* {
    for (final post in _pendingResults.values) {
      final (text, files) = splitFilesMarker(post.text);
      yield AgentEntry(text, postId: post.postId, agentId: post.agentId, images: post.images, files: files,
          timeUs: post.timeUs, result: results.resolve(post.taskReply!, root: post.thread));
    }
  }

  (List<Entry>, List<Entry> Function(List<Entry>)) _transcriptGroups() {
    final results = widget.results;
    if (results == null) return (groupTools(widget.older), groupTools);
    // Deduplicate across earlier and recent rows before grouping adjacent tool calls.
    final seen = <String>{};
    final older = groupTools(mergeTaskResults(widget.older, seen));
    return (
      older,
      (rows) => groupTools(mergeTaskResults([...rows, ..._liveResults(results)], seen)),
    );
  }

  /// The last transcript seq stored when the live chat began showing a turn:
  /// stored rows after it are that turn's, and stay hidden while the live
  /// copy shows (see `live_turn.dart`). Null when no live turn is shown.
  int? _liveMark;

  /// The chat has been quiet since its last turn for a while.
  bool _waited = false;
  Timer? _quiet;

  /// How long after a turn the stored transcript is given to hold it by its
  /// reply, before whatever is stored is taken as the turn.
  static const _settleWait = Duration(seconds: 3);

  /// [ChatView.header] without the stored copy of the turns shown live.
  List<Entry> get _storedShown {
    final mark = _liveMark;
    final c = _chat;
    if (mark == null || c == null || c.items.isEmpty) return widget.header;
    return widget.coordinatorActions == null
        ? storedBesideLive(widget.header, mark, c.items)
        : storedBesideCoordinatorTurn(widget.header, mark, c.items);
  }

  /// The stored rows and the live items to draw, a turn picked up mid-reply without what is saved of it.
  ({List<Entry> stored, List<LiveItem> live}) get _shown {
    final c = _chat;
    if (c == null) return (stored: widget.header, live: const []);
    return c.pickedUp
        ? withoutSaved(widget.older, _storedShown, c.items)
        : (stored: _storedShown, live: c.items);
  }

  /// Lets the live copy of finished turns go once the stored transcript
  /// holds them. The rows swap in place: nothing is listed twice or moves.
  void _settle() {
    final c = _chat;
    final mark = _liveMark;
    if (c == null || mark == null || c.busy || c.streaming || c.items.isEmpty) return;
    final tail = widget.header.sublist(storedBefore(widget.header, mark));
    final stored = widget.coordinatorActions == null
        ? liveTurnStored(tail, c.items, waited: _waited)
        : coordinatorTurnStored(tail, c.items, waited: _waited);
    // A turn picked up mid-reply may have been saved before its replay came: nothing of it is left to show.
    final replayed = c.pickedUp && !hasTurnContent(_shown.live);
    if (!stored && !replayed) return;
    c.dropSettled(whole: replayed || !_waited);
    _quiet?.cancel();
    _liveMark = null;
    _waited = false;
    _sentCount = 0;
  }

  ChatController _ensure() {
    final existing = _chat;
    if (existing != null) return existing;
    final app = AppScope.read(context);
    final c = ChatController(
      client: app.client,
      orgId: app.current!.orgId,
      agentId: widget.agentId,
      sessionId: widget.sessionId,
      conversationId: widget.conversationId,
      thread: widget.thread,
      anyThread: widget.anyThread,
      continuationThread: widget.continuationThread,
      onTaskPost: widget.results == null ? null : _onTaskPost,
      hideTaskPosts: widget.hideTaskPosts,
      newRoster: widget.sessionId == null && widget.conversationId == null ? widget.roster : const [],
    )
      ..attachOnReady = widget.attachOnOpen
      ..addListener(_onChat);
    _chat = c;
    widget.rosterEdit?.attach(c);
    c.connect();
    return c;
  }

  /// A new chat: its read state, once the chat has a conversation.
  ReadState? _reads;

  LegacyTaskCalls? _taskCalls;
  bool _observedReady = false;
  bool _coordinatorReady = false;

  void _observeTaskCalls(ChatController chat) {
    final actions = widget.coordinatorActions;
    if (actions == null || chat.multi || chat.sessionId != actions.sessionId) return;
    final app = AppScope.read(context);
    final org = app.current!.orgId;
    final probes = _taskCalls ??= LegacyTaskCalls(
      actions.sessionId,
      (id, offset) => app.client.toolBody(org, actions.sessionId, id, offset: offset),
      () {
        if (mounted) setState(() {});
      },
    );
    final ready = chat.conn == ChatConn.ready;
    if (ready && !_coordinatorReady && _observedReady) widget.onTurnDone?.call();
    _observedReady |= ready;
    _coordinatorReady = ready;
    probes.observe(
      tools: actions.liveTools(chat.items, activeTurnId: chat.activeTurnId),
      working: chat.busy || chat.streaming,
      ready: ready,
    );
  }

  String _toolTitle(ChatController chat) {
    final title = chat.statusTool ?? '';
    final actions = _multi ? null : widget.coordinatorActions;
    if (actions != null &&
        actions.liveTools(chat.items, activeTurnId: chat.activeTurnId).any((tool) => tool.title == title)) {
      return 'sendMessage';
    }
    return title;
  }

  void _onChat() {
    final c = _chat!;
    _syncBox();
    _observeTaskCalls(c);
    _syncQuestions();
    // A refused multi-agent creation sent nothing: its text and attachments go back into the box.
    if (c.takeUnsent() case final back?) {
      if (back.text.isNotEmpty) _text.text = _text.text.trim().isEmpty ? back.text : '${back.text}\n\n${_text.text}';
      _tray?.restore(back.images, back.files);
    }
    // A chat started here has no session yet: it is read through its
    // conversation, whose session the lists hold once the agent has it.
    final conversation = c.conversationId;
    if (widget.sessionId == null && conversation != null && conversation.isNotEmpty) {
      _reads ??= AppScope.read(context).reads;
      _reads?.showConversation(this, conversation);
    }
    if ((_wasBusy && !c.busy) || _turnsOver != c.turnsOver) widget.onTurnDone?.call();
    _turnsOver = c.turnsOver;
    widget.handle?._changed();
    _wasBusy = c.busy;
    if (c.items.isEmpty) _liveMark = null;
    if (_liveMark == null && hasTurnContent(c.items)) _liveMark = lastSeq(widget.header) ?? -1;
    // Once the chat goes quiet, the stored transcript is read again in case
    // the turn was saved after the first refresh.
    _quiet?.cancel();
    _waited = false;
    if (_liveMark != null && !c.busy && !c.streaming && c.items.isNotEmpty) {
      _quiet = Timer(_settleWait, () {
        if (!mounted) return;
        setState(() {
          _waited = true;
          _settle();
        });
        if (_liveMark != null) widget.onTurnDone?.call();
      });
    }
    // A notice held while the turn ran goes out now, as a turn of its own.
    if (!c.busy && _notices.isNotEmpty) _send(_notices.removeAt(0));
    if (mounted) setState(() {});
    // Sending goes to the latest row; otherwise the list follows only while
    // the person is already there.
    final sent = c.items.where((i) => i.kind == LiveKind.user).length;
    if (sent > _sentCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _list.currentState?.toLatest());
    }
    _sentCount = sent;
  }

  /// The [ChatController.turnsOver] seen so far.
  int _turnsOver = 0;

  /// Messages sent live so far, to tell a send from other chat activity.
  int _sentCount = 0;

  Agent? get _runAgent => widget.runDefaults?.agent ?? widget.agent;

  /// What the agent's runtime offers: the models with their names, and their settings.
  RuntimeOffer _offer() => AppScope.read(context).orgData?.offerOf(_runAgent) ?? RuntimeOffer.none;
  List<RuntimeModel> _offered() => _offer().models;

  Future<void> _loadModels() async {
    if (widget.runDefaults == null && widget.model == null) return;
    await AppScope.read(context).orgData?.loadModels(_runAgent);
    if (mounted) setState(() {});
  }

  Future<void> _openRun() async {
    final chat = _ensure();
    final d = widget.runDefaults!;
    await _loadModels();
    if (!mounted) return;
    await showRunSettings(context, chat: chat, defaults: d, offer: _offer());
  }

  List<SkillRow>? _skills;

  /// The agents [_skills] were asked for.
  String? _skillsFor;

  /// The agent's skills, asked once when a `/` is first typed; in a multi-agent room each member's, by owner.
  Future<void> _loadSkills() async {
    final ids = _multi ? [for (final m in _members()) m.agentId] : [widget.agentId];
    final key = ids.join(' ');
    if (_skillsFor == key) return;
    _skillsFor = key;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    // A member whose skills can't be listed offers none; console commands still work.
    final lists = await Future.wait([
      for (final id in ids)
        app.client.runtimeCommands(org, id).then((v) => v, onError: (Object _) => const <RuntimeCommand>[]),
    ]);
    if (!mounted || _skillsFor != key) return;
    setState(() => _skills = [
          for (final (i, id) in ids.indexed)
            for (final c in lists[i])
              if (c.isSkill) SkillRow(c, ids.length > 1 ? id : null),
        ]);
  }

  /// Several agents answer here: each message shows its author and run settings aren't offered.
  bool get _multi {
    final c = _chat;
    return c != null && c.roster.isNotEmpty ? c.multi : widget.roster.length > 1;
  }

  /// How many agents the conversation has, from `ready` once connected.
  int get _rosterCount {
    final c = _chat;
    return c != null && c.roster.isNotEmpty ? c.participants : widget.roster.length;
  }

  /// The console commands the toolbar would allow right now.
  List<ControlCommand> _controls() {
    final l = AppLocalizations.of(context);
    final c = _chat;
    final app = AppScope.read(context);
    final out = <ControlCommand>[];
    if (c?.busy == true) out.add(const ControlCommand(ControlName.stop));
    if (_canStartOver()) out.add(const ControlCommand(ControlName.newSession));
    final d = widget.runDefaults;
    // Settings change from chat only where the agent lets people in its chats change them.
    final runtime = d != null && (_runAgent?.chatSettings ?? true) && widget.footnote == null && c?.conn != ChatConn.readOnly && app.canWrite && !_multi;
    if (!runtime) return out;
    final offer = _offer();
    final offered = offer.models;
    final RunOptions(:models, :model, :efforts, :effort, permissions: perms, permission: perm, :fastMode, fast: on) =
        RunOptions.of(c, d, offer);
    if (models != null && models.isNotEmpty) {
      out.add(ControlCommand(ControlName.model, [for (final m in models) ControlChoice(m, modelName(m, offered), current: m == model)]));
    }
    if (efforts != null && efforts.isNotEmpty) {
      out.add(ControlCommand(
          ControlName.effort, [for (final e in efforts) ControlChoice(e, effortLabel(l, _runAgent?.runtime, e), current: e == effort)]));
    }
    if (perms != null && perms.isNotEmpty) {
      out.add(ControlCommand(ControlName.permission,
          [for (final m in perms) ControlChoice(m, permissionLabel(l, m).$1, current: m == perm)]));
    }
    if (fastMode) {
      out.add(ControlCommand(ControlName.fast,
          [ControlChoice('on', l.fastOn, current: on), ControlChoice('off', l.fastOff, current: !on)]));
    }
    return out;
  }

  /// `/new` starts the conversation over: a web chat with one agent that already began, where the agent's daemon and
  /// the relay take it.
  bool _canStartOver() {
    final c = _chat;
    final app = AppScope.read(context);
    final conversation = c?.conversationId ?? widget.conversationId;
    if (conversation == null || conversation.isEmpty || widget.thread != null || widget.anyThread) return false;
    if (widget.sessionId == null && !(c?.items.any((i) => i.kind == LiveKind.user) ?? false)) return false;
    if (_multi || widget.readOnly || c?.conn == ChatConn.readOnly || !app.canWrite) return false;
    if (!(c?.features?.contains(newSessionFeature) ?? true)) return false;
    final agent = widget.agent ?? app.orgData?.agent(widget.agentId);
    if (agent == null) return false;
    return capabilitySource(agent, app.orgData?.machines ?? const [])?.features.contains(newSessionFeature) ?? false;
  }

  Future<void> _startOver() async {
    final chat = _ensure();
    final did = await chat.newSession();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    chat.addNotice(switch ((did.ok, did.reason)) {
      (true, 'rotated') => l.newSessionRotated,
      (true, 'cleared') => l.newSessionCleared,
      (true, _) => l.newSessionEmpty,
      (false, 'busy') => l.newSessionBusy,
      (false, 'unavailable') => l.newSessionFailed,
      (false, final why) => l.newSessionRefused(why),
    });
    widget.onTurnDone?.call();
    final agent = widget.agent;
    final conversation = chat.conversationId ?? widget.conversationId;
    if (did.ok && did.reason == 'rotated' && agent != null && conversation != null) {
      openRotatedConversation(context, agent, conversation);
    }
  }

  /// Runs a console command (with its chosen value) and takes its line out
  /// of the draft: nothing of it goes to the agent.
  void _runControl(ControlCommand cmd, String? value) {
    final chat = _ensure();
    switch (cmd.name) {
      case ControlName.stop:
        chat.cancel();
      case ControlName.newSession:
        unawaited(_startOver());
      case ControlName.model:
        if (value != null) RunOptions.setModel(chat, widget.runDefaults!, _offer(), value);
      case ControlName.effort:
        if (value != null) chat.setEffort(value);
      case ControlName.permission:
        if (value != null) chat.setPermissionMode(value);
      case ControlName.fast:
        if (value != null) chat.setFast(value == 'on');
    }
    _text.clear();
  }

  void _pick(CommandRow row) {
    switch (row) {
      case ControlRow(:final command):
        if (command.choices == null) {
          _runControl(command, null);
        } else {
          // Second level: the choices, narrowed by what's typed next.
          _setDraft('/${command.word} ');
        }
      case ChoiceRow(:final command, :final choice):
        _runControl(command, choice.value);
      case SkillRow(:final skill, :final owner):
        _setDraft('/${skill.name} ');
        _commandPick = owner == null ? null : CommandPick(owner, skill.name);
    }
  }

  void _setDraft(String t) {
    _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  /// A typed console command is run (or refused) here, never sent as text.
  /// True when [t] was one.
  bool _interceptCommand(String t) {
    final d = parseCommandDraft(t);
    final name = d == null ? null : controlForWord(d.word);
    if (d == null || name == null) return false;
    final cmd = _controls().where((c) => c.name == name).firstOrNull;
    final choices = cmd?.choices;
    if (cmd != null && choices == null) {
      _runControl(cmd, null);
    } else if (cmd != null && d.arg.isNotEmpty && matchChoices(choices!, d.arg).isNotEmpty) {
      _runControl(cmd, matchChoices(choices, d.arg).first.value);
    } else if (cmd != null) {
      _setDraft('/${cmd.word} ');
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).commandUnavailable(d.word))));
    }
    return true;
  }

  /// Decides what the box may attach, then sets up the tray (none: no
  /// attach button). Files need the deployment's file transfer and a daemon
  /// that fetches uploads; otherwise one image goes inline.
  Future<void> _initAttach() async {
    if (!mounted) return;
    final app = AppScope.read(context);
    final org = app.current?.orgId;
    if (org == null) return;
    var policy = widget.attachPolicy;
    if (policy == null) {
      if (widget.sessionId != null && widget.conversationId == null) {
        try {
          policy = await app.client.continuationAttachments(org, widget.sessionId!);
        } catch (_) {
          policy = AttachPolicy.none;
        }
      } else {
        policy = AttachPolicy.imagesAndFiles;
      }
    }
    if (policy == AttachPolicy.none || !mounted) return;
    FileTransferConfig? transfer;
    if (policy == AttachPolicy.imagesAndFiles) {
      try {
        transfer = await app.client.fileTransfer();
      } catch (_) {}
    }
    final daemonId = (widget.agent ?? app.orgData?.agent(widget.agentId))?.daemonId;
    Machine? daemon;
    for (final m in app.orgData?.machines ?? const <Machine>[]) {
      if (m.id == daemonId) daemon = m;
    }
    // An unlisted daemon may still fetch uploads: the server says when not.
    final daemonOk = daemon == null ||
        (daemon.features.contains(fileTransferFeature) && daemon.features.contains(uploadPreviewsFeature));
    if (!mounted) return;
    setState(() {
      final tray = _tray = _newTray(org, transfer != null && daemonOk, transfer);
      // What was picked here before, while the app runs.
      if (_owner case final owner?) {
        final box = _box;
        final kept = box == null ? null : DraftStore.instance.unstash(owner, box);
        if (kept != null) tray.adopt(kept);
      }
      tray.addListener(_onTray);
    });
  }

  Future<void> _pickAttachments() async {
    final l = AppLocalizations.of(context);
    final tray = _tray;
    if (tray == null || tray.room <= 0) return;
    final choice = await showActionMenu<String>(
      context,
      cancel: l.cancel,
      note: tray.uploads ? null : l.attachOneImageNote,
      actions: [
        MenuAction('photos', AppIcons.photoLibraryOutlined, l.attachPhotos),
        // No camera capture on the Mac (the image picker has none there).
        if (!isMacOS) MenuAction('camera', AppIcons.photoCameraOutlined, l.attachCamera),
        if (tray.uploads) MenuAction('files', AppIcons.attachFile, l.attachFiles),
      ],
    );
    if (choice == null || !mounted) return;
    final picked = <(String, Uint8List, String?)>[];
    var tooBig = 0;
    try {
      final picker = ImagePicker();
      // HEIC photos come back as JPEG once a size or quality is asked for.
      const edge = 2560.0;
      switch (choice) {
        case 'photos':
          final xs = tray.room > 1
              ? await picker.pickMultiImage(maxWidth: edge, maxHeight: edge, imageQuality: 90, limit: tray.room)
              : [?await picker.pickImage(source: ImageSource.gallery, maxWidth: edge, maxHeight: edge, imageQuality: 90)];
          for (final x in xs) {
            picked.add((x.name, await x.readAsBytes(), x.mimeType));
          }
        case 'camera':
          final x = await picker.pickImage(source: ImageSource.camera, maxWidth: edge, maxHeight: edge, imageQuality: 90);
          if (x != null) picked.add((x.name, await x.readAsBytes(), x.mimeType));
        case 'files':
          final xs = tray.room > 1 ? await openFiles() : [?await openFile()];
          final limit = tray.transfer?.singlePutMax;
          for (final x in xs) {
            if (limit != null && await x.length() > limit) {
              tooBig++;
              continue;
            }
            picked.add((x.name, await x.readAsBytes(), null));
          }
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.attachPickFailed)));
      return;
    }
    if (!mounted) return;
    final skipped = tray.add(picked);
    if (skipped > 0 || tooBig > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tooBig > 0 ? l.attachTooLarge : l.attachLimit(tray.max))));
    }
  }

  /// Notices the agent has to hear (a decided approval), held while its turn runs.
  final List<String> _notices = [];

  /// Tells the agent [text] as a turn of its own: now, or once the running turn ends.
  void _notify(String text) {
    if (_chat?.busy ?? false) {
      _notices.add(text);
    } else {
      _send(text);
    }
  }

  /// Something is in the box: text or an attachment.
  bool get _hasDraft {
    final tray = _tray;
    return _text.text.trim().isNotEmpty || (tray != null && !tray.isEmpty);
  }

  /// An agent is being added or removed: sending waits for the roster it goes to.
  bool get _rosterPending => widget.rosterEdit?.pending ?? false;

  bool get _canSend {
    final tray = _tray;
    if (widget.connectOnOpen && _chat?.conn != ChatConn.ready) return false;
    if (_rosterPending) return false;
    if (tray != null && !tray.ready) return false;
    return _hasDraft;
  }

  void _send([String? text]) {
    if (widget.readOnly || (widget.connectOnOpen && _chat?.conn != ChatConn.ready)) return;
    if (text == null && _rosterPending) return;
    final t = (text ?? _text.text).trim();
    final tray = text == null ? _tray : null;
    final hasFiles = tray != null && !tray.isEmpty;
    if (t.isEmpty && !hasFiles) return;
    if (text == null && _interceptCommand(t)) return;
    if (tray != null && !tray.ready) return;
    final chat = _ensure();
    // A relay that predates file previews would refuse the turn.
    final f = chat.features;
    if (hasFiles &&
        f != null &&
        !f.contains(uploadPreviewsFeature) &&
        tray.items.any((p) => p.uploaded?.preview != null)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).attachNeedsRelay)));
      return;
    }
    // While a turn runs this steers it or waits in the queue (see [ChatController.send]).
    final (images, files) = hasFiles ? tray.take() : (const <ImageAttachment>[], const <UploadedFile>[]);
    // Typed `@Name`s and a picked skill's owner narrow a multi-agent send; none: everyone.
    final pick = text == null ? _commandPick : null;
    if (text == null) _commandPick = null;
    final mentions = text == null && _multi ? sendMentions(_rosterNames(), t, pick) : null;
    chat.send(t, images: images, files: files, mentions: mentions);
    if (text == null) _text.clear();
  }


  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final app = AppScope.of(context);
    final c = _chat;
    final multi = _multi;
    final byAuthor = multi || widget.byAuthor;
    final shown = _shown;
    final live = c == null ? const <Entry>[] : entriesFromLive(shown.live, app.current?.userName, byAgent: byAuthor);
    final (older, groupTools) = _transcriptGroups();
    final entries = groupTools([...shown.stored, ...live]);
    final status = c == null
        ? null
        : c.conn == ChatConn.connecting && c.busy
            ? l.statusConnecting
            : c.missesConnection || (widget.connectOnOpen && c.conn == ChatConn.lost)
                ? l.statusLost
                : c.waitingApproval
                    ? l.statusWaitingApproval
                    : c.statusLine == 'tool'
                        ? l.usingTool(_toolTitle(c))
                        : c.statusLine == 'thinking'
                            ? l.statusThinking
                            : null;
    final readOnly = widget.readOnly || c?.conn == ChatConn.readOnly ||
        (widget.connectOnOpen && c?.conn == ChatConn.failed);
    final mcpConversation = c?.conversationId ?? widget.conversationId;
    _maybeFocus();
    final focusing = widget.focusSeq != null && _focused != null;
    final mentionRows = readOnly ? const <MentionCandidate>[] : _mentionMatches();
    final mentioning = mentionRows.isNotEmpty;
    final rows = readOnly || mentioning ? const <CommandRow>[] : commandRows(_text.text, _controls(), _skills ?? const []);
    final roster = multi ? _rosterNames() : const <RosterName>[];
    _text
      ..roster = roster
      ..highlight = p.link;
    final pick = _commandPick;
    final routedTo = sendMentions(roster, _text.text, pick);
    final suggestion = readOnly || _text.text.isNotEmpty ? null : c?.suggestion;
    Agent? agentOf(String id) => app.orgData?.agent(id);
    final actions = multi ? null : widget.coordinatorActions;
    // The live projection emits one row for each item. Retain the source
    // identities alongside those same rows as the timeline orders them.
    final liveItems = actions == null || c == null
        ? const <LiveItem>[]
        : byAuthor
            ? groupLiveByAgent(shown.live)
            : shown.live;
    final liveSources = {for (final (index, item) in liveItems.indexed) live[index]: item};
    final project = actions?.projector(_taskCalls?.evidence ?? const {}, liveSources: liveSources);
    final copies = answerCopies(older.followedBy(entries), streaming: c != null && (c.busy || c.streaming));
    // A question's saved row and its live copy may sit in both parts of the list; one of them holds its state.
    final asked = <String?>{};
    Widget row(Entry e, {bool showAuthor = true}) => EntryView(
          key: widget._isFocus(e)
              ? _focusKey
              : e is NewDividerEntry
                  ? _newKey
                  : e is ElicitEntry && asked.add(e.item.requestId)
                      ? _questions.keyOf(e.item)
                      : null,
          entry: e is ElicitEntry ? ElicitEntry(_questions.itemOf(e.item), source: e.source) : e,
          agent: widget.agent,
          sessionId: widget.linkSessionId ?? widget.sessionId,
          linkThread: widget.linkThread ?? widget.thread,
          platform: widget.platform,
          chat: c,
          questions: _questions,
          redactTool: actions == null ? null : (tool) => actions.redactsTool(tool, liveId: liveSources[tool]?.key),
          highlight: _highlight && widget._isFocus(e),
          agentOf: byAuthor ? agentOf : null,
          showAuthor: showAuthor,
          copyText: copies[e],
        );
    // In a multi-agent room a message right after another of the same agent doesn't repeat its author.
    List<Widget> rowsOf(List<Entry> grouped) {
      // Project onto the selected timeline parts, after any result ordering
      // and deduplication. Group the remaining tool rows for display.
      final list = project == null ? grouped : projectGroupedTimeline(grouped, project);
      return [
        for (final (k, e) in list.indexed)
          row(e,
              showAuthor: !byAuthor ||
                  e is! AgentEntry ||
                  k == 0 ||
                  list[k - 1] is! AgentEntry ||
                  (list[k - 1] as AgentEntry).agentId != e.agentId),
      ];
    }
    return Column(children: [
      Expanded(
        child: RunningSteps(
          titles: runningSteps(entries),
          child: TranscriptScroll(
            key: _list,
            messageCount: entries.where((e) => e is UserEntry || e is AgentEntry).length,
            openAtLatest: widget.focusSeq == null,
            openAt: _newKey,
            onFollowing: widget.onAtLatest,
            // While landing on a linked message, build every row so it can be found.
            buildAll: focusing && !_highlight && _focusKey.currentContext == null,
            earlier: [
              ?widget.earlier,
              ...rowsOf(older),
            ],
            rows: [
              if (widget.headerSliver != null && live.isEmpty) widget.headerSliver!,
              ...rowsOf(entries),
              ...widget.trailing,
              // MCP writes the agent asked for here, waiting for the conversation's owner.
              // Asked over REST, so it shows before the chat connects (which waits for a first send).
              if (mcpConversation != null && !readOnly && app.canWrite && app.current != null)
                McpApprovalStrip(
                  key: ValueKey('mcp:$mcpConversation'),
                  client: app.client,
                  orgId: app.current!.orgId,
                  agentId: widget.agentId,
                  conversationId: mcpConversation,
                  // Where tasks write under this conversation's grant, each answers its own.
                  raisedHere: widget.thread != null ||
                          widget.header.any(
                              (e) => e is ThreadFooterEntry || e is HandedEntry || e is InThreadEntry || e is TaskEntry)
                      ? mcpRaisedIn(widget.header)
                      : null,
                  turnRunning: c?.busy ?? false,
                  onDecided: _notify,
                ),
              if (multi && c != null)
                for (final lane in c.lanes.where((l) => !l.done)) _LaneStatus(lane: lane, agent: agentOf(lane.agentId))
              else if (status != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(36, 6, 0, 0),
                  child: Row(children: [
                    SizedBox(width: 12, height: 12, child: Spinner(strokeWidth: 1.5, color: p.tertiary)),
                    const SizedBox(width: 8),
                    Flexible(child: Text(status, style: TextStyle(color: p.secondary, fontSize: 13))),
                  ]),
                ),
              if (c?.offline == true)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(l.agentOffline(widget.agentName), style: TextStyle(color: p.paused, fontSize: 13)),
                ),
            ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: readablePadding(context, const EdgeInsets.fromLTRB(12, 4, 12, 10), max: 868),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (c?.note != null) ComposerNoteView(
                  chat: c!, agentName: widget.agentName, nameOf: (id) => app.orgData?.agent(id)?.label),
            if (widget.rosterEdit?.failure case final f? when !readOnly)
              ComposerNotice(
                text: rosterFailureText(l, f, (id) => app.orgData?.agent(id)?.label),
                onDismiss: widget.rosterEdit!.dismissFailure,
              ),
            // While the @ list is open these give way to it, so the keyboard leaves room for the transcript.
            if (c != null && !readOnly && !mentioning) QueuedMessages(chat: c),
            if (widget.recipient != null && !readOnly && !mentioning) widget.recipient!(c?.busy ?? false),
            if (multi && !readOnly && !mentioning)
              RoutingHint(names: [
                for (final id in routedTo) ?roster.where((r) => r.agentId == id).firstOrNull?.name,
              ]),
            readOnly
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: p.sunken,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.border)),
                  child: Text(l.readOnlyFooter,
                      textAlign: TextAlign.center, style: TextStyle(color: p.secondary, fontSize: 14)),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.border),
                    boxShadow: [BoxShadow(color: p.shadow, blurRadius: 3, offset: const Offset(0, 1))],
                  ),
                  padding: const EdgeInsets.fromLTRB(4, 2, 8, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_tray != null && !_tray!.isEmpty) _TrayStrip(tray: _tray!),
                    if (mentioning)
                      MentionList(
                          candidates: mentionRows,
                          active: _mentionIndex.clamp(0, mentionRows.length - 1),
                          onPick: _pickMention),
                    if (rows.isNotEmpty) _CommandList(rows: rows, onPick: _pick, ownerOf: multi ? agentOf : null),
                    if (suggestion != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ActionChip(
                            avatar: Icon(AppIcons.autoAwesomeOutlined, size: 16, color: p.secondary),
                            label: Text(suggestion, maxLines: 2, overflow: TextOverflow.ellipsis),
                            tooltip: l.useSuggestion,
                            // Fills an editable draft; never sent by itself.
                            onPressed: () => _setDraft(suggestion),
                          ),
                        ),
                      ),
                    // The Mac: Return sends, Shift-Return is a new line, and the
                    // box is ready to type in when the conversation opens.
                    sendOnReturn(
                      text: _text,
                      onSend: _send,
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: _mentionKey,
                        child: TextField(
                        controller: _text,
                        focusNode: _field,
                        autofocus: isMacOS,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: widget.hint ??
                              (multi ? l.messageAgents(_rosterCount) : l.messageAgent(widget.agentName)),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
                        ),
                      ),
                      ),
                    ),
                    Row(children: [
                      if (_tray != null)
                        IconButton(
                          tooltip: AppLocalizations.of(context).attach,
                          onPressed: _tray!.room > 0 ? _pickAttachments : null,
                          icon: Icon(AppIcons.addCircleOutline),
                        )
                      else
                        const SizedBox(width: 6),
                      if (multi || _editable)
                        IconButton(
                          tooltip: l.mentionAgent,
                          onPressed: _insertAt,
                          icon: Icon(AppIcons.alternateEmail),
                        ),
                      Expanded(
                        child: multi && widget.footnote == null
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: _RosterSummary(
                                    count: c != null && c.roster.isNotEmpty ? c.participants : widget.roster.length,
                                    onTap: widget.onRoster))
                            : widget.runDefaults != null && widget.footnote == null
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: RunChips(
                                    chat: c, defaults: widget.runDefaults!, models: _offered(), onOpen: _openRun),
                              )
                            : Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Text(
                                    widget.footnote ??
                                        switch (c?.run?.model ?? widget.model) {
                                          final model? => modelName(model, _offered()),
                                          null => '',
                                        },
                                    maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12)),
                              ),
                      ),
                      // Only when the session says how big its context window is.
                      // A session's context window: one agent's, so not shown for several.
                      if (!multi)
                      if ((c?.run?.contextSize ?? widget.usage?.contextSize) case final size?)
                        ContextRing(used: c?.run?.contextUsed ?? widget.usage?.contextUsed, size: size),
                      SendOrStopButton(
                        busy: c?.busy == true,
                        hasDraft: _hasDraft,
                        canSend: _canSend,
                        onSend: _send,
                        onStop: () => c?.cancel(),
                      ),
                    ]),
                  ]),
                ),
          ]),
        ),
      ),
    ]);
  }
}

/// The box's main button. While a turn runs and the box is empty it stops the
/// turn; with a draft it sends (the message steers the turn or is queued).
class SendOrStopButton extends StatelessWidget {
  const SendOrStopButton({
    super.key,
    required this.busy,
    required this.hasDraft,
    required this.canSend,
    required this.onSend,
    required this.onStop,
  });
  final bool busy;
  final bool hasDraft;
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    if (!busy || hasDraft) return SendButton(enabled: canSend, onPressed: onSend);
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Semantics(
      button: true,
      label: l.stop,
      child: Tooltip(
        message: l.stop,
        excludeFromSemantics: true,
        child: Material(
          color: p.accent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onStop,
            child: SizedBox(width: 40, height: 40, child: Icon(AppIcons.stop, color: Colors.white, size: 20)),
          ),
        ),
      ),
    );
  }
}

/// Messages sent while a turn was running, above the box in the order they
/// will go out, each with a control to take it back.
class QueuedMessages extends StatelessWidget {
  const QueuedMessages({super.key, required this.chat});
  final ChatController chat;

  @override
  Widget build(BuildContext context) {
    final queue = chat.queue;
    if (queue.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return ConstrainedBox(
      // Three rows, then it scrolls: the box stays in reach.
      constraints: const BoxConstraints(maxHeight: 150),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final q in queue)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                padding: const EdgeInsets.only(left: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.accessTime, size: 15, color: p.tertiary, semanticLabel: l.queuedMessage),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      q.text.isEmpty ? l.queuedAttachments(q.images.length + q.files.length) : q.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: p.secondary),
                    ),
                  ),
                  if (q.text.isNotEmpty && q.images.length + q.files.length > 0) ...[
                    const SizedBox(width: 8),
                    Icon(AppIcons.attachFile,
                        size: 14,
                        color: p.tertiary,
                        semanticLabel: l.queuedAttachments(q.images.length + q.files.length)),
                    Text('${q.images.length + q.files.length}', style: TextStyle(fontSize: 12, color: p.tertiary)),
                  ],
                  IconButton(
                    tooltip: l.cancelQueued,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => chat.cancelQueued(q),
                    icon: Icon(AppIcons.close, size: 16, color: p.secondary),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// What became of a message that didn't go out ([ChatController.note]),
/// above the box until dismissed or the next send.
class ComposerNoteView extends StatelessWidget {
  const ComposerNoteView({super.key, required this.chat, required this.agentName, this.nameOf});
  final ChatController chat;
  final String agentName;

  /// An agent's name by id: a note about one agent of a multi-agent room names it.
  final String? Function(String agentId)? nameOf;

  @override
  Widget build(BuildContext context) {
    final note = chat.note;
    if (note == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final about = note.agentId;
    final agentName = (about == null ? null : nameOf?.call(about)) ?? this.agentName;
    final text = switch (note.kind) {
      ComposerNoteKind.queueLost => l.queueDroppedLost(note.count),
      ComposerNoteKind.queueReadOnly => l.queueDroppedReadOnly(note.count),
      ComposerNoteKind.steerPaused => l.steerPaused(agentName),
      ComposerNoteKind.steerRefused => l.steerRefused(agentName),
      ComposerNoteKind.turnLost => l.turnLost(agentName),
      ComposerNoteKind.turnUnconfirmed => l.turnUnconfirmed(agentName),
      ComposerNoteKind.turnBusy => l.turnBusy(agentName),
      ComposerNoteKind.notParticipant => l.notParticipant(agentName),
      ComposerNoteKind.roomRefused => roomRefusalText(l, chat.roomRefusal, nameOf),
    };
    return ComposerNotice(text: text, onDismiss: chat.dismissNote);
  }
}

/// Why an agent couldn't be added or removed: the server's reason, its agent ids written as names.
String rosterFailureText(AppLocalizations l, RosterFailure f, String? Function(String agentId) nameOf) {
  final name = nameOf(f.agentId) ?? shortAgentId(f.agentId);
  return roomRefusalText(l, f.message, nameOf,
      fallback: f.adding ? l.addAgentFailed(name) : l.removeAgentFailed(name));
}

/// A line above the box about something that didn't happen, with a dismiss button.
class ComposerNotice extends StatelessWidget {
  const ComposerNotice({super.key, required this.text, required this.onDismiss});
  final String text;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        decoration: BoxDecoration(
          color: p.sunken,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        padding: const EdgeInsets.only(left: 12),
        child: Row(children: [
          Icon(AppIcons.errorOutline, size: 16, color: p.error),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(text, style: TextStyle(fontSize: 13, color: p.ink)),
            ),
          ),
          IconButton(
            tooltip: l.dismiss,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: onDismiss,
            icon: Icon(AppIcons.close, size: 16, color: p.secondary),
          ),
        ]),
      ),
    );
  }
}

/// The `/` and `!` picker above the box: console commands, then skills.
class _CommandList extends StatelessWidget {
  const _CommandList({required this.rows, required this.onPick, this.ownerOf});
  final List<CommandRow> rows;
  final void Function(CommandRow) onPick;

  /// A multi-agent room's agents by id: each skill row ends with its owner's avatar.
  final Agent? Function(String agentId)? ownerOf;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    String desc(ControlName n) => switch (n) {
          ControlName.stop => l.cmdStop,
          ControlName.newSession => l.cmdNew,
          ControlName.model => l.cmdModel,
          ControlName.effort => l.cmdEffort,
          ControlName.permission => l.cmdPermission,
          ControlName.fast => l.cmdFast,
        };
    // Its own Material: the box's background would otherwise hide the rows' ink.
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(top: 6),
        children: [
          for (final r in rows)
            switch (r) {
              ControlRow(:final command) => ListTile(
                  dense: true,
                  leading: Icon(command.name == ControlName.stop ? AppIcons.stopCircleOutlined : AppIcons.tune,
                      size: 18, color: p.accent),
                  title: Text('/${command.word}', style: mono(context, size: 13, color: p.ink)),
                  subtitle: Text(desc(command.name), maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => onPick(r),
                ),
              ChoiceRow(:final choice) => ListTile(
                  dense: true,
                  leading: Icon(choice.current ? AppIcons.radioButtonChecked : AppIcons.radioButtonOff,
                      size: 18, color: choice.current ? p.accent : p.borderStrong),
                  title: Text(choice.label, style: mono(context, size: 13, color: p.ink)),
                  onTap: () => onPick(r),
                ),
              SkillRow(:final skill, :final owner) => ListTile(
                  dense: true,
                  leading: Icon(AppIcons.boltOutlined, size: 18, color: p.secondary),
                  title: Text(['/${skill.name}', ?skill.hint].join(' '), style: mono(context, size: 13, color: p.ink)),
                  subtitle: skill.description.isEmpty
                      ? null
                      : Text(skill.description, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: owner == null || ownerOf == null ? null : _SkillOwner(id: owner, agent: ownerOf!(owner)),
                  onTap: () => onPick(r),
                ),
            },
        ],
      ),
      ),
    );
  }
}

/// Whose runtime offers a skill, in a multi-agent room: the agent's avatar, named for screen readers.
class _SkillOwner extends StatelessWidget {
  const _SkillOwner({required this.id, required this.agent});
  final String id;
  final Agent? agent;

  @override
  Widget build(BuildContext context) {
    final name = agent?.label ?? shortAgentId(id);
    return Semantics(
      label: name,
      child: ExcludeSemantics(
        child: AgentAvatar(iconUrl: agent?.iconUrl, runtime: agent?.runtime, name: name, size: 20, showDot: false),
      ),
    );
  }
}

/// The picked files above the box: a card each, with remove, progress and
/// retry.
class _TrayStrip extends StatelessWidget {
  const _TrayStrip({required this.tray});
  final AttachTray tray;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    return SizedBox(
      height: attachmentCardSize + 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        itemCount: tray.items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final a = tray.items[i];
          final busy = a.state == PendingState.preparing || a.state == PendingState.uploading;
          final failed = a.state == PendingState.failed;
          final overlay = Stack(children: [
            if (busy || failed)
              Positioned.fill(
                child: Container(
                  color: p.surface.withValues(alpha: 0.7),
                  alignment: Alignment.center,
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: Spinner(strokeWidth: 2))
                      : a.canRetry
                          ? IconButton(
                              tooltip: l.retry,
                              onPressed: () => tray.retry(a),
                              icon: Icon(AppIcons.refresh, color: p.error),
                            )
                          : Icon(AppIcons.errorOutline, color: p.error),
                ),
              ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: l.remove,
                visualDensity: VisualDensity.compact,
                onPressed: () => tray.remove(a),
                icon: Container(
                  decoration: BoxDecoration(color: p.ink.withValues(alpha: 0.6), shape: BoxShape.circle),
                  padding: const EdgeInsets.all(2),
                  child: Icon(AppIcons.close, size: 14, color: p.surface),
                ),
              ),
            ),
          ]);
          final card = a.isImage && (a.thumb != null || !failed)
              ? ImageCard(bytes: a.thumb, label: a.name, overlay: overlay)
              : FileCard(name: a.name, mimeType: a.mimeType, sizeText: fileSizeText(a.size), overlay: overlay);
          return SizedBox(
            width: attachmentCardSize,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              card,
              const SizedBox(height: 4),
              Text(
                failed ? _errorText(l, a.error) : a.state == PendingState.uploading ? l.attachUploading : '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: failed ? p.error : p.tertiary),
              ),
            ]),
          );
        },
      ),
    );
  }

  static String _errorText(AppLocalizations l, PendingError? e) => switch (e) {
        PendingError.unreadableImage => l.attachUnreadable,
        PendingError.tooLarge => l.attachTooLarge,
        PendingError.uploadsUnavailable => l.attachUploadsUnavailable,
        PendingError.daemonTooOld => l.attachDaemonTooOld,
        PendingError.network => l.attachNetwork,
        _ => l.attachFailed,
      };
}

/// One agent's lane of the running turn: who, and what it is doing.
class _LaneStatus extends StatelessWidget {
  const _LaneStatus({required this.lane, required this.agent});
  final ChatLane lane;
  final Agent? agent;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final what = lane.waitingApproval
        ? l.statusWaitingApproval
        : lane.statusLine == 'tool'
            ? l.usingTool(lane.statusTool ?? '')
            : lane.statusLine == 'thinking'
                ? l.statusThinking
                : l.laneWorking;
    final name = agent?.label ?? shortAgentId(lane.agentId);
    return Padding(
      padding: const EdgeInsets.fromLTRB(36, 6, 0, 0),
      child: Row(children: [
        SizedBox(width: 12, height: 12, child: Spinner(strokeWidth: 1.5, color: p.tertiary)),
        const SizedBox(width: 8),
        Flexible(
          child: Text('$name · $what',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.secondary, fontSize: 13)),
        ),
      ]),
    );
  }
}

/// Stands in for run settings in a multi-agent room, where each agent runs its own (design §5.8).
class _RosterSummary extends StatelessWidget {
  const _RosterSummary({required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final text = Text(AppLocalizations.of(context).agentsCount(count),
        maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(context, size: 12, color: p.secondary));
    if (onTap == null) return Padding(padding: const EdgeInsets.only(left: 4), child: text);
    return TextButton.icon(onPressed: onTap, icon: Icon(AppIcons.groupOutlined, size: 16), label: text);
  }
}

/// The chat on screen, seen from the screen around it: whether a standalone turn can go now, and posting one.
class ChatHandle extends ChangeNotifier {
  ChatHandle();

  /// A handle bound to a readiness check and a poster instead of a chat on screen (tests, previews).
  ChatHandle.bound(this._ready, this._send);

  bool Function()? _ready;
  bool Function(String text)? _send;

  /// Tells listeners that [ready] may have changed.
  void changed() => _changed();

  /// A standalone turn can be posted now (nothing runs, waits or is being steered).
  bool get ready => _ready?.call() ?? false;

  /// Posts [text] as a turn of its own; false when the chat was not ready and nothing was sent.
  bool post(String text) => _send?.call(text) ?? false;

  void _attach(bool Function() ready, bool Function(String) send) {
    _ready = ready;
    _send = send;
    _changed();
  }

  void _detach(bool Function(String) send) {
    if (_send != send) return;
    _ready = null;
    _send = null;
    _changed();
  }

  bool _soon = false;
  void _changed() {
    // The chat changes while it builds; listeners hear about it after the frame.
    if (_soon) return;
    _soon = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _soon = false;
      if (hasListeners) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}
