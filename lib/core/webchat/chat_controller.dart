import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/capability_requests.dart';
import '../api/models.dart';
import 'addressing.dart';
import 'attachments.dart';
import 'elicit.dart';
import 'frames.dart';

enum LiveKind { user, agent, thinking, tool, notice, permission, fill, elicit, capability, unsupported }

/// Relay and daemon take `new_session` (`WEBCHAT_NEW_SESSION_FEATURE`).
const newSessionFeature = 'webchat-new-session-v1';

class LiveItem {
  LiveItem(this.kind, this.text,
      {this.key,
      this.timeUs,
      this.status,
      this.requestId,
      this.detail,
      this.fill,
      this.images = const [],
      this.files = const [],
      this.waitTurn,
      this.agentId});
  final LiveKind kind;
  final int? timeUs;

  /// The agent whose stream (or post) this came in; null for the person's own rows
  /// and when the frame named none.
  final String? agentId;

  /// A wait notice ("Starting sandbox…"): the turn it belongs to. It is shown
  /// only until that turn's next notice or first output. Null for every other row.
  final String? waitTurn;
  final List<ImageAttachment> images;
  final List<MarkedFile> files;

  /// A Fill card: descriptors only. The person's values live in the card's
  /// widget state and leave it as soon as they are sent.
  final FillCard? fill;

  /// How the Fill card settled (`fill_resolved`), or null while open.
  String? fillOutcome;

  /// The answer went out; the card waits for its outcome.
  bool fillSent = false;

  /// Why the last answer didn't go out (or was refused); the card keeps its input.
  String? fillError;

  /// A question card: descriptors only. The person's answer lives in the
  /// card's widget state and leaves it as soon as it is sent.
  ElicitCard? elicit;

  /// How the question settled (`elicitation_resolved`), or null while open.
  String? elicitOutcome;

  /// The chosen option's label, as the daemon names it on `accepted`.
  String? elicitLabel;

  /// An answer went out; the daemon settles the card (or refuses the answer).
  bool elicitSent = false;

  /// An answer waits for the connection to go out on.
  bool elicitSending = false;

  /// `not_connected` when the last answer didn't go out, `not_taken` when it
  /// did and the question stayed open.
  String? elicitError;

  /// The turn associated with a sent message, a tool call or a question card.
  String? turnId;

  /// A capability request card; where it stands is read from the request itself.
  CapabilityCard? capability;

  /// How the request ended (`capability_request_resolved`), or null while open.
  String? capabilityStatus;

  /// The daemon's line for how it ended.
  String? capabilityText;
  String text;

  /// A user message sent into the running turn (`steer: true`), and whether
  /// the daemon confirmed it went in ([steered]).
  bool steer = false;
  bool steered = false;
  final String? key; // segmentId / toolCallId
  String? postId; // acknowledged identity of a locally sent user message
  String? toolSessionId; // the session whose runtime reported the tool
  String? status;
  final String? requestId;
  final String? detail;
  bool answered = false;
  bool? allowed;
}

enum ChatConn { connecting, ready, lost, readOnly, failed }

/// A message sent while a turn was running: it goes out when that turn ends.
/// Held in memory only, with its attachments.
class QueuedMessage {
  QueuedMessage._(this.seq, this.text, this.images, this.files, [this.mentions]);

  /// Send order across queued and steered messages.
  final int seq;
  final String text;
  final List<ImageAttachment> images;
  final List<UploadedFile> files;

  /// The agents it narrows to in a multi-agent room; null or empty: everyone.
  final List<String>? mentions;
}

enum ComposerNoteKind {
  /// Queued messages were dropped: the connection was lost.
  queueLost,

  /// Queued messages were dropped: the conversation can't be written to.
  queueReadOnly,

  /// A message sent into the running turn was refused: the agent is paused.
  steerPaused,

  /// A message sent into the running turn was refused.
  steerRefused,

  /// The running turn's stream could not be picked up on a new connection,
  /// and the turn may still be running.
  turnLost,

  /// A message nobody answered before the connection dropped: it may never
  /// have arrived.
  turnUnconfirmed,

  /// A message sent again after a reconnect was refused: the agent is busy.
  turnBusy,

  /// A participant had left the conversation before the message reached it.
  notParticipant,

  /// The server refused to create the multi-agent conversation ([ChatController.roomRefusal] says why).
  roomRefused,
}

/// A message that never went out, given back to the message box whole.
class UnsentMessage {
  const UnsentMessage(this.text, this.images, this.files);
  final String text;
  final List<ImageAttachment> images;
  final List<UploadedFile> files;
}

/// Something that happened to a message the person sent, shown above the box.
class ComposerNote {
  const ComposerNote(this.kind, [this.count = 1, this.agentId]);
  final ComposerNoteKind kind;
  final int count;

  /// The agent the note is about, in a multi-agent room; null means the chat's own agent.
  final String? agentId;
}

/// One agent's stream of one turn (`(turnId, agentId)`): a multi-target turn has one per target, and an
/// agent-started turn one of its own. A single-agent chat has one lane per turn.
class ChatLane {
  ChatLane(this.turnId, this.agentId);
  final String turnId;
  final String agentId;
  final OutputOrderer orderer = OutputOrderer();

  /// The daemon took the turn (`ack.accepted`).
  bool acked = false;

  /// Its `done` came, or it can't be followed any more.
  bool done = false;

  /// Resumes sent for this lane: the daemon takes only one numbered above the last.
  int resumeGen = 0;

  /// Picked up on open (`attach`) though not the person's turn: it is resumed after a reconnect too.
  bool resumable = false;

  /// A resume waits for its verdict. [attaching]: it checks a `busy` answer to a turn sent again;
  /// [lenient]: the relay asked for it (`resync`), so "not now" leaves the lane waiting.
  bool resuming = false;
  bool attaching = false;
  bool lenient = false;

  /// Thinking / Using tool, as a code, and the tool's title.
  String? statusLine;
  String? statusTool;
  bool waitingApproval = false;
}

/// A steer waiting for the daemon's verdict.
class _Steer {
  _Steer(this.item, this.frame, this.seq, this.socket);
  final LiveItem item;
  final String frame;
  final int seq;

  /// The connection the frame last went out on.
  int socket;

  /// It went out on more than one.
  bool resent = false;
}

String newTurnId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int s, int e) =>
      b.sublist(s, e).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h(0, 4)}-${h(4, 6)}-${h(6, 8)}-${h(8, 10)}-${h(10, 16)}';
}

/// One live chat. Everything stays in memory: nothing is logged or persisted.
class ChatController extends ChangeNotifier {
  ChatController({
    required this.client,
    required this.orgId,
    required this.agentId,
    this.sessionId,
    this.conversationId,
    this.thread,
    this.anyThread = false,
    this.continuationThread = false,
    this.onTaskPost,
    this.hideTaskPosts = false,
    this.newRoster = const [],
  });
  final ApiClient client;
  final String orgId;
  final String agentId;
  final String? sessionId;

  /// A Web coordinator's publications are independent of the running turn.
  /// Its thread and the task's own continuation omit the published copy.
  final void Function(PostFrame post)? onTaskPost;
  final bool hideTaskPosts;

  /// The thread (root `postId`) this chat writes in; null at the root. Only
  /// frames of this thread are shown, unless [anyThread].
  final String? thread;

  /// A task's own continuation: everything on it is the task's, whatever
  /// thread its frames name.
  final bool anyThread;

  /// A continued coordinator can send a native platform thread ID.
  final bool continuationThread;

  /// The agents (ids, primary first) a new chat starts with, changeable until it exists; several make a room.
  List<String> newRoster;

  /// The server's reason for refusing to create the multi-agent conversation (409); nothing was sent.
  String? roomRefusal;

  /// What a refused creation didn't send (text and attachments), for the message box to take back once.
  UnsentMessage? takeUnsent() {
    final t = _unsent;
    _unsent = null;
    return t;
  }

  UnsentMessage? _unsent;

  /// The attachments of the turn waiting for the connection, kept to give back if creation is refused.
  (List<ImageAttachment>, List<UploadedFile>) _pendingParts = (const [], const []);

  /// The relay did not advertise support for this chat's thread IDs.
  bool threadsMissing = false;

  /// On the first `ready`, ask each agent's daemon for a reply still being written (`attach`), so a
  /// conversation opened mid-turn shows it streaming. Only at the root of a conversation.
  bool attachOnReady = false;
  bool _attachAsked = false;

  /// The webchat conversation this chat resumes. Set for a webchat session,
  /// and for a new chat once its first grant names one, so a reconnect lands
  /// in the same conversation instead of starting another.
  String? conversationId;

  final List<LiveItem> items = [];
  ChatConn conn = ChatConn.connecting;

  /// Worth telling that the connection is gone: there was one, or something here waits for one. Not when a saved chat
  /// was only being looked at for a running reply.
  bool get missesConnection => conn == ChatConn.lost && (_wasReady || !idle);
  bool _wasReady = false;
  bool busy = false;
  bool offline = false;
  bool forbidden = false;
  Object? error;
  String? title;
  String? statusLine; // Thinking / Using tool / Waiting for approval, as a code
  String? statusTool;
  bool waitingApproval = false;

  /// Latest run settings from the session (model / effort / permission).
  RunStatus? run;

  /// The runtime's predicted next prompt: offered, never sent by itself.
  String? suggestion;

  /// The conversation's roster from `ready`, primary first; empty until connected.
  List<Participant> roster = const [];

  /// Agents in the conversation, from `ready` (0 until connected).
  int get participants => roster.length;

  /// More than one agent: every send names them all and each answers in a lane of its own.
  bool get multi => roster.length > 1;

  /// The agent frames that name none belong to: the primary, else this chat's agent.
  String get _defaultAgent {
    for (final p in roster) {
      if (p.primary) return p.agentId;
    }
    return roster.isNotEmpty ? roster.first.agentId : agentId;
  }

  /// Lanes of the running turn and of turns agents started, oldest first.
  List<ChatLane> get lanes => List.unmodifiable(_lanes.values);
  final Map<String, ChatLane> _lanes = {};

  /// The relay's `ready.features`; null until the first `ready`.
  Set<String>? features;

  /// Messages waiting for the running turn to end, oldest first.
  List<QueuedMessage> get queue => List.unmodifiable(_queue);
  final List<QueuedMessage> _queue = [];

  /// What became of a message that didn't go out; cleared by the next send.
  ComposerNote? note;

  /// The running turn takes a message sent now (`output.status.steerable`).
  bool get steerable => busy && _steerable;
  bool _steerable = false;
  int _seq = 0;
  int _socket = 0;

  /// Steers awaiting a verdict, by their turn id.
  final Map<String, _Steer> _steers = {};

  /// Every steer sent, settled or not: their own acks and `done` never start
  /// or end the turn that is running.
  final Set<String> _steerIds = {};

  /// Steers the daemon ran as turns of their own instead, waiting for the
  /// running turn to end, oldest first: turn id to the connection its stream
  /// is on (0 when unknown).
  final Map<String, int> _ownTurns = {};

  /// The running turn's frame until the daemon answers it, and when it first
  /// went out. On a new connection an unanswered turn is sent again under the
  /// same turn id; an answered one is resumed.
  String? _unacked;
  DateTime? _unackedAt;

  /// The unanswered turn went out again on a later connection.
  bool _resent = false;

  /// The connection the running turn was last put on (sent or resumed); 0
  /// before the first.
  int _turnSocket = 0;

  /// Resumes sent for the running turn: the daemon only takes one numbered
  /// above the last (`generation`).
  int _resumeGen = 0;

  /// A resume waits for its verdict on this connection. [_attaching]: it
  /// checks a `busy` answer to a turn sent again. [_lenient]: the relay asked
  /// for it (`resync`), so "not now" leaves the turn running.
  bool _resuming = false;
  bool _attaching = false;
  bool _lenient = false;

  /// Tests: the wall clock.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  WebSocket? _ws;
  bool _disposed = false;
  bool _ready = false;
  String? _turnId;
  OutputOrderer _orderer = OutputOrderer();

  /// The turn sent before the connection was ready; it is encoded once `ready` names the roster.
  Map<String, Object?>? _pendingSend;
  int _attempt = 0;
  Timer? _retry;
  final Map<String, LiveItem> _segments = {};
  final Map<String, LiveItem> _tools = {};

  Future<void> connect() async {
    if (_disposed) return;
    _retry?.cancel();
    conn = ChatConn.connecting;
    notifyListeners();
    final creatingRoom = _creatingRoom;
    try {
      await _open(await _grant());
    } on ApiException catch (e) {
      if (_disposed) return;
      if (creatingRoom && e.status == 409) {
        _refuseRoom(e.message);
        return;
      }
      // A resume answers 404 to someone who may read the conversation but
      // not continue it (not its owner, nor a member who may continue it).
      final resuming = sessionId != null && conversationId != null;
      if (e.status == 403 || e.status == 409 || ((resuming || continuationThread) && e.status == 404)) {
        conn = ChatConn.readOnly;
        _dropQueue(ComposerNoteKind.queueReadOnly);
      } else if (e.status == 503) {
        offline = true;
        conn = ChatConn.failed;
        _dropQueue(ComposerNoteKind.queueLost);
      } else {
        error = e;
        conn = ChatConn.failed;
        _dropQueue(ComposerNoteKind.queueLost);
      }
      notifyListeners();
    } catch (e) {
      if (_disposed) return;
      error = e;
      conn = ChatConn.failed;
      _dropQueue(ComposerNoteKind.queueLost);
      notifyListeners();
      _scheduleRetry();
    }
  }

  /// Same choice as the web console: a webchat conversation resumes by its
  /// id; any other session continues by session id; otherwise a new chat.
  Future<WebchatGrant> _grant() async {
    final conv = conversationId;
    final g = conv != null
        ? await client.resumeChatGrant(orgId, agentId, conv)
        : sessionId != null
            ? await client.continueChatGrant(orgId, sessionId!)
            : _creatingRoom
                ? await client.newRoomGrant(orgId, newRoster)
                : await client.newChatGrant(orgId, agentId);
    if (sessionId == null) conversationId = g.conversationId;
    return g;
  }

  /// The next grant creates a multi-agent conversation.
  bool get _creatingRoom => conversationId == null && sessionId == null && newRoster.length > 1;

  /// Nothing went out: the turn and the queue come off the chat, their text goes back to the message box.
  void _refuseRoom(String? message) {
    final pending = _pendingSend;
    final texts = [
      if (pending?['text'] case final String t when t.isNotEmpty) t,
      for (final q in _queue)
        if (q.text.isNotEmpty) q.text,
    ];
    final images = [if (pending != null) ..._pendingParts.$1, for (final q in _queue) ...q.images];
    final files = [if (pending != null) ..._pendingParts.$2, for (final q in _queue) ...q.files];
    _unsent = texts.isEmpty && images.isEmpty && files.isEmpty
        ? null
        : UnsentMessage(texts.join('\n\n'), images, files);
    _pendingParts = (const [], const []);
    _pendingSend = null;
    _queue.clear();
    items.clear();
    _lanes.clear();
    busy = false;
    statusLine = null;
    _turnId = null;
    _forget();
    roomRefusal = message;
    note = const ComposerNote(ComposerNoteKind.roomRefused);
    conn = ChatConn.failed;
    notifyListeners();
  }

  /// Tests: stands in for the socket every chat opens.
  @visibleForTesting
  static void Function(ChatController chat, WebchatGrant grant)? debugSocket;

  Future<void> _open(WebchatGrant g) async {
    if (debugSocket case final socket?) {
      if (!_disposed) socket(this, g);
      return;
    }
    final ws = await WebSocket.connect(g.socketUri().toString(),
        headers: {'User-Agent': 'AgentConnect/1.0'});
    if (_disposed) {
      ws.close();
      return;
    }
    _ws = ws;
    _ready = false;
    _socket++;
    // A socket [reconnect] let go of says nothing more here.
    ws.listen(
      (data) {
        if (data is String && identical(_ws, ws)) _onFrame(data);
      },
      onDone: () {
        if (identical(_ws, ws)) _onClosed();
      },
      onError: (_) {
        if (identical(_ws, ws)) _onClosed();
      },
      cancelOnError: true,
    );
  }

  /// Nothing is running, waiting or being steered: the socket can be rebuilt without losing anything.
  bool get idle => !busy && !streaming && _queue.isEmpty && _steers.isEmpty && _pendingSend == null;

  /// Between turns, rebuilds the socket on a fresh grant so the relay verifies the roster again; false when it can't.
  Future<bool> reconnect() async {
    if (_disposed || conversationId == null || conn == ChatConn.readOnly || !idle) return false;
    _retry?.cancel();
    final old = _ws;
    _ws = null;
    _ready = false;
    conn = ChatConn.connecting;
    notifyListeners();
    if (old != null) unawaited(old.close());
    try {
      await _open(await _grant());
    } catch (_) {
      if (_disposed) return false;
      conn = ChatConn.lost;
      notifyListeners();
      _scheduleRetry();
      return false;
    }
    return true;
  }

  /// How long the app may be away before [foreground] rebuilds the socket.
  static const staleAfter = Duration(seconds: 20);

  /// The app is in front again after [away] (phones). Away that long, the
  /// system has suspended it and may have cut the socket without a close
  /// ever reaching here; then a turn that ended meanwhile stayed "Thinking…"
  /// until the conversation was opened again (seen once, 2026-12-08). The
  /// socket is rebuilt at once: the running turn is resumed on the new one
  /// (replayed, or found over), and a retry that was waiting goes now. The
  /// queue and any steer stay.
  void foreground(Duration away) {
    if (_disposed || away < staleAfter) return;
    if (conversationId == null && sessionId == null) return;
    // Open, or waiting to retry; not while a socket is being opened, nor once it won't be.
    final retrying = _retry?.isActive ?? false;
    if (conn != ChatConn.ready && !retrying) return;
    if (conn == ChatConn.readOnly || conn == ChatConn.connecting) return;
    _retry?.cancel();
    final old = _ws;
    _ws = null;
    _ready = false;
    // As when the socket closes: verdicts asked for on it never come, and agents' own turns end here.
    _resuming = _attaching = _lenient = false;
    _stopAsking();
    for (final l in _lanes.values) {
      if (l.turnId != _turnId && !l.resumable) l.done = true;
    }
    conn = ChatConn.connecting;
    notifyListeners();
    if (old != null) unawaited(old.close());
    unawaited((debugReopen ?? _reconnect)());
  }

  /// Tests: opens the socket again in place of a grant and a real socket.
  @visibleForTesting
  Future<void> Function()? debugReopen;

  /// An agent joined or left: shows [next] at once, notes [notice], and rebuilds the socket (the relay caches rosters).
  Future<bool> changeRoster(List<Participant> next, {String? notice}) {
    roster = List.unmodifiable(next);
    if (notice != null) items.add(LiveItem(LiveKind.notice, notice));
    notifyListeners();
    return reconnect();
  }

  void _onClosed() {
    if (_disposed) return;
    _ws = null;
    _ready = false;
    // Verdicts asked for on that connection never come.
    _resuming = _attaching = _lenient = false;
    _stopAsking();
    // Agents' own turns aren't resumed: their lanes end here and the transcript reload shows them.
    for (final l in _lanes.values) {
      if (l.turnId != _turnId && !l.resumable) l.done = true;
    }
    if (conn == ChatConn.readOnly) return;
    conn = ChatConn.lost;
    _dropQueue(ComposerNoteKind.queueLost);
    notifyListeners();
    _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    final secs = min(30, pow(2, _attempt).toInt());
    _attempt++;
    _retry = Timer(Duration(seconds: secs), () {
      if (!_disposed) _reconnect();
    });
  }

  Future<void> _reconnect() async {
    // A fresh credential for the same conversation.
    try {
      await _open(await _grant());
    } catch (_) {
      if (!_disposed) {
        conn = ChatConn.lost;
        notifyListeners();
        _scheduleRetry();
      }
    }
  }

  void _onFrame(String raw) {
    final f = decodeFrame(raw);
    if (f == null) return;
    if (f case AckFrame(accepted: true, turnId: final turn?, postId: final post?) when post.isNotEmpty) {
      for (final item in items) {
        if (item.kind == LiveKind.user && item.turnId == turn) item.postId = post;
      }
    }
    switch (f) {
      case ReadyFrame():
        roster = f.roster;
        features = f.features;
        final threadFeature = continuationThread ? continuationThreadsFeature : webchatThreadsFeature;
        if (thread != null && !anyThread && !f.features.contains(threadFeature)) {
          // Sending would land at the root instead of the thread.
          threadsMissing = true;
          _ready = false;
          conn = ChatConn.readOnly;
          _pendingSend = null;
          busy = false;
          _forget();
          _dropQueue(ComposerNoteKind.queueReadOnly);
          _ws?.close();
          break;
        }
        _ready = true;
        _attempt = 0;
        conn = ChatConn.ready;
        _wasReady = true;
        for (final r in _pendingRun) {
          _write(r);
        }
        _pendingRun.clear();
        final p = _pendingSend;
        if (p != null) {
          _pendingSend = null;
          _writeTurn(p);
        }
        // A steer nobody answered rides the new connection under the same turn
        // id: the daemon confirms a copy it already took, never runs it twice.
        for (final s in _steers.values) {
          if (s.socket == _socket) continue;
          s.socket = _socket;
          s.resent = true;
          _write(s.frame);
        }
        _attachWaiting = 0;
        _recover();
        _recoverOthers();
        _probeAttach();
        _askAgain();
      case AckFrame(turnId: final id?) when _steerIds.contains(id):
        final s = _steers.remove(id);
        if (s != null) _settleSteer(id, s, f);
      // A turn sent again after a reconnect and answered `busy`: the first copy
      // may be the turn that is running (its ack was lost), or the agent is
      // busy with something else. A resume finds that turn's stream, or doesn't.
      case AckFrame(accepted: false, reason: 'busy', turnId: final id?) when multi && busy && _resent && id == _turnId:
        // The copy sent again on a new connection: that agent may be running the first one.
        _resumeLane(_lane(id, f.agentId), attaching: true);
      case AckFrame(accepted: false, reason: 'busy', turnId: final id?) when busy && _resent && id == _turnId:
        _attaching = true;
        _resume();
      case AckFrame(:final accepted, :final turnId, :final reason) when multi && turnId != null && turnId == _turnId:
        // One verdict per target: a refusal ends that agent's lane, and the turn once every lane has ended.
        final lane = _lane(turnId, f.agentId);
        if (accepted) {
          lane.acked = true;
          _unacked = null;
        } else {
          lane.done = true;
          if (reason == 'not_participant') note = ComposerNote(ComposerNoteKind.notParticipant, 1, lane.agentId);
          _endIfSettled();
        }
      case AckFrame(:final accepted, :final turnId):
        if (!accepted) {
          busy = false;
          _forget();
        } else if (turnId != null) {
          _turnId = turnId;
          _unacked = null;
        }
      case ResumedFrame(:final accepted, :final reason) when multi:
        final lane = _resumingLane(f.turnId, f.agentId);
        if (lane != null) _settleLaneResume(lane, accepted, reason);
      case AttachedFrame():
        if (_attachWaiting > 0) _attachWaiting--;
        _settleAttach(f);
      case ResumedFrame(:final accepted, :final turnId, :final reason):
        // Only the verdict this connection waits for, on the turn still running.
        if (!_resuming || (turnId != null && turnId != _turnId)) break;
        final attaching = _attaching, lenient = _lenient;
        _resuming = _attaching = _lenient = false;
        if (accepted) {
          // The stream is on this connection: what was missed comes replayed.
          _unacked = null;
          _asked.clear();
          _askTries = 0;
        } else if ((reason == 'stream_stale' || reason == 'stream_gap') && _ask(_defaultAgent, _turnId)) {
          // Running, but not to be had this way: the daemon says how, or when it is over.
          _unacked = null;
        } else if (lenient && (reason == 'stream_stale' || reason == 'no_agent')) {
          // Not now (no daemon link yet, or a newer resume holds the stream).
        } else if (attaching && reason == 'stream_not_found') {
          // No stream: `busy` was the answer to this message, which never ran.
          _loseTurn(ComposerNoteKind.turnBusy);
        } else if (reason == 'stream_not_found') {
          // The daemon holds no stream for it. An answered turn is over, and
          // the reload shows it; an unanswered one may never have arrived.
          _loseTurn(_unacked == null ? null : ComposerNoteKind.turnUnconfirmed);
        } else {
          _loseTurn(ComposerNoteKind.turnLost);
        }
      // A steered message's own stream ends at once; the running turn goes on.
      case DoneFrame(turnId: final id?, :final stopReason) when id != _turnId && _steerIds.contains(id):
        final s = _steers.remove(id);
        if (s != null) {
          if (joinedTurnStopReasons.contains(stopReason)) {
            s.item.steered = true;
          } else {
            s.item.steer = false;
          }
        }
        _ownTurns.remove(id);
      // Another thread's frame changes nothing here, so it isn't told either: the view would take it for activity
      // and keep a finished live post under newer rows, waiting for this chat to go quiet.
      case OutputFrame(thread: final t) when !_mine(t):
        return;
      case PostFrame(taskReply: final reply?) when hideTaskPosts || onTaskPost != null:
        // Only publications can cross the thread boundary. They never settle
        // a turn, merge into a same-text segment or affect its controls.
        if (!hideTaskPosts && !reply.internal && !multi && thread == null && !anyThread &&
            f.agentId == agentId && (f.conversationId == null || f.conversationId == conversationId)) {
          onTaskPost!(f);
        }
        return;
      case PostFrame(thread: final t) when !_mine(t):
        return;
      // Our own turn ends here even when the agent answered it in a thread
      // (the reload then shows "In thread: …"); other threads' turns don't.
      case DoneFrame(thread: final t, turnId: final id) when !_mine(t) && (id == null || id != _turnId):
        return;
      case OutputFrame():
        final st = f.status;
        if (st != null) run = run == null ? st : run!.merge(st);
        if (st?.steerable != null) _steerable = st!.steerable!;
        if (f.turnId == _turnId) _unacked = null;
        if (f.turnId?.startsWith('fill:') ?? false) {
          // A card handed out on its own (`fill_open`): not part of any turn's stream.
          _apply(f);
        } else if (multi && f.turnId != null) {
          // Each agent numbers its own stream.
          final lane = _lane(f.turnId!, f.agentId);
          for (final o in lane.orderer.add(f)) {
            _apply(o, lane);
          }
        } else {
          for (final o in _orderer.add(f)) {
            _apply(o);
          }
        }
      case PostFrame(:final text, :final fromAgent, :final postId, :final images):
        final (body, files) = splitFilesMarker(text);
        final by = f.agentId;
        if (fromAgent && !_hasText(body, by)) {
          items.add(LiveItem(LiveKind.agent, body, key: postId, images: images, files: files, agentId: by,
              timeUs: f.timeUs ?? clock().microsecondsSinceEpoch));
        } else if (fromAgent && (images.isNotEmpty || files.isNotEmpty)) {
          // The streamed text is already shown: attach the post's files to it.
          final i = items.lastIndexWhere((x) => x.kind == LiveKind.agent && x.text == body && _same(x.agentId, by));
          final cur = items[i];
          items[i] = LiveItem(LiveKind.agent, cur.text,
              key: cur.key, images: images, files: files, agentId: cur.agentId ?? by, timeUs: cur.timeUs);
          _segments.updateAll((k, v) => identical(v, cur) ? items[i] : v);
        }
      case DoneFrame(:final turnId, :final error) when multi && turnId != null:
        // One agent's stream ended: the turn goes on until every lane has.
        final lane = _lane(turnId, f.agentId);
        for (final o in lane.orderer.flush()) {
          _apply(o, lane);
        }
        for (final i in items) {
          if (i.kind == LiveKind.elicit && i.elicitOutcome == null && i.turnId == turnId &&
              _same(i.agentId, lane.agentId)) {
            i.elicitOutcome = 'cancelled';
          }
        }
        if (error == null) _endWait(_waitKey(turnId, lane));
        lane
          ..done = true
          ..statusLine = null
          ..waitingApproval = false;
        if (turnId == _turnId) _endIfSettled();
      case DoneFrame(:final turnId, :final error):
        for (final o in _orderer.flush()) {
          _apply(o);
        }
        // A question can't outlive its turn; its own settlement can lose the race with `done`.
        final ended = f.turnId;
        if (ended != null) {
          for (final i in items) {
            if (i.kind == LiveKind.elicit && i.elicitOutcome == null && i.turnId == ended) {
              i.elicitOutcome = 'cancelled';
            }
          }
        }
        // A turn that ends cleanly has stopped waiting; after an error the
        // last notice may be all the person was told, so it stays.
        if (error == null) _endWait(turnId ?? _turnId);
        busy = false;
        statusLine = null;
        waitingApproval = false;
        _turnId = null;
        _forget();
        _nextOwnTurn();
      case PromptSuggestionFrame(:final text, thread: final t):
        // A turn that predicts nothing clears the last one. A task's suggestion
        // names its thread: only that thread's composer shows it.
        if (!_mine(t)) return;
        suggestion = text;
      case NewSessionFrame(:final accepted, :final reason):
        final done = accepted && const {'rotated', 'cleared', 'empty'}.contains(reason);
        _newSession?.complete((ok: done, reason: reason.isEmpty ? 'unavailable' : reason));
        _newSession = null;
        return;
      case RefusedFrame(:final op, :final reason):
        if (op == 'fill_submit') {
          for (final i in items.reversed) {
            if (i.kind == LiveKind.fill && i.fillSent && i.fillOutcome == null) {
              i.fillSent = false;
              i.fillError = reason.isEmpty ? 'refused' : reason;
              break;
            }
          }
        } else if (reason.isNotEmpty) {
          items.add(LiveItem(LiveKind.notice, reason));
        }
      case ErrorFrame() when multi && _lanes.values.any((l) => l.resuming):
        // A resume failed on the relay: one the relay asked for leaves its lane waiting, the others end.
        for (final l in _lanes.values.where((l) => l.resuming).toList()) {
          l.resuming = l.attaching = false;
          if (l.lenient) {
            l.lenient = false;
          } else {
            _endLane(l, ComposerNoteKind.turnLost);
          }
        }
        error = StateError('frame');
      case ErrorFrame() when _attachWaiting > 0 && !_resuming && (!busy || _asked.isNotEmpty):
        // A relay that predates `attach` answers the probe `unrecognized frame`: nothing to pick up, or to ask.
        _attachWaiting = 0;
        _noAttach = true;
        _giveUpAsking();
      case ErrorFrame():
        if (_resuming && _lenient) {
          // The relay couldn't deliver a resume it asked for: the turn goes on.
          _resuming = _lenient = false;
          break;
        }
        if (_resuming) {
          // The resume itself failed (no daemon link, or a relay without it).
          _loseTurn(ComposerNoteKind.turnLost);
        } else {
          busy = false;
          statusLine = null;
          _forget();
        }
        error = StateError('frame');
      // The agent's daemon relinked to the relay: what it streamed meanwhile
      // never got here, so ask for it again.
      case ResyncFrame(:final agentIds) when multi:
        // The running turn's lanes, and lanes picked up on open that stream a turn of their own.
        if (_ready) {
          for (final l in _lanes.values
              .where((l) =>
                  ((busy && l.turnId == _turnId) || l.resumable) &&
                  !l.done &&
                  l.acked &&
                  (agentIds.isEmpty || agentIds.contains(l.agentId)))
              .toList()) {
            _resumeLane(l, lenient: true);
          }
        }
      case ResyncFrame():
        if (busy && _ready && _turnId != null && _unacked == null) {
          _lenient = true;
          _resume();
        }
      case OtherFrame():
        break;
    }
    _drain();
    notifyListeners();
  }

  /// The daemon's verdict on a message sent into the running turn.
  void _settleSteer(String id, _Steer s, AckFrame ack) {
    if (!ack.accepted) {
      items.remove(s.item);
      if (ack.reason == 'busy') {
        // The definite "not into this turn": it waits its turn instead, at
        // the place it was sent.
        final at = _queue.indexWhere((q) => q.seq > s.seq);
        _queue.insert(at < 0 ? _queue.length : at, QueuedMessage._(s.seq, s.item.text, const [], const []));
      } else {
        note = ComposerNote(
            ack.reason == 'paused' ? ComposerNoteKind.steerPaused : ComposerNoteKind.steerRefused);
      }
    } else if (ack.steered) {
      s.item.steered = true;
    } else {
      // The turn had ended: the message runs as a turn of its own, and
      // nothing more goes into the ended one.
      s.item.steer = false;
      _steerable = false;
      // Its stream is on the connection the message went out on, if only one.
      final on = s.resent ? 0 : s.socket;
      if (busy) {
        _ownTurns[id] = on;
      } else {
        _openTurn(id, on);
      }
    }
  }

  /// A turn the daemon started for a message already shown. Its stream is on
  /// connection [socket] (0: unknown): from another one it is resumed.
  void _openTurn(String id, int socket) {
    busy = true;
    _steerable = false;
    _orderer = OutputOrderer();
    _segments.clear();
    _turnId = id;
    _forget();
    _turnSocket = socket;
    if (_ready) _recover();
  }

  /// The oldest message the daemon ran as a turn of its own takes over.
  void _nextOwnTurn() {
    if (_ownTurns.isEmpty) return;
    final id = _ownTurns.keys.first;
    _openTurn(id, _ownTurns.remove(id)!);
  }

  /// How long after it went out an unanswered turn may be sent again. The
  /// daemon answers a second copy `busy` while it still holds the first one's
  /// stream: as long as that turn runs and five minutes after
  /// (`WEBCHAT_REPLAY_TTL_MS`). Past that a copy would run the turn twice.
  static const _resendWindow = Duration(minutes: 4);

  /// Puts the running turn on a new connection: an unanswered one is sent
  /// again under the same turn id, an answered one is resumed.
  void _recover() {
    if (!busy || _turnId == null || _turnSocket == _socket) return;
    _turnSocket = _socket;
    if (multi) return _recoverLanes();
    final frame = _unacked;
    final at = _unackedAt;
    if (frame != null && at != null && clock().difference(at) < _resendWindow) {
      _resent = true;
      _write(frame);
    } else {
      _resume();
    }
  }

  /// A room's turn on a new connection: the same frame (same targets) again while unanswered, else each open lane resumes.
  void _recoverLanes() {
    final id = _turnId!;
    final open = _lanes.values.where((l) => l.turnId == id && !l.done).toList();
    final frame = _unacked;
    final at = _unackedAt;
    if (open.every((l) => !l.acked) && frame != null && at != null && clock().difference(at) < _resendWindow) {
      _resent = true;
      _write(frame);
      return;
    }
    for (final l in open) {
      _resumeLane(l);
    }
    _endIfSettled();
  }

  /// Asks [lane]'s daemon for its stream on this connection, replayed after the last output applied here.
  void _resumeLane(ChatLane lane, {bool attaching = false, bool lenient = false}) {
    lane
      ..resuming = true
      ..attaching = attaching
      ..lenient = lenient;
    _write(_encode({
      'type': 'resume',
      'turnId': lane.turnId,
      'agentId': lane.agentId,
      'generation': ++lane.resumeGen,
      'afterIndex': lane.orderer.applied,
    }));
  }

  /// The lane a `resumed` verdict is for: refusals that don't name the turn name the agent.
  ChatLane? _resumingLane(String? turnId, String? agentId) {
    final a = agentId ?? _defaultAgent;
    for (final l in _lanes.values) {
      if (l.resuming && l.agentId == a && (turnId == null || l.turnId == turnId)) return l;
    }
    return null;
  }

  /// One lane's resume verdict, as [_onFrame] judges the single stream's.
  void _settleLaneResume(ChatLane lane, bool accepted, String? reason) {
    final attaching = lane.attaching, lenient = lane.lenient;
    lane.resuming = lane.attaching = lane.lenient = false;
    if (accepted) {
      lane.acked = true;
      _unacked = null;
      _asked.remove(lane.agentId);
      _askTries = 0;
    } else if ((reason == 'stream_stale' || reason == 'stream_gap') && _ask(lane.agentId, lane.turnId)) {
      lane.acked = true;
      _unacked = null;
    } else if (lenient && (reason == 'stream_stale' || reason == 'no_agent')) {
      // Not now: the lane waits for the next resync.
    } else if (attaching && reason == 'stream_not_found') {
      // No stream: `busy` was that agent's answer to this message, which never ran.
      _endLane(lane, ComposerNoteKind.turnBusy);
    } else if (reason == 'stream_not_found') {
      // Over (the reload shows it), or never arrived if that agent never answered.
      _endLane(lane, lane.acked ? null : ComposerNoteKind.turnUnconfirmed);
    } else {
      _endLane(lane, ComposerNoteKind.turnLost);
    }
  }

  /// [lane] can't be followed any more: it ends, with a note naming its agent unless it is known to be over.
  void _endLane(ChatLane lane, ComposerNoteKind? why) {
    lane
      ..done = true
      ..resuming = false
      ..statusLine = null
      ..waitingApproval = false;
    if (why != null) note = ComposerNote(why, 1, lane.agentId);
    if (why == ComposerNoteKind.turnLost) _keepAsking(lane.agentId, lane.turnId);
    if (lane.turnId == _turnId) _endIfSettled();
  }

  /// Probe answers still to come: an `unrecognized frame` error meanwhile is the probe's, not a failed turn.
  int _attachWaiting = 0;

  /// Asks, once, whether each agent is still writing a reply here (design §5.10).
  void _probeAttach() {
    if (!attachOnReady || _attachAsked || busy || thread != null || anyThread) return;
    _attachAsked = true;
    _probedAt = clock();
    final ids = roster.isEmpty ? [agentId] : [for (final p in roster) p.agentId];
    for (final id in ids) {
      _writeAttach(id);
    }
  }

  void _writeAttach(String agent) {
    _attachWaiting++;
    _write(_encode({'type': 'attach', 'agentId': agent, ..._scope}));
  }

  DateTime? _probedAt;
  Timer? _probeTimer;

  /// The conversation moved: a reply started elsewhere never reaches this connection by itself, so while nothing
  /// runs here the agents are asked again, at most once a second.
  void probe() {
    if (_disposed || _noAttach || thread != null || anyThread || busy || streaming) return;
    if (!_ready) {
      attachOnReady = true;
      _attachAsked = false;
      return;
    }
    if (_probeTimer?.isActive ?? false) return;
    final at = _probedAt;
    final wait = at == null ? Duration.zero : const Duration(seconds: 1) - clock().difference(at);
    void ask() {
      if (_disposed || !_ready || busy || streaming) return;
      attachOnReady = true;
      _attachAsked = false;
      _probeAttach();
    }
    if (wait <= Duration.zero) return ask();
    _probeTimer = Timer(wait, ask);
  }

  /// The relay doesn't know `attach`: nothing more is asked.
  bool _noAttach = false;

  /// The running turns the daemon was asked about, by agent: its resume was numbered below another device's
  /// (`stream_stale`), or their start is gone and they can only be waited for (`stream_gap`).
  final Map<String, String> _asked = {};

  /// Resumes refused as stale in a row: two devices must not outbid each other for ever.
  int _askTries = 0;

  /// The turns given up with a note, by agent. The daemon is asked about them until it says they are over, or they
  /// go on here after all.
  final Map<String, String> _lost = {};
  Timer? _askTimer;

  /// As the console's `UNSTREAMED_REPROBE_MS`.
  static const _askEvery = Duration(seconds: 5);

  /// How many turns given up here turned out to be over since: the transcript holds their replies now.
  int turnsOver = 0;

  /// [items] holds a turn replayed from its start by [_attached], whose first rows may be saved already.
  bool pickedUp = false;

  bool get _canAsk => _ready && !_noAttach && !anyThread && (thread == null || _scope.isNotEmpty);

  /// Asks where [agent]'s running [turn] stands; false when nobody can say.
  bool _ask(String agent, String? turn) {
    if (turn == null || !_canAsk || ++_askTries > 5) return false;
    _asked[agent] = turn;
    _writeAttach(agent);
    return true;
  }

  void _askSoon() {
    if (_askTimer?.isActive ?? false) return;
    _askTimer = Timer(_askEvery, _askAgain);
  }

  void _askAgain() {
    if (_disposed || !_canAsk) return;
    for (final agent in {..._asked.keys, ..._lost.keys}) {
      _writeAttach(agent);
    }
  }

  void _stopAsking() {
    _askTimer?.cancel();
    _asked.clear();
    _askTries = 0;
  }

  /// Nobody can say any more: the turns asked about end with the note.
  void _giveUpAsking() {
    final asked = {..._asked};
    _stopAsking();
    for (final MapEntry(key: agent, value: turn) in asked.entries) {
      _endAsked(agent, turn, ComposerNoteKind.turnLost);
    }
    _lost.clear();
  }

  void _endAsked(String agent, String turn, ComposerNoteKind? why) {
    if (multi) {
      final lane = _lanes['$turn $agent'];
      if (lane != null && !lane.done) _endLane(lane, why);
    } else if (busy && _turnId == turn) {
      _loseTurn(why);
    }
  }

  /// The daemon's answer to `attach`: to the probe on open, or about a turn that is asked for.
  void _settleAttach(AttachedFrame f) {
    final agent = multi ? f.agentId ?? _defaultAgent : _defaultAgent;
    final turn = f.accepted ? f.turnId : null;
    final gap = !f.accepted && f.reason == 'stream_gap';
    if (_asked[agent] case final asked?) {
      if (turn == asked) return _follow(agent, asked, f.generation);
      if (gap && (f.turnId ?? asked) == asked) return _askSoon();
      _asked.remove(agent);
      _askTries = 0;
      final over = turn != null || gap || f.reason == 'stream_not_found';
      _endAsked(agent, asked, over ? null : ComposerNoteKind.turnLost);
    } else if (_lost[agent] case final lost?) {
      if (turn == lost || (gap && f.turnId == lost)) {
        _lost.remove(agent);
        _dropLostNote(agent);
        return turn == null ? _await(agent, lost) : _follow(agent, lost, f.generation);
      }
      if (f.reason == 'no_agent') return _askSoon();
      _lost.remove(agent);
      if (turn != null || gap || f.reason == 'stream_not_found') {
        _dropLostNote(agent);
        turnsOver++;
      }
    }
    // A miss is idle (`stream_not_found`), an older daemon (`unsupported`) or no link: nothing to pick up.
    if (turn != null) {
      if (!_lanes.containsKey('$turn $agent')) _attached(turn, f.agentId, f.generation);
    } else if (gap && f.turnId != null && (multi ? !_lanes.containsKey('${f.turnId} $agent') : !busy)) {
      _await(agent, f.turnId!);
    }
  }

  void _dropLostNote(String agent) {
    final n = note;
    if (n?.kind == ComposerNoteKind.turnLost && (n!.agentId == null || n.agentId == agent)) note = null;
  }

  /// [turn] runs on, on this connection again, after the last output applied here.
  void _follow(String agent, String turn, int? generation) {
    if (multi) {
      final lane = _run(agent, turn);
      lane.resumeGen = max(lane.resumeGen, generation ?? 0);
      _resumeLane(lane);
      return;
    }
    busy = true;
    _turnId = turn;
    _turnSocket = _socket;
    _resumeGen = max(_resumeGen, generation ?? 0);
    _resume();
  }

  /// [turn] runs, but its start is gone: it can be stopped and waited for, and the transcript has it at the end.
  void _await(String agent, String turn) {
    if (multi) {
      _run(agent, turn).statusLine = 'thinking';
    } else {
      if (_turnId != turn) _openTurn(turn, _socket);
      busy = true;
      _turnId = turn;
      _turnSocket = _socket;
    }
    statusLine = 'thinking';
    _asked[agent] = turn;
    _askSoon();
  }

  ChatLane _run(String agent, String turn) {
    if (!busy) {
      busy = true;
      _turnId = turn;
      _turnSocket = _socket;
    }
    return _lane(turn, agent)
      ..done = false
      ..acked = true
      ..resumable = turn != _turnId;
  }

  /// Lanes picked up on open that aren't the running turn resume on a new connection on their own.
  void _recoverOthers() {
    if (!multi) return;
    for (final l in _lanes.values.where((l) => l.resumable && !l.done && l.turnId != _turnId).toList()) {
      _resumeLane(l);
    }
  }

  /// A probe found [turnId] still streaming for [agent]: the first becomes the running turn here, another
  /// agent's different turn streams in a lane of its own, and each is replayed from its start.
  void _attached(String turnId, String? agent, int? generation) {
    if (!multi) {
      if (busy) return;
      // On this connection: opening it asks for nothing by itself. A second, lower-numbered resume would be
      // refused as stale and end the turn here.
      _openTurn(turnId, _socket);
      statusLine = 'thinking';
      pickedUp = true;
      _resumeGen = generation ?? 0;
      _resume();
      return;
    }
    if (!busy) {
      busy = true;
      _turnId = turnId;
      _turnSocket = _socket;
    }
    pickedUp = true;
    final lane = _lane(turnId, agent)
      ..acked = true
      ..resumable = turnId != _turnId
      ..resumeGen = generation ?? 0;
    _resumeLane(lane);
  }

  /// Asks the daemon to send the running turn's stream on this connection,
  /// replayed after the last output applied here. `resumed` is its verdict.
  void _resume() {
    _resuming = true;
    _write(_encode({
      'type': 'resume',
      'turnId': _turnId,
      'generation': ++_resumeGen,
      'afterIndex': _orderer.applied,
    }));
  }

  /// The running turn can't be followed any more: it ends here, with a note
  /// unless it is known to be over. The transcript reload that follows shows
  /// what the agent saved.
  void _loseTurn(ComposerNoteKind? why) {
    if (why == ComposerNoteKind.turnLost && !multi && _turnId != null) _keepAsking(_defaultAgent, _turnId!);
    _endLanes();
    busy = false;
    statusLine = null;
    waitingApproval = false;
    _turnId = null;
    _forget();
    if (why != null) note = ComposerNote(why);
    _nextOwnTurn();
  }

  void _keepAsking(String agent, String turn) {
    if (_noAttach) return;
    _lost[agent] = turn;
    _askSoon();
  }

  /// Clears what was kept to recover the turn that ended (or to start one).
  void _forget() {
    _unacked = null;
    _unackedAt = null;
    _resent = false;
    _turnSocket = 0;
    _resumeGen = 0;
    _resuming = _attaching = _lenient = false;
    // Another agent's turn that goes on in its own lane is still asked about.
    _asked.removeWhere((agent, turn) => !multi || (_lanes['$turn $agent']?.done ?? true));
    _askTries = 0;
  }

  /// Sends the oldest queued message once nothing is running.
  void _drain() {
    if (busy || !_ready || _queue.isEmpty || _steers.isNotEmpty) return;
    final q = _queue.removeAt(0);
    _start(q.text, q.images, q.files, q.mentions);
  }

  void _dropQueue(ComposerNoteKind why) {
    if (_queue.isEmpty) return;
    note = ComposerNote(why, _queue.length);
    _queue.clear();
  }

  /// Frames of another thread (or of the root, in a thread) aren't this chat's.
  bool _mine(String? frameThread) => anyThread || frameThread == thread;

  bool _hasText(String t, [String? by]) =>
      t.isNotEmpty && items.any((i) => i.kind == LiveKind.agent && i.text == t && _same(i.agentId, by));

  /// Same author, or one side doesn't say (a single-agent chat).
  bool _same(String? a, String? b) => a == null || b == null || a == b;

  /// The lane of [turnId] for [agent] (the default agent when the frame names none), made on first use.
  ChatLane _lane(String turnId, String? agent) {
    final a = agent ?? _defaultAgent;
    return _lanes.putIfAbsent('$turnId $a', () => ChatLane(turnId, a));
  }

  /// A wait notice belongs to one agent's stream in a multi-agent room: the others' output doesn't end it.
  String _waitKey(String? turnId, ChatLane? lane) => lane == null ? (turnId ?? '') : '${lane.turnId} ${lane.agentId}';

  /// The running turn of a multi-agent room ends once every one of its lanes has.
  void _endIfSettled() {
    final id = _turnId;
    if (id == null || _lanes.values.any((l) => l.turnId == id && !l.done)) return;
    busy = false;
    statusLine = null;
    waitingApproval = false;
    _turnId = null;
    _forget();
    _nextOwnTurn();
  }

  /// Every lane of the running turn ends (it can't be followed any more).
  void _endLanes() {
    for (final l in _lanes.values) {
      if (l.turnId == _turnId) {
        l
          ..done = true
          ..statusLine = null
          ..waitingApproval = false;
      }
    }
  }

  /// Takes the turn's wait notice off the list (see [NoticeEvent]).
  void _endWait(String? turnId) {
    final turn = turnId ?? '';
    items.removeWhere((i) => i.kind == LiveKind.notice && i.waitTurn == turn);
  }

  void _apply(OutputFrame o, [ChatLane? lane]) {
    final e = o.event;
    if (e == null) return;
    final by = lane?.agentId ?? o.agentId;
    // Output is the wait ending; a standing notice leaves the wait as it is.
    if (e is! NoticeEvent || !e.standing) _endWait(_waitKey(o.turnId, lane));
    switch (e) {
      case MessageEvent():
        statusLine = null;
        lane?.statusLine = null;
        final id = e.segmentId ?? e.postId ?? (lane == null ? '_' : '_ ${lane.agentId}');
        final cur = _segments[id];
        if (cur != null) {
          cur.text += e.text;
        } else {
          final it = LiveItem(LiveKind.agent, e.text, key: id, agentId: by, timeUs: clock().microsecondsSinceEpoch);
          _segments[id] = it;
          items.add(it);
        }
      case SharedImageEvent():
        // The same picture may also come as a post (before or after this).
        final shown = items.any((i) => i.kind == LiveKind.agent && e.postId != null && i.key == e.postId) ||
            (e.text.isNotEmpty && _hasText(e.text, by));
        if (!shown) {
          items.add(LiveItem(LiveKind.agent, e.text,
              key: e.postId, images: [e.image], agentId: by, timeUs: clock().microsecondsSinceEpoch));
        }
      case ThinkingEvent():
        statusLine = 'thinking';
        lane?.statusLine = 'thinking';
        final last = items.isNotEmpty ? items.last : null;
        if (last != null && last.kind == LiveKind.thinking && _same(last.agentId, by)) {
          last.text += e.text;
        } else {
          items.add(LiveItem(LiveKind.thinking, e.text, agentId: by, timeUs: clock().microsecondsSinceEpoch));
        }
      case ToolEvent():
        final cur = _tools[e.toolCallId];
        final toolSession = o.status?.sessionId ?? (multi ? null : run?.sessionId);
        if (cur != null) {
          cur.status = e.status;
          if (e.title != null && e.title!.isNotEmpty) cur.text = e.title!;
        } else if (!e.isUpdate || e.title != null) {
          final it = LiveItem(LiveKind.tool, e.title ?? '', key: e.toolCallId, status: e.status, agentId: by,
              timeUs: clock().microsecondsSinceEpoch);
          _tools[e.toolCallId] = it;
          items.add(it);
        }
        statusLine = 'tool';
        if (o.turnId != null) _tools[e.toolCallId]?.turnId = o.turnId;
        if (toolSession != null) _tools[e.toolCallId]?.toolSessionId = toolSession;
        statusTool = cur?.text ?? e.title;
        lane
          ?..statusLine = 'tool'
          ..statusTool = statusTool;
      case SessionInfoEvent():
        if (e.title.isNotEmpty) title = e.title;
      case NoticeEvent():
        if (e.text.isNotEmpty) {
          items.add(LiveItem(LiveKind.notice, e.text,
              waitTurn: e.standing ? null : _waitKey(o.turnId, lane), agentId: by));
        }
        // A refused answer is said in a standing notice and leaves its card open
        // (a wait notice is only the turn's progress).
        if (e.standing) {
          for (final i in items) {
            if (i.kind == LiveKind.elicit && i.elicitOutcome == null && _same(i.agentId, by)) i.elicitSent = false;
          }
        }
      case PermissionEvent():
        waitingApproval = true;
        lane?.waitingApproval = true;
        items.add(LiveItem(LiveKind.permission, e.tool, requestId: e.requestId, detail: e.detail, agentId: by));
      case FillRequestEvent(:final card):
        if (!items.any((i) => i.kind == LiveKind.fill && i.fill?.requestId == card.requestId)) {
          items.add(LiveItem(LiveKind.fill, card.origin, requestId: card.requestId, fill: card, agentId: by));
        }
      case FillResolvedEvent(:final requestId, :final outcome):
        for (final i in items) {
          if (i.kind == LiveKind.fill && i.requestId == requestId) {
            i.fillOutcome = outcome;
            i.fillError = null;
          }
        }
      case ElicitationEvent(:final card):
        if (!items.any((i) => i.kind == LiveKind.elicit && i.requestId == card.requestId)) {
          items.add(LiveItem(LiveKind.elicit, card.message, requestId: card.requestId, agentId: by)
            ..elicit = card
            ..turnId = o.turnId);
        }
      case ElicitationResolvedEvent(:final requestId, :final outcome, :final label):
        for (final i in items) {
          if (i.kind == LiveKind.elicit && i.requestId == requestId) {
            i.elicitOutcome = outcome;
            if (label != null) i.elicitLabel = label;
            i.elicitError = null;
          }
        }
      case CapabilityRequestEvent(:final card):
        final it = LiveItem(LiveKind.capability, card.summary, requestId: card.requestId, agentId: by)
          ..capability = card;
        final at = items.indexWhere((i) => i.kind == LiveKind.capability && i.requestId == card.requestId);
        // Asked again (a declined request reopened): the card opens again in place.
        if (at >= 0) {
          items[at] = it;
        } else {
          items.add(it);
        }
      case CapabilityResolvedEvent(:final requestId, :final status, :final text):
        for (final i in items) {
          if (i.kind == LiveKind.capability && i.requestId == requestId) {
            i.capabilityStatus = status;
            i.capabilityText = text;
          }
        }
      case UnsupportedEvent():
        if (!items.any((i) => i.kind == LiveKind.unsupported)) {
          items.add(LiveItem(LiveKind.unsupported, ''));
        }
    }
  }

  /// Sends a turn (mid-turn: steers or queues), with inline [images], uploaded [files] and the agents it [mentions].
  void send(String text,
      {List<ImageAttachment> images = const [], List<UploadedFile> files = const [], List<String>? mentions}) {
    if (conn == ChatConn.readOnly) return;
    final t = text.trim();
    if (t.isEmpty && images.isEmpty && files.isEmpty) return;
    note = null;
    // A refused creation is asked again by the next message (a daemon may have come back).
    final retry = roomRefusal != null && conn == ChatConn.failed;
    roomRefusal = null;
    // An unanswered steer may yet become a turn: nothing overtakes it.
    if (busy || _queue.isNotEmpty || _steers.isNotEmpty) {
      suggestion = null;
      if (_canSteer && images.isEmpty && files.isEmpty) {
        _steer(t);
      } else {
        _queue.add(QueuedMessage._(++_seq, t, images, files, mentions));
      }
    } else {
      _start(t, images, files, mentions);
    }
    notifyListeners();
    if (retry) connect();
  }

  /// Nothing runs, waits or is being steered, in a one-agent chat that may send: a standalone turn can go now.
  bool get standaloneIdle =>
      conn != ChatConn.readOnly &&
      conn != ChatConn.failed &&
      !busy &&
      _queue.isEmpty &&
      _steers.isEmpty &&
      participants <= 1;

  /// A turn of its own, only while idle: never queued behind a running turn nor steered into it, so its end is
  /// its own (mobile-pr-panel.md §4.3). False when the chat was not idle and nothing was sent.
  bool sendStandalone(String text) {
    final t = text.trim();
    if (t.isEmpty || !standaloneIdle) return false;
    note = null;
    _start(t, const [], const []);
    notifyListeners();
    return true;
  }

  /// Text only (a steer carries no attachment), nothing already waiting, one
  /// agent, and never across threads.
  bool get _canSteer =>
      steerable && _ready && _queue.isEmpty && participants <= 1 && thread == null && !anyThread;

  void _steer(String t) {
    final id = newTurnId();
    final item = LiveItem(LiveKind.user, t, timeUs: clock().microsecondsSinceEpoch)..steer = true;
    items.add(item);
    final frame = _encode({'text': t, 'turnId': id, 'steer': true});
    _steers[id] = _Steer(item, frame, ++_seq, _socket);
    _steerIds.add(id);
    item.turnId = id;
    _write(frame);
  }

  /// Takes a queued message back before it goes out.
  void cancelQueued(QueuedMessage q) {
    if (_queue.remove(q)) notifyListeners();
  }

  void dismissNote() {
    if (note == null) return;
    note = null;
    notifyListeners();
  }

  void _start(String t, List<ImageAttachment> images, List<UploadedFile> files, [List<String>? mentions]) {
    items.add(LiveItem(LiveKind.user, t, timeUs: clock().microsecondsSinceEpoch, images: [
      ...images,
      for (final f in files)
        if (f.preview != null) ImageAttachment(name: f.name, mimeType: f.preview!.mimeType, data: f.preview!.data),
    ], files: [
      for (final f in files)
        if (f.preview == null) MarkedFile(f.name, f.mimeType),
    ]));
    suggestion = null;
    busy = true;
    _steerable = false;
    _orderer = OutputOrderer();
    _segments.clear();
    _lost.clear();
    _lanes.removeWhere((_, l) => l.done);
    _turnId = newTurnId();
    items.last.turnId = _turnId;
    final payload = <String, Object?>{
      'text': t,
      'turnId': _turnId,
      if (thread != null) 'thread': thread,
      if (images.isNotEmpty) 'attachments': [for (final i in images) i.toJson()],
      if (files.isNotEmpty) 'files': [for (final f in files) f.toJson()],
      if (mentions != null && mentions.isNotEmpty) 'mentions': [...mentions],
    };
    _forget();
    _unacked = _encode(payload);
    if (_ready) {
      _writeTurn(payload);
    } else {
      _pendingSend = payload;
      _pendingParts = (images, files);
    }
  }

  /// Sends the running turn; a multi-agent room's names its addressees, else the whole roster, and a lane waits for each.
  void _writeTurn(Map<String, Object?> payload) {
    final id = payload['turnId'] as String?;
    if (multi && id != null) {
      final ids = [for (final p in roster) p.agentId];
      // Only members: one who left since the message was written isn't named.
      final asked = (payload['mentions'] as List<String>?) ?? const <String>[];
      final typed = [for (final a in asked) if (ids.contains(a)) a];
      final targets = wireMentions(ids, typed);
      payload = {...payload, 'mentions': targets};
      for (final a in targets) {
        _lane(id, a);
      }
    } else {
      payload = {...payload}..remove('mentions');
    }
    final frame = _encode(payload);
    _unacked = frame;
    _write(frame);
    _turnSocket = _socket;
    _unackedAt = clock();
  }

  /// Drops the finished live turns once the saved transcript shows them, so
  /// a turn isn't listed twice (transcript above, live copy below). Doesn't
  /// notify: it is called while the view is about to rebuild anyway. [whole]:
  /// it holds the last reply too, so a note that it could not be had goes.
  void dropSettled({bool whole = false}) {
    if (busy || streaming) return;
    items.clear();
    _lanes.clear();
    pickedUp = false;
    if (whole && const {ComposerNoteKind.turnLost, ComposerNoteKind.turnUnconfirmed}.contains(note?.kind)) {
      note = null;
      _lost.clear();
    }
  }

  /// A lane is still being written: an agent-started turn can outlive the person's.
  bool get streaming => _lanes.values.any((l) => !l.done);

  String? get activeTurnId => _turnId;

  /// Answers an in-stream approval card.
  void answerPermission(LiveItem item, bool allow) {
    if (item.requestId == null || item.answered) return;
    item.answered = true;
    item.allowed = allow;
    waitingApproval = false;
    for (final l in _lanes.values) {
      if (l.agentId == item.agentId) l.waitingApproval = false;
    }
    _write(_encode({
      'type': 'permission_choice',
      'requestId': item.requestId,
      'allow': allow,
      'agentId': item.agentId ?? agentId,
    }));
    notifyListeners();
  }

  /// Answers a Fill card: [values] (`{field, value}` / `{field, checked}`) or
  /// [cancel]. The values go straight onto the socket and are not kept here.
  /// False when the chat isn't connected: nothing was sent.
  bool answerFill(LiveItem item, {List<Map<String, Object>>? values, bool cancel = false}) {
    final id = item.requestId;
    if (id == null || item.fillSent || item.fillOutcome != null) return false;
    if (!_ready || (_ws == null && _testWrite == null)) {
      item.fillError = 'not_connected';
      notifyListeners();
      return false;
    }
    _write(_encode({
      'type': 'fill_submit',
      'requestId': id,
      if (cancel) 'cancel': true else 'values': values ?? const [],
      'agentId': item.agentId ?? agentId,
    }));
    item.fillSent = true;
    item.fillError = null;
    if (cancel) item.fillOutcome = 'cancelled';
    notifyListeners();
    return true;
  }

  /// Answers a question card with [value]: a picked option or typed text, a
  /// number, a multi-select's list, a form's value per field, or null to
  /// dismiss (a consent card takes its own URL back). The answer goes
  /// straight onto the socket and is not kept here; the daemon settles the
  /// card, so a refused answer leaves it open. False when the chat isn't
  /// connected: nothing was sent.
  bool answerElicit(LiveItem item, Object? value) {
    final id = item.requestId;
    if (id == null || item.elicit == null || item.elicitSent || item.elicitOutcome != null) return false;
    if (!sendElicitAnswer(id, value, item.agentId)) {
      item.elicitError = 'not_connected';
      notifyListeners();
      return false;
    }
    item.elicitSent = true;
    item.elicitError = null;
    notifyListeners();
    return true;
  }

  /// Puts an answer to question [requestId] of [agent] on the socket; false
  /// when the chat isn't connected. The daemon ignores one for a question
  /// asked in another conversation, or settled already.
  bool sendElicitAnswer(String requestId, Object? value, String? agent) {
    if (!_ready || (_ws == null && _testWrite == null)) return false;
    _write(_encode(
        {'type': 'elicitation_choice', 'requestId': requestId, 'value': value, 'agentId': agent ?? agentId}));
    return true;
  }

  /// Opens a question card again after an answer that got no verdict.
  void reopenElicit(LiveItem item) {
    if (!item.elicitSent || item.elicitOutcome != null) return;
    item.elicitSent = false;
    notifyListeners();
  }

  /// Asks for a Fill card asked on a chat platform (a console link's
  /// `?fill=<requestId>`). The daemon answers on its own `fill:` stream, and
  /// only for the person who asked; anyone else gets a refusal. Sent once the
  /// chat is ready.
  void openFill(String requestId) {
    final f = _encode({'type': 'fill_open', 'requestId': requestId, 'agentId': agentId});
    if (_ready) {
      _write(f);
    } else {
      _pendingRun.add(f);
    }
  }

  /// Run settings for the session's next turn. Optimistic: the next status
  /// snapshot confirms. Callers must have write access (403 otherwise).
  void setModel(String model) {
    // The efforts reported belong to the model before.
    if (run != null && run!.model != model) run = run!.withoutEfforts();
    _runChange({'type': 'set_model', 'model': model}, RunStatus(model: model));
  }

  /// An empty [effort] goes back to the model's own.
  void setEffort(String effort) => _runChange({'type': 'set_effort', 'effort': effort},
      RunStatus(effort: effort));
  void setPermissionMode(String mode) => _runChange(
      {'type': 'set_permission_mode', 'permissionMode': mode}, RunStatus(permissionMode: mode));

  void setFast(bool on) => _runChange({'type': 'set_fast', 'fastMode': on}, RunStatus(fastMode: on));

  Completer<({bool ok, String reason})>? _newSession;

  /// Starts the conversation over (`/new`). `ok`: a coordinator's went on in a new session (`rotated`), this one's
  /// context was cleared (`cleared`), or there was none (`empty`). Else why not: `busy`, `unavailable`, or the
  /// server's own words. Only where the relay and the daemon take it ([newSessionFeature]).
  Future<({bool ok, String reason})> newSession({Duration timeout = const Duration(seconds: 15)}) {
    const lost = (ok: false, reason: 'unavailable');
    _newSession?.complete(lost);
    final wait = _newSession = Completer();
    final frame = _encode({'type': 'new_session'});
    // Not connected yet: it goes out with the settings changed meanwhile, before any message.
    _ready ? _write(frame) : _pendingRun.add(frame);
    return wait.future.timeout(timeout, onTimeout: () {
      _pendingRun.remove(frame);
      if (identical(_newSession, wait)) _newSession = null;
      return lost;
    });
  }

  /// A line of this device's own in the conversation.
  void addNotice(String text) {
    if (_disposed) return;
    items.add(LiveItem(LiveKind.notice, text));
    notifyListeners();
  }

  /// Drops the offered next prompt (the person sent something else).
  void clearSuggestion() {
    if (suggestion == null) return;
    suggestion = null;
    notifyListeners();
  }

  void _runChange(Map<String, Object?> frame, RunStatus local) {
    run = run == null ? local : run!.merge(local);
    final f = _encode(frame);
    if (_ready) {
      _write(f);
    } else {
      _pendingRun.add(f);
    }
    notifyListeners();
  }

  final List<String> _pendingRun = [];

  /// Stops the turn answering where this chat writes: at the conversation's
  /// root, or in its thread, not a task's turn running beside it.
  void cancel() {
    _write(_encode({'type': 'cancel', ..._scope}));
  }

  /// What `attach` and `cancel` name (`webchat-thread-scope-v1`): this chat's
  /// thread, `null` at the root. A task's own continuation holds only its
  /// turns, and a relay without the feature takes neither, so they stay
  /// unscoped there.
  Map<String, Object?> get _scope =>
      !anyThread && (features?.contains(webchatThreadScopeFeature) ?? false) ? {'thread': thread} : const {};

  String _encode(Map<String, Object?> m) => _json(m);

  void Function(String)? _testWrite;

  /// Tests: a connected chat whose outgoing frames go to [write].
  @visibleForTesting
  void debugConnect(void Function(String) write) {
    _testWrite = write;
    _ready = true;
    _socket++;
    conn = ChatConn.ready;
    _wasReady = true;
  }

  /// Tests: the connection closed.
  @visibleForTesting
  void debugClosed() => _onClosed();

  /// Tests: handles [raw] as a server frame.
  @visibleForTesting
  void debugFrame(String raw) => _onFrame(raw);

  void _write(String s) {
    final t = _testWrite;
    if (t != null) return t(s);
    try {
      _ws?.add(s);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _askTimer?.cancel();
    _probeTimer?.cancel();
    _ws?.close();
    _ws = null;
    super.dispose();
  }
}

String _json(Object? o) => jsonEncode(o);
