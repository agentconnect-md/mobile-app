import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/meetings.dart';

/// Where a meeting's notetaker is now.
enum MeetingPhase {
  allocating,
  browser,
  signingIn,
  opening,
  prejoin,
  waiting,
  inCall,
  rejoining,
  ended,
  failed,

  /// A state this app doesn't know.
  unknown;

  /// On its way to another phase by itself.
  bool get moving => switch (this) { inCall || ended || failed || unknown => false, _ => true };
}

/// Before it is let in, its attempt's state and step; after it, the meeting's state.
MeetingPhase meetingPhase(MeetingStatus s) => switch (s.state) {
      'joining' => switch ((s.attempt, s.step)) {
          ('assigned', _) => MeetingPhase.allocating,
          (_, 'browser') => MeetingPhase.browser,
          ('signing_in', _) => MeetingPhase.signingIn,
          ('waiting', _) => MeetingPhase.waiting,
          (_, 'prejoin') => MeetingPhase.prejoin,
          _ => MeetingPhase.opening,
        },
      'waiting' => MeetingPhase.waiting,
      'in_call' => MeetingPhase.inCall,
      'rejoining' => MeetingPhase.rejoining,
      'ended' => MeetingPhase.ended,
      'failed' => MeetingPhase.failed,
      _ => MeetingPhase.unknown,
    };

/// Why a join did not do what it was asked to.
enum JoinRefusal {
  invalidLink,
  notEnabled,
  alreadyJoined,
  busy,
  noAccount,
  paused,
  noDaemon,
  outdated,
  cloudOutdated,
  notIncluded,
  transcribeOnly,
  screens,
  noCredits,
  suspended,
  readOnly,
  forbidden,
  unavailable,

  /// No answer: the notetaker may still have been sent.
  unanswered,
  unansweredNoAudio,

  /// Sent, but it records what it was asked not to, or not what it was asked to.
  recordsAudio,
  recordsNoScreens,

  /// A join at a later time was not saved: its start is over, there are too many, its occurrence started during the
  /// change, it is gone, this server has no such joins, or nobody knows.
  past,
  full,
  passed,
  gone,
  unavailableLater,
  unsaved;

  /// The notetaker is on its way all the same.
  bool get sent => this == recordsAudio || this == recordsNoScreens;
}

/// The refusal in [e]. [onCloud]: the agent runs on the deployment's pool, whose daemons update by themselves.
JoinRefusal joinRefusalOf(Object e, {required bool onCloud}) {
  if (e is! ApiException) return JoinRefusal.unanswered;
  switch (e.code) {
    case 'MEETING_LINK_INVALID':
      return JoinRefusal.invalidLink;
    case 'MEETING_INTEGRATION_MISSING':
      return JoinRefusal.notEnabled;
    case 'MEETING_ALREADY_JOINED':
      return JoinRefusal.alreadyJoined;
    case 'MEETING_BUSY':
      return JoinRefusal.busy;
    case 'MEETING_NO_ACCOUNT':
      return JoinRefusal.noAccount;
    case 'AGENT_PAUSED':
      return JoinRefusal.paused;
    case 'NO_DAEMON':
      return JoinRefusal.noDaemon;
    case 'FEATURE_NOT_INCLUDED':
      return JoinRefusal.notIncluded;
    case 'MEETING_TRANSCRIBE_ONLY_UNAVAILABLE':
      return JoinRefusal.transcribeOnly;
    case 'MEETING_SCREENS_UNAVAILABLE':
      return JoinRefusal.screens;
    case 'DAEMON_FEATURE_MISSING':
      return onCloud ? JoinRefusal.cloudOutdated : JoinRefusal.outdated;
    case 'ORG_SUSPENDED':
      // The reason is a tag in the message: `[ERR:out_of_credits] …`.
      final why = RegExp(r'\[ERR:([a-z][a-z0-9_]{0,63})\] \S').firstMatch(e.message ?? '')?.group(1);
      return why == 'out_of_credits' || why == 'never_funded' ? JoinRefusal.noCredits : JoinRefusal.suspended;
  }
  if (e.readOnlyGrant) return JoinRefusal.readOnly;
  return switch (e.status) {
    401 || 403 => JoinRefusal.forbidden,
    // A server from before this join, one that doesn't take what was asked, or an agent that is gone.
    400 || 404 || 405 || 422 => JoinRefusal.unavailable,
    _ => JoinRefusal.unanswered,
  };
}

/// Why a switch did not turn.
enum SwitchFailure { refused, unreachable }

/// An agent's recent meetings, kept current while [active], and what is done to them from here: a join, End call and
/// the recording switches. Nothing is ever sent twice by itself; after every answer the list is read again.
class AgentMeetingsController extends ChangeNotifier {
  AgentMeetingsController({required this.client, required this.org, required this.agentId, DateTime Function()? now})
      : _now = now ?? DateTime.now;
  final ApiClient client;
  final String org;
  final String agentId;
  final DateTime Function() _now;

  static const _joinPoll = Duration(seconds: 2);
  static const _livePoll = Duration(seconds: 10);
  static const _idlePoll = Duration(seconds: 30);

  /// The agent opens a join's conversation within this long, unless its daemon is away.
  static const _opening = Duration(seconds: 30);

  /// An ended meeting's notes are looked for this long.
  static const _notesWait = Duration(minutes: 30);

  /// The last answer; a failed read keeps it.
  AgentMeetings? get read => _read;
  AgentMeetings? _read;

  /// The first read is over, with or without an answer.
  bool get settled => _settled;
  bool _settled = false;

  /// The server has no such route (an older one).
  bool get missing => _missing && _read == null;
  bool _missing = false;

  // ── Reading ──

  bool _active = false;
  bool _disposed = false;
  Timer? _timer;

  /// Answers to reads begun before the last [refresh] are dropped: they may show what an action has changed since.
  int _generation = 0;

  /// Reads while true: the page is on screen and the app in front.
  set active(bool on) {
    if (on == _active) return;
    _active = on;
    if (on) {
      refresh();
    } else {
      _generation++;
      _timer?.cancel();
    }
  }

  void refresh() {
    if (_disposed || !_active) return;
    _timer?.cancel();
    unawaited(_tick(++_generation));
  }

  Future<void> _tick(int gen) async {
    AgentMeetings? answer;
    try {
      answer = await client.agentMeetings(org, agentId);
    } catch (e) {
      if (gen != _generation) return;
      _missing = e is ApiException && e.status == 404;
    }
    if (gen != _generation || _disposed) return;
    _settled = true;
    if (answer != null) _took(answer);
    final own = _sent;
    // Not in the list yet, or pushed out of it by newer ones: its session still says where it is.
    if (own != null && _listed == null && !own.status.over) {
      try {
        final status = await client.sessionMeeting(org, own.sessionId);
        if (gen != _generation || _disposed) return;
        if (status != null) _sent = (sessionId: own.sessionId, status: status);
      } catch (_) {
        // The next read catches up.
      }
      if (gen != _generation || _disposed) return;
    }
    notifyListeners();
    _timer = Timer(_delay(), () => unawaited(_tick(_generation)));
  }

  void _took(AgentMeetings answer) {
    _read = answer;
    _leaving.removeWhere((id) => !answer.meetings.any((m) => m.meetingId == id && !m.status.over));
    final listed = _listed;
    if (listed != null) {
      _sent = (sessionId: listed.sessionId, status: listed.status);
      _sentOpen = !listed.sessionPending;
    }
    // A switch that turned stays on its way until this read, so its row never shows the old state again.
    if (_turning?.done ?? false) _turning = null;
  }

  Duration _delay() {
    final meetings = _read?.meetings ?? const <AgentMeeting>[];
    final now = _now();
    final own = sent;
    if (_leaving.isNotEmpty ||
        (own != null && meetingPhase(own.status).moving) ||
        (_read?.unsent.any((u) => u.state == 'sending') ?? false) ||
        meetings.any((m) => meetingPhase(m.status).moving || (m.sessionPending && !_overdue(m, now)))) {
      return _joinPoll;
    }
    if (own?.status.state == 'in_call' ||
        meetings.any((m) => m.status.state == 'in_call' || m.sessionPending || _notesDue(m, now))) {
      return _livePoll;
    }
    return _idlePoll;
  }

  /// Longer than the agent takes to open the conversation, counted from when the notetaker got in or was done.
  bool _overdue(AgentMeeting m, DateTime now) =>
      now.difference(m.admittedAt ?? m.endedAt ?? m.createdAt) >= _opening;

  static bool _notesDue(AgentMeeting m, DateTime now) =>
      m.status.state == 'ended' &&
      m.admittedAt != null &&
      m.notesArtifactId == null &&
      now.difference(m.endedAt ?? m.createdAt) < _notesWait;

  /// The notetaker got in or is done, and the conversation still hasn't started: the agent's daemon is away.
  bool conversationLate(AgentMeeting m) =>
      m.sessionPending && !meetingPhase(m.status).moving && _overdue(m, _now());

  // ── Joining ──

  bool get joining => _joining;
  bool _joining = false;

  /// What came of the last join when nobody was there to be told (its sheet was closed); shown until the next one.
  JoinRefusal? get untold => _untold;
  JoinRefusal? _untold;
  set untold(JoinRefusal? r) {
    _untold = r;
    _changed();
  }

  ({String sessionId, MeetingStatus status})? _sent;
  bool _sentOpen = false;
  AgentMeeting? get _listed =>
      _sent == null ? null : _read?.meetings.where((m) => m.sessionId == _sent!.sessionId).firstOrNull;

  /// The last join sent from here while the list doesn't have it.
  ({String sessionId, MeetingStatus status})? get sent => _listed == null ? _sent : null;

  /// The conversation of [sent] has started.
  bool get sentOpen => _sentOpen;

  /// Sends the notetaker once; null when it does what was asked.
  Future<JoinRefusal?> join(MeetingJoin ask, {required bool onCloud}) async {
    if (_joining) return null;
    _joining = true;
    _untold = null;
    _changed();
    try {
      final joined = await client.joinMeeting(org, agentId, ask);
      _sent = (sessionId: joined.sessionId, status: joined.status);
      _sentOpen = false;
      return switch (ask.record) {
        MeetingRecord.none when joined.record != 'none' => JoinRefusal.recordsAudio,
        MeetingRecord.screen when joined.record != 'screen' => JoinRefusal.recordsNoScreens,
        _ => null,
      };
    } catch (e) {
      final why = joinRefusalOf(e, onCloud: onCloud);
      return why == JoinRefusal.unanswered && ask.record == MeetingRecord.none ? JoinRefusal.unansweredNoAudio : why;
    } finally {
      _joining = false;
      _changed();
      refresh();
    }
  }

  // ── A meeting's own actions ──

  final Set<String> _leaving = {};
  String? _unleft;

  /// End call went out, and the meeting isn't reported over yet.
  bool leaving(AgentMeeting m) => _leaving.contains(m.meetingId) && !m.status.over;

  /// End call could not be sent.
  bool unleft(AgentMeeting m) => _unleft == m.meetingId;

  Future<void> leave(AgentMeeting m) async {
    if (!_leaving.add(m.meetingId)) return;
    _unleft = null;
    _changed();
    try {
      await client.leaveMeeting(org, m);
    } catch (e) {
      _leaving.remove(m.meetingId);
      // 409: over already; the next read shows how it ended.
      if (!(e is ApiException && e.status == 409)) _unleft = m.meetingId;
    }
    _changed();
    refresh();
  }

  ({String meetingId, MeetingSwitch what, bool on, bool done})? _turning;
  ({String meetingId, SwitchFailure why})? _unturned;

  /// A switch is being used, in this meeting or another: one at a time.
  bool get turningAny => _turning != null;

  /// The switch of [m] on its way to a new position.
  ({MeetingSwitch what, bool on})? turning(AgentMeeting m) {
    final t = _turning;
    return t != null && t.meetingId == m.meetingId ? (what: t.what, on: t.on) : null;
  }

  /// Why the last switch of [m] did not turn.
  SwitchFailure? unturned(AgentMeeting m) => _unturned?.meetingId == m.meetingId ? _unturned!.why : null;

  Future<void> turn(AgentMeeting m, MeetingSwitch what, bool on) async {
    if (_turning != null) return;
    _turning = (meetingId: m.meetingId, what: what, on: on, done: false);
    _unturned = null;
    _changed();
    var done = false;
    try {
      done = await client.setMeetingSwitch(org, m, what, on) == on;
      if (!done) _unturned = (meetingId: m.meetingId, why: SwitchFailure.refused);
    } catch (e) {
      // 409: out of the call by now; the next read shows where it is.
      if (!(e is ApiException && e.status == 409)) {
        _unturned = (meetingId: m.meetingId, why: SwitchFailure.unreachable);
      }
    }
    _turning = done ? (meetingId: m.meetingId, what: what, on: on, done: true) : null;
    _changed();
    refresh();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    super.dispose();
  }
}
