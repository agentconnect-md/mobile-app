import 'api_client.dart';
import 'meetings.dart';
import 'models.dart';

/// How a scheduled join repeats; its names are the server's.
enum MeetingRepeat { none, daily, weekdays, weekly, biweekly }

/// A start by the clock of [timezone] (an IANA name), and how it repeats. The server works out the instants.
class MeetingWhen {
  const MeetingWhen({required this.timezone, required this.date, required this.time, this.repeat = MeetingRepeat.none});
  final String timezone;

  /// `2027-01-05` and `10:00`.
  final String date;
  final String time;
  final MeetingRepeat repeat;

  MeetingWhen copyWith({String? date, String? time, MeetingRepeat? repeat}) => MeetingWhen(
      timezone: timezone, date: date ?? this.date, time: time ?? this.time, repeat: repeat ?? this.repeat);

  bool startsAs(MeetingWhen other) => date == other.date && time == other.time;

  /// The day and the time as a clock shows them, for formatting only: this is no instant. In UTC, whose clock never
  /// changes: this device's own would move a time that it skips.
  DateTime get shown => DateTime.parse('$date ${time}Z');

  /// The first day it goes: every weekday from a Saturday starts on the Monday.
  DateTime get firstShown {
    var d = shown;
    while (repeat == MeetingRepeat.weekdays && d.weekday > DateTime.friday) {
      d = d.add(const Duration(days: 1));
    }
    return d;
  }

  Map<String, Object?> toJson() => {'timezone': timezone, 'date': date, 'time': time, 'repeat': repeat.name};

  static String dateOf(DateTime d) => '${'${d.year}'.padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
  static String timeOf(int hour, int minute) => '${_two(hour)}:${_two(minute)}';
  static String _two(int n) => '$n'.padLeft(2, '0');

  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _time = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
}

/// A join the notetaker was scheduled for, with its next occurrence (`GET /agents/{id}/meeting-schedules`).
class MeetingSchedule {
  const MeetingSchedule({
    required this.id,
    required this.join,
    required this.when,
    required this.nextAt,
    this.scheduledBy,
    this.canEdit = false,
  });
  final String id;

  /// What it keeps, how it joins and who hosts: the same for every occurrence.
  final MeetingJoin join;

  /// The next occurrence by the schedule's own clock, and as an instant.
  final MeetingWhen when;
  final DateTime nextAt;
  final String? scheduledBy;
  final bool canEdit;

  static MeetingSchedule? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    final code = parseMeetCode(asStr(m['code']) ?? '');
    final nextAt = asDate(m['nextAt']);
    final (zone, date, time) = (asStr(m['timezone']), asStr(m['date']), asStr(m['time']));
    if (id == null || code == null || nextAt == null || zone == null) return null;
    if (date == null || !MeetingWhen._date.hasMatch(date) || time == null || !MeetingWhen._time.hasMatch(time)) return null;
    final repeat = MeetingRepeat.values.asNameMap()[asStr(m['repeat'])];
    final record = MeetingRecord.values.asNameMap()[asStr(m['record'])];
    final hosted = asStr(m['hosted']);
    return MeetingSchedule(
      id: id,
      join: MeetingJoin(
        code: code,
        record: record ?? MeetingRecord.audio,
        anonymous: m['joinMode'] == 'anonymous',
        oursHosts: hosted == null ? null : hosted == 'ours',
      ),
      when: MeetingWhen(timezone: zone, date: date, time: time, repeat: repeat ?? MeetingRepeat.none),
      nextAt: nextAt,
      scheduledBy: asStr(m['scheduledBy']),
      // Saving replaces it as a whole, so one with settings this app doesn't know is left to the console.
      canEdit: m['canEdit'] == true && repeat != null && record != null,
    );
  }
}

/// A calendar event the agent was invited to and will join. It is changed in the calendar only.
class InvitedMeeting {
  const InvitedMeeting({required this.id, required this.startsAt, this.repeats = false, this.title, this.invitedBy});
  final String id;
  final DateTime startsAt;
  final bool repeats;
  final String? title;
  final String? invitedBy;

  static InvitedMeeting? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    final at = asDate(m['startsAt']);
    if (id == null || at == null) return null;
    final title = asStr(m['title'])?.trim() ?? '';
    return InvitedMeeting(
        id: id, startsAt: at, repeats: m['repeats'] == true, title: title.isEmpty ? null : title, invitedBy: asStr(m['invitedBy']));
  }
}

/// What an agent's notetaker is to join, each kind by next start.
class UpcomingMeetings {
  const UpcomingMeetings({this.schedules = const [], this.invited = const [], this.invitedUnread = false});
  final List<MeetingSchedule> schedules;
  final List<InvitedMeeting> invited;

  /// There may be invited meetings, which the agent's daemon did not tell.
  final bool invitedUnread;

  static UpcomingMeetings fromJson(dynamic j) {
    final m = asMap(j);
    return UpcomingMeetings(
      schedules: [for (final s in asList(m['schedules'])) ?MeetingSchedule.fromJson(s)],
      invited: [for (final i in asList(m['invited'])) ?InvitedMeeting.fromJson(i)],
      invitedUnread: m['invitedUnread'] == true,
    );
  }
}

extension MeetingSchedulesApi on ApiClient {
  String _schedules(String org, String agentId) => '/orgs/$org/agents/$agentId/meeting-schedules';
  String _schedule(String org, String agentId, String id) => '${_schedules(org, agentId)}/${Uri.encodeComponent(id)}';

  /// 404 at a server from before scheduled joins.
  Future<UpcomingMeetings> upcomingMeetings(String org, String agentId) async =>
      UpcomingMeetings.fromJson(await request('GET', _schedules(org, agentId)));

  /// Not idempotent, so never repeated by itself.
  Future<void> scheduleMeeting(String org, String agentId, MeetingJoin join, MeetingWhen when) =>
      request('POST', _schedules(org, agentId), body: {...join.toJson(), ...when.toJson()});

  /// Replaces [old] as a whole. 409 `MEETING_OCCURRENCE_PASSED` when its next occurrence isn't the one [old] has.
  Future<void> changeSchedule(String org, String agentId, MeetingSchedule old, MeetingJoin join, MeetingWhen when) =>
      request('PUT', _schedule(org, agentId, old.id), body: {...join.toJson(), ...when.toJson(), ..._next(old)});

  Future<void> skipOccurrence(String org, String agentId, MeetingSchedule s) =>
      request('POST', '${_schedule(org, agentId, s.id)}/skip', body: _next(s));

  Future<void> deleteSchedule(String org, String agentId, MeetingSchedule s) =>
      request('DELETE', _schedule(org, agentId, s.id));

  static Map<String, Object?> _next(MeetingSchedule s) => {'nextAt': s.nextAt.toUtc().toIso8601String()};
}
