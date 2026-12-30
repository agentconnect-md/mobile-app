import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/meeting_schedules.dart';
import '../api/meetings.dart';
import 'agent_meetings.dart';

/// Why a join at a later time was not saved. [editing]: it was a change of a scheduled one.
JoinRefusal scheduleRefusalOf(Object e, {required bool editing}) {
  if (e is! ApiException) return JoinRefusal.unsaved;
  switch (e.code) {
    case 'MEETING_TIME_PAST':
      return JoinRefusal.past;
    case 'MEETING_SCHEDULES_FULL':
      return JoinRefusal.full;
    case 'MEETING_OCCURRENCE_PASSED':
      return JoinRefusal.passed;
    case 'MEETING_LINK_INVALID' || 'MEETING_INTEGRATION_MISSING' || 'FEATURE_NOT_INCLUDED':
      return joinRefusalOf(e, onCloud: false);
  }
  if (e.readOnlyGrant) return JoinRefusal.readOnly;
  return switch (e.status) {
    401 || 403 => JoinRefusal.forbidden,
    404 => editing ? JoinRefusal.gone : JoinRefusal.unavailableLater,
    _ => JoinRefusal.unsaved,
  };
}

/// The next full hour that leaves ten minutes to fill the sheet in, by this device's clock.
MeetingWhen suggestedWhen(DateTime now, String timezone) {
  final at = now.add(const Duration(minutes: 70));
  return MeetingWhen(timezone: timezone, date: MeetingWhen.dateOf(at), time: MeetingWhen.timeOf(at.hour, 0));
}

/// Why skipping or deleting did not work.
enum UpcomingFailure { started, failed }

/// The joins an agent's notetaker was scheduled for and the meetings it was invited to, kept current while [active].
class UpcomingMeetingsController extends ChangeNotifier {
  UpcomingMeetingsController({
    required this.client,
    required this.org,
    required this.agentId,
    required this.onStarted,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final ApiClient client;
  final String org;
  final String agentId;

  /// One is due now: it moves to the recent meetings.
  final VoidCallback onStarted;
  final DateTime Function() _now;

  static const _poll = Duration(seconds: 30);

  /// The notetaker goes this long before the start, and is gone from this list a moment later.
  static const _lead = Duration(minutes: 1);
  static const _left = Duration(seconds: 4);

  /// Null until it was read, and at a server without scheduled joins.
  UpcomingMeetings? get read => _read;
  UpcomingMeetings? _read;

  bool _active = false;
  bool _disposed = false;
  Timer? _timer;
  int _asked = 0;

  set active(bool on) {
    if (on == _active) return;
    _active = on;
    if (on) {
      unawaited(refresh());
    } else {
      _timer?.cancel();
    }
  }

  /// Reads again; false when there was no answer. A failure keeps the last one.
  Future<bool> refresh() async {
    final ask = ++_asked;
    _timer?.cancel();
    var answered = false;
    try {
      final read = await client.upcomingMeetings(org, agentId);
      if (_disposed) return false;
      answered = true;
      if (ask == _asked) _read = read;
    } catch (e) {
      // The next one catches up; a server that has none is not asked again.
      if (e is ApiException && e.status == 404 && _read == null) return false;
    }
    if (_disposed || ask != _asked) return answered;
    _changed();
    _schedule();
    return answered;
  }

  void _schedule() {
    _timer?.cancel();
    if (!_active || _disposed) return;
    final now = _now();
    final starts = [_read?.schedules.firstOrNull?.nextAt, _read?.invited.firstOrNull?.startsAt]
        .nonNulls
        .map((at) => at.difference(now) - _lead + _left)
        .where((d) => d > Duration.zero && d <= _poll);
    final due = starts.isEmpty ? null : starts.reduce((a, b) => a < b ? a : b);
    _timer = Timer(due == null ? _poll : (due < _left ? _left : due), () {
      if (due != null) onStarted();
      unawaited(refresh());
    });
  }

  // ── Changing ──

  bool get busy => _busy;
  bool _busy = false;
  UpcomingFailure? get failure => _failure;
  UpcomingFailure? _failure;

  /// Saves a join at a later time, or the change of [old]; null when it was. [now] is what [old] has become when its
  /// occurrence started meanwhile.
  Future<({JoinRefusal why, MeetingSchedule? now})?> save(MeetingJoin join, MeetingWhen when, {MeetingSchedule? old}) async {
    _failure = null;
    try {
      old == null
          ? await client.scheduleMeeting(org, agentId, join, when)
          : await client.changeSchedule(org, agentId, old, join, when);
      unawaited(refresh());
      return null;
    } catch (e) {
      final answered = scheduleRefusalOf(e, editing: old != null);
      final read = await refresh();
      if (old == null || !read) return (why: answered, now: null);
      final current = _read?.schedules.where((s) => s.id == old.id).firstOrNull;
      // A start nobody touched is past because the schedule moved on during the edit.
      final movedOn = answered == JoinRefusal.past && when.startsAs(old.when) && current?.nextAt != old.nextAt;
      final why = movedOn ? JoinRefusal.passed : answered;
      if (why != JoinRefusal.passed) return (why: why, now: null);
      return (why: current == null ? JoinRefusal.gone : why, now: current);
    }
  }

  Future<void> skip(MeetingSchedule s) => _change(() => client.skipOccurrence(org, agentId, s));
  Future<void> delete(MeetingSchedule s) => _change(() => client.deleteSchedule(org, agentId, s), gone: true);

  /// [gone]: a schedule that isn't there any more is what was asked for.
  Future<void> _change(Future<void> Function() send, {bool gone = false}) async {
    if (_busy) return;
    _busy = true;
    _failure = null;
    _changed();
    try {
      await send();
    } catch (e) {
      final status = e is ApiException ? e.status : null;
      if (e is ApiException && e.code == 'MEETING_OCCURRENCE_PASSED') {
        _failure = UpcomingFailure.started;
      } else if (!(gone && status == 404)) {
        _failure = UpcomingFailure.failed;
      }
    }
    await refresh();
    _busy = false;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
