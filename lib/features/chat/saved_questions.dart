import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/api/models.dart';
import '../../core/webchat/chat_controller.dart';
import 'bubbles.dart';

/// Whether an open question can be answered here, and why not.
enum QuestionStanding {
  /// It takes an answer.
  open,

  /// Its session is being read for the first time.
  checking,

  /// Its session is no longer running, so nobody waits for an answer.
  over,

  /// It was asked in a chat app, which alone takes its answer.
  elsewhere,

  /// This person can't write in the conversation.
  noAccess,
}

/// The question cards of one chat view, live and saved.
///
/// A question is answered on the live stream's card when there is one, else
/// on its saved transcript row. Both draw the same [LiveItem], so what was
/// entered or sent survives one taking the other's place, and an outcome
/// either learns (an answer given in the console or on another device too)
/// settles the card.
///
/// The daemon says nothing about an answer it ignores: it takes one only on
/// the conversation the question was asked in. So after an answer went out
/// the transcript is read again, and a question still open there is offered
/// again with a note that the answer wasn't taken.
class SavedQuestions {
  SavedQuestions({
    required this.sessionId,
    required this.taskConversation,
    required this.readSession,
    required this.chat,
    required this.openChat,
    required this.conversationChat,
    required this.canAnswer,
    required this.reload,
    required this.changed,
  });

  /// The session of a row that doesn't name its own.
  final String? Function() sessionId;

  /// For a task's thread: its coordinator's conversation, as the screen knows it.
  final String? Function() taskConversation;
  final Future<SessionRow> Function(String sessionId) readSession;

  /// The view's chat, if it has one, and the same opened when it doesn't.
  final ChatController? Function() chat;
  final ChatController Function() openChat;

  /// A connected chat on another conversation than the view's own.
  final ChatController Function(String conversationId, String sessionId, String? agentId) conversationChat;
  final bool Function() canAnswer;

  /// Reads the transcript again; false when that failed.
  final Future<bool> Function() reload;
  final VoidCallback changed;

  static const _connectWait = Duration(seconds: 10);
  static const _statusEvery = Duration(seconds: 5);
  static const _statusWait = Duration(seconds: 3);

  final Map<String, LiveItem> _items = {};
  final Map<String, GlobalKey> _keys = {};
  final Map<String, String> _source = {};
  Set<String> _live = const {};
  final Set<String> _refused = {};
  final Map<String, int> _run = {};
  final Map<String, ChatController> _conversations = {};

  /// Sessions as last read; null when the read failed or says too little.
  final Map<String, SessionRow?> _sessions = {};
  final Map<String, DateTime> _readAt = {};
  final Map<String, Timer> _timers = {};
  final Set<String> _reading = {};
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    for (final t in _timers.values) {
      t.cancel();
    }
    for (final c in _conversations.values) {
      c.dispose();
    }
  }

  /// The one item drawn for [item]'s question.
  LiveItem itemOf(LiveItem item) => _items[item.requestId] ?? item;

  /// Keeps the card's state when its row moves in the list.
  GlobalKey keyOf(LiveItem item) => _keys.putIfAbsent(item.requestId ?? '', GlobalKey.new);

  /// Takes in the transcript's rows and the live chat's items.
  void sync(Iterable<Entry> stored, List<LiveItem> live) {
    final liveNow = <String>{};
    for (final i in live) {
      final id = i.requestId;
      if (i.kind != LiveKind.elicit || id == null) continue;
      liveNow.add(id);
      final had = _items[id];
      if (identical(had, i)) continue;
      if (had != null) {
        i
          ..elicitSending = had.elicitSending
          ..elicitSent = had.elicitSent
          ..elicitError = had.elicitError;
        if (had.elicitOutcome != null) _settle(i, had.elicitOutcome!, had.elicitLabel);
      }
      _items[id] = i;
    }
    _live = liveNow;
    final open = <String>{};
    for (final e in stored) {
      if (e is! ElicitEntry) continue;
      final saved = e.item;
      final id = saved.requestId;
      if (id == null) continue;
      final item = _items.putIfAbsent(id, () => saved);
      final outcome = saved.elicitOutcome;
      if (!identical(item, saved) && outcome != null && item.elicitOutcome != 'completed') {
        _settle(item, outcome, saved.elicitLabel);
      }
      final source = e.source ?? sessionId();
      if (source == null) continue;
      _source[id] = source;
      if (item.elicitOutcome == null && !liveNow.contains(id)) open.add(source);
    }
    open.forEach(_check);
  }

  void _settle(LiveItem item, String outcome, String? label) {
    item
      ..elicitOutcome = outcome
      ..elicitLabel = label
      ..elicitSending = false
      ..elicitSent = false
      ..elicitError = null;
  }

  QuestionStanding standing(LiveItem item) {
    final id = item.requestId;
    if (_live.contains(id)) return QuestionStanding.open;
    final source = _source[id];
    if (source != null && !_sessions.containsKey(source)) return QuestionStanding.checking;
    final session = _sessions[source];
    if (session != null && _isOver(session)) return QuestionStanding.over;
    if (session != null && !_answeredHere(session)) return QuestionStanding.elsewhere;
    if (_refused.contains(id) || !canAnswer()) return QuestionStanding.noAccess;
    return QuestionStanding.open;
  }

  /// The platform an [QuestionStanding.elsewhere] question was asked on.
  String platformOf(LiveItem item) => _sessions[_source[item.requestId]]?.platform ?? '';

  /// Only a state that surely isn't a running turn: anything else is offered.
  static bool _isOver(SessionRow s) =>
      const {'idle', 'closed'}.contains(s.status) && s.state == ActivityState.idle;

  /// Chats in AgentConnect, and sessions that no chat app mirrors.
  static bool _answeredHere(SessionRow s) => const {'webchat', 'hook', 'cron', 'dream'}.contains(s.platform);

  /// Reads the state of session [id], at most once per [_statusEvery].
  void _check(String id) {
    if (_disposed || _reading.contains(id) || (_timers[id]?.isActive ?? false)) return;
    final last = _readAt[id];
    final wait = last == null ? Duration.zero : _statusEvery - DateTime.now().difference(last);
    if (wait > Duration.zero) {
      _timers[id] = Timer(wait, () => _read(id));
    } else {
      _read(id);
    }
  }

  Future<void> _read(String id) async {
    _reading.add(id);
    // A slow answer doesn't hold the question back.
    _timers[id] = Timer(_statusWait, () {
      if (_sessions.containsKey(id)) return;
      _sessions[id] = null;
      changed();
    });
    SessionRow? row;
    try {
      row = await readSession(id);
      if (row.platform.isEmpty) row = null;
    } catch (_) {}
    _reading.remove(id);
    if (_disposed) return;
    _timers.remove(id)?.cancel();
    _readAt[id] = DateTime.now();
    final was = _sessions[id];
    _sessions[id] = row;
    // The list can trail the turn that asks: "not running" is read once more.
    if (row != null && _isOver(row) && (was == null || !_isOver(was))) _check(id);
    changed();
  }

  /// Sends [value] (null dismisses), connecting first if needed. True once it
  /// went out; whether the agent took it shows on the card.
  Future<bool> answer(LiveItem item, Object? value) {
    final id = item.requestId;
    if (id == null || item.elicitSending || item.elicitSent || item.elicitOutcome != null) return Future.value(false);
    _items.putIfAbsent(id, () => item);
    final sent = Completer<bool>();
    unawaited(_deliver(id, value, sent));
    return sent.future;
  }

  /// Another answer is wanted: the last one got no verdict.
  void reopen(LiveItem item) {
    if (!item.elicitSent || item.elicitOutcome != null) return;
    _run[item.requestId!] = (_run[item.requestId!] ?? 0) + 1;
    item.elicitSent = false;
    changed();
  }

  /// The connections to answer on, in the order to try them.
  ///
  /// A task asks on its coordinator's conversation, but a turn started by a
  /// reply in the task's thread asks on the task's own continuation, and the
  /// saved row doesn't say which. Each ignores the other's questions, so the
  /// answer goes to the conversation first and then to the continuation.
  List<List<ChatController Function()>> _ways(String id, LiveItem item) {
    if (_live.contains(id)) return [[openChat]];
    final session = _sessions[_source[id]];
    final told = session != null && session.isWebchat && session.subsession ? session.channelId : null;
    final conversation = told ?? taskConversation() ?? '';
    final own = chat();
    if (conversation.isEmpty || conversation == own?.conversationId) return [[openChat]];
    final task = _source[id] ?? sessionId() ?? '';
    ChatController coordinator() =>
        _conversations.putIfAbsent(conversation, () => conversationChat(conversation, task, item.agentId));
    return own == null ? [[coordinator], [openChat]] : [[coordinator, openChat]];
  }

  Future<void> _deliver(String id, Object? value, Completer<bool> sent) async {
    final run = _run[id] = (_run[id] ?? 0) + 1;
    LiveItem item() => _items[id]!;
    bool over() => _disposed || _run[id] != run || item().elicitOutcome != null;
    item()
      ..elicitSending = true
      ..elicitError = null;
    changed();
    var refused = true;
    var wentOut = false;
    var read = false;
    for (final way in _ways(id, item())) {
      final chats = [for (final open in way) open()];
      for (final c in chats) {
        if (c.conn == ChatConn.failed) c.connect();
      }
      // Already connected: the answer goes out at once.
      if (!chats.every((c) => c.conn == ChatConn.ready)) await Future.wait(chats.map(_connected));
      if (over()) break;
      var now = false;
      for (final c in chats) {
        if (c.sendElicitAnswer(id, value, item().agentId)) now = true;
        if (c.conn != ChatConn.readOnly) refused = false;
      }
      if (!now) continue;
      wentOut = true;
      item()
        ..elicitSending = false
        ..elicitSent = true;
      changed();
      if (!sent.isCompleted) sent.complete(true);
      if (await _settles(id, over, onRead: () => read = true)) break;
    }
    if (!sent.isCompleted) sent.complete(false);
    if (_disposed || _run[id] != run) return;
    final i = item()..elicitSending = false;
    if (i.elicitOutcome == null) {
      if (!wentOut) {
        i.elicitError = 'not_connected';
        if (refused) _refused.add(id);
      } else if (read && (i.elicitSent || i.elicitError == null)) {
        i
          ..elicitSent = false
          ..elicitError = 'not_taken';
      }
    }
    changed();
  }

  /// Whether the question settles (or the wait is given up) in a few seconds.
  /// [onRead] is told when a transcript that holds the question was read.
  Future<bool> _settles(String id, bool Function() over, {required VoidCallback onRead}) async {
    for (final wait in const [Duration(milliseconds: 1200), Duration(milliseconds: 2500)]) {
      await Future<void>.delayed(wait);
      // The daemon refused the answer aloud: the card is open again already.
      if (over() || !_items[id]!.elicitSent) return true;
      final ok = await reload();
      // The view takes the rows in on its next frame.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (over()) return true;
      if (ok && _source.containsKey(id)) onRead();
    }
    return false;
  }

  /// Waits until [c] can send, or won't.
  Future<void> _connected(ChatController c) {
    final done = Completer<void>();
    void check() {
      final settled = const {ChatConn.ready, ChatConn.readOnly, ChatConn.failed}.contains(c.conn);
      if (settled && !done.isCompleted) done.complete();
    }

    c.addListener(check);
    final timer = Timer(_connectWait, () {
      if (!done.isCompleted) done.complete();
    });
    check();
    return done.future.whenComplete(() {
      timer.cancel();
      c.removeListener(check);
    });
  }
}
