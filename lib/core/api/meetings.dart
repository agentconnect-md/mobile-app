import 'api_client.dart';
import 'models.dart';

/// One row of the organization's meeting notes (`GET /notes?kind=meeting`): the notes are an artifact.
class MeetingNotesEntry {
  const MeetingNotesEntry({
    required this.artifactId,
    required this.title,
    required this.latestRevision,
    this.agentId,
    this.writtenAt,
  });
  final String artifactId;
  final String title;
  final int latestRevision;
  final String? agentId;

  /// When the latest revision was written.
  final DateTime? writtenAt;

  static MeetingNotesEntry? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['artifactId']);
    if (id == null || id.isEmpty || m['kind'] != 'meeting') return null;
    final revision = m['latestRevision'];
    return MeetingNotesEntry(
      artifactId: id,
      title: asStr(m['title']) ?? '',
      latestRevision: revision is num ? revision.toInt() : 0,
      agentId: asStr(m['agentId']),
      writtenAt: asDate(m['writtenAt']),
    );
  }
}

/// A page of meeting notes, most recently written first.
class MeetingNotesPage {
  const MeetingNotesPage(this.notes, this.nextCursor);
  final List<MeetingNotesEntry> notes;
  final String? nextCursor;
}

/// Where a meeting's transcript is (`GET /meetings/{id}/transcript`): a signed file once it is final, until then a
/// signed address that answers the lines so far. Either opens by itself for 15 minutes, so it is never logged or kept.
class MeetingTranscriptLink {
  const MeetingTranscriptLink({required this.startedAt, this.url, this.live});
  final DateTime startedAt;

  /// Null while the transcript still grows (the call is on, or was a moment ago).
  final Uri? url;

  /// Answers what was said after the `after` it is asked with, while [url] is null.
  final Uri? live;

  static MeetingTranscriptLink? fromJson(dynamic j) {
    final m = asMap(j);
    final startedAt = asDate(m['startedAt']);
    if (startedAt == null) return null;
    final url = _webUrl(m['url']);
    if (url != null) return MeetingTranscriptLink(startedAt: startedAt, url: url);
    final live = m['live'];
    return live is Map ? MeetingTranscriptLink(startedAt: startedAt, live: _webUrl(live['url'])) : null;
  }
}

Uri? _webUrl(dynamic v) {
  final url = Uri.tryParse(asStr(v) ?? '');
  return url != null && (url.isScheme('https') || url.isScheme('http')) && url.host.isNotEmpty ? url : null;
}

/// One page of a growing transcript, read from [MeetingTranscriptLink.live].
class MeetingLivePage {
  const MeetingLivePage({required this.segments, required this.next, required this.over});

  /// In the order they were written down, each with its `seq`.
  final List<Map<String, dynamic>> segments;

  /// The `after` that asks for what comes next.
  final int next;

  /// The notetaker has left the call; the final transcript follows.
  final bool over;

  static MeetingLivePage? fromJson(dynamic j) {
    final m = asMap(j);
    final next = m['next'];
    if (next is! num || m['segments'] is! List) return null;
    return MeetingLivePage(
      segments: [for (final s in asList(m['segments'])) if (s is Map) asMap(s)],
      next: next.toInt(),
      over: m['over'] == true,
    );
  }
}

/// What a meeting keeps: the recording and transcript, shared screens too, or the transcript alone.
enum MeetingRecord { audio, screen, none }

/// A meeting's two recording switches.
enum MeetingSwitch { audio, screen }

/// Where a meeting is, as the meeting service reports it (`MeetingStatusItem`). Values are kept as sent: a newer
/// service may name states and reasons this app doesn't know.
class MeetingStatus {
  const MeetingStatus({required this.state, this.attempt, this.step, this.reason, this.tries, this.lostAt});

  /// `joining`, `in_call`, `rejoining`, `ended` or `failed`.
  final String state;

  /// What the browser does while [state] is `joining`: `assigned`, `signing_in`, `joining` or `waiting`, and the
  /// step within it.
  final String? attempt;
  final String? step;

  /// Why it ended or failed.
  final String? reason;

  /// Browsers used to get in; 2 or more when the join is being, or was, tried again.
  final int? tries;

  /// When the notetaker lost a call it could not come back to.
  final DateTime? lostAt;

  bool get over => state == 'ended' || state == 'failed';

  static MeetingStatus? fromJson(dynamic j) {
    final m = asMap(j);
    final state = asStr(m['state']);
    if (state == null) return null;
    final tries = m['tries'];
    return MeetingStatus(
      state: state,
      attempt: asStr(m['attempt']),
      step: asStr(m['step']),
      reason: asStr(m['reason']),
      tries: tries is num ? tries.toInt() : null,
      lostAt: asDate(m['lostAt']),
    );
  }
}

/// One of an agent's recent meetings (`GET /agents/{id}/meetings`).
class AgentMeeting {
  const AgentMeeting({
    required this.meetingId,
    required this.sessionId,
    required this.status,
    required this.createdAt,
    this.code,
    this.title,
    this.notesArtifactId,
    this.invitedBy,
    this.canLeave = false,
    this.sessionPending = false,
    this.record = 'audio',
    this.audioOn,
    this.screenOn,
    this.audioKept,
    this.screensKept = false,
    this.transcriptIssue,
    this.admittedAt,
    this.endedAt,
  });
  final String meetingId;
  final String sessionId;
  final MeetingStatus status;
  final DateTime createdAt;

  /// The Google Meet code, `abc-defg-hij`.
  final String? code;

  /// The notes' title; null until there is one.
  final String? title;
  final String? notesArtifactId;
  final String? invitedBy;

  /// The caller may end the call and use the switches.
  final bool canLeave;

  /// Its conversation has not started yet.
  final bool sessionPending;

  /// What it was to keep at first ([MeetingRecord]'s names).
  final String record;

  /// Whether audio and shared screens are recorded now; null where the server has no such switch.
  final bool? audioOn;
  final bool? screenOn;
  final bool? audioKept;
  final bool screensKept;

  /// `out_of_credits` or `failed` while its speech is not transcribed.
  final String? transcriptIssue;
  final DateTime? admittedAt;
  final DateTime? endedAt;

  bool? switchOn(MeetingSwitch s) => s == MeetingSwitch.audio ? audioOn : screenOn;

  static AgentMeeting? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['meetingId']);
    final session = asStr(m['sessionId']);
    final status = MeetingStatus.fromJson(m);
    final created = asDate(m['createdAt']);
    if (id == null || session == null || status == null || created == null) return null;
    bool? flag(String k) => m[k] is bool ? m[k] as bool : null;
    String? text(String k) => switch (asStr(m[k])?.trim()) { null || '' => null, final t => t };
    return AgentMeeting(
      meetingId: id,
      sessionId: session,
      status: status,
      createdAt: created,
      code: text('code'),
      title: text('title'),
      notesArtifactId: text('notesArtifactId'),
      invitedBy: text('invitedBy'),
      canLeave: m['canLeave'] == true,
      sessionPending: m['sessionPending'] == true,
      record: asStr(m['record']) ?? 'audio',
      audioOn: flag('audioOn'),
      screenOn: flag('screenOn'),
      audioKept: flag('audioKept'),
      screensKept: m['screensKept'] == true,
      transcriptIssue: text('transcriptIssue'),
      admittedAt: asDate(m['admittedAt']),
      endedAt: asDate(m['endedAt']),
    );
  }
}

/// An occurrence of the caller's own scheduled join that the meeting service doesn't have.
class UnsentMeeting {
  const UnsentMeeting({required this.id, required this.startsAt, required this.state, this.code, this.reason});
  final String id;
  final DateTime startsAt;

  /// `sending`, `refused` or `missed`.
  final String state;
  final String? code;

  /// The code of the refusal.
  final String? reason;

  static UnsentMeeting? fromJson(dynamic j) {
    final m = asMap(j);
    final (id, at, state) = (asStr(m['id']), asDate(m['startsAt']), asStr(m['state']));
    if (id == null || at == null || !const {'sending', 'refused', 'missed'}.contains(state)) return null;
    return UnsentMeeting(id: id, startsAt: at, state: state!, code: asStr(m['code']), reason: asStr(m['reason']));
  }
}

/// An agent's recent meetings, newest first, and what a join can do now. An older server leaves out what it can't.
class AgentMeetings {
  const AgentMeetings({
    required this.meetings,
    this.outOfCredits = false,
    this.transcribeOnly = false,
    this.screens = false,
    this.hosted = false,
    this.unsent = const [],
  });
  final List<AgentMeeting> meetings;

  /// Scheduled joins on their way, or never sent.
  final List<UnsentMeeting> unsent;

  /// Every join is refused: the organization has no credits.
  final bool outOfCredits;

  /// A join may ask for [MeetingRecord.none], and for [MeetingRecord.screen].
  final bool transcribeOnly;
  final bool screens;

  /// A join says who hosts the meeting.
  final bool hosted;

  static AgentMeetings fromJson(dynamic j) {
    final m = asMap(j);
    return AgentMeetings(
      meetings: asList(m['meetings']).map(AgentMeeting.fromJson).whereType<AgentMeeting>().toList(),
      outOfCredits: m['outOfCredits'] == true,
      transcribeOnly: m['transcribeOnly'] == true,
      screens: m['screens'] == true,
      hosted: m['hosted'] == true,
      unsent: [for (final u in asList(m['unsent'])) ?UnsentMeeting.fromJson(u)],
    );
  }
}

/// What a join asks for.
class MeetingJoin {
  const MeetingJoin({required this.code, this.record = MeetingRecord.audio, this.anonymous = false, this.oursHosts});

  /// From [parseMeetCode].
  final String code;
  final MeetingRecord record;

  /// Joins as a guest rather than with an AgentConnect account.
  final bool anonymous;

  /// Whether this organization hosts the meeting; null where the server doesn't ask.
  final bool? oursHosts;

  Map<String, Object?> toJson() => {
        'url': meetUrl(code).toString(),
        'record': record.name,
        if (anonymous) 'joinMode': 'anonymous',
        if (oursHosts != null) 'hosted': oursHosts! ? 'ours' : 'other',
      };
}

final _meetCode = RegExp(r'^[a-z]{3}-[a-z]{4}-[a-z]{3}$');

/// The lower-case code of an `https://meet.google.com/<code>` link or a bare code; null for anything else.
String? parseMeetCode(String input) {
  final text = input.trim();
  final bare = text.toLowerCase();
  if (_meetCode.hasMatch(bare)) return bare;
  final url = Uri.tryParse(text);
  if (url == null || !url.isScheme('https') || url.host != 'meet.google.com' || url.port != 443 || url.userInfo.isNotEmpty) {
    return null;
  }
  final code = RegExp(r'^/([A-Za-z-]+)/?$').firstMatch(url.path)?.group(1)?.toLowerCase();
  return code != null && _meetCode.hasMatch(code) ? code : null;
}

Uri meetUrl(String code) => Uri.https('meet.google.com', '/$code');

extension MeetingsApi on ApiClient {
  /// Whether the agent has the Google Meeting integration, and whether the plan includes meetings (without it nothing
  /// new joins). 404 where the deployment has no meeting service.
  Future<({bool added, bool included})> meetingIntegration(String org, String agentId) async {
    final m = asMap(await request('GET', '/orgs/$org/agents/$agentId/meeting-integration'));
    return (added: m['integration'] is Map, included: m['included'] != false);
  }

  Future<AgentMeetings> agentMeetings(String org, String agentId) async =>
      AgentMeetings.fromJson(await request('GET', '/orgs/$org/agents/$agentId/meetings'));

  /// The newest meeting of a session; null before its agent asked for one.
  Future<MeetingStatus?> sessionMeeting(String org, String sessionId) async =>
      MeetingStatus.fromJson(asMap(await request('GET', '/orgs/$org/sessions/${Uri.encodeComponent(sessionId)}/meeting'))['meeting']);

  /// Sends the agent's notetaker to a meeting. A refusal carries its code; on 503, or without an answer, it may still
  /// have been sent, so this is never repeated by itself.
  Future<({String sessionId, MeetingStatus status, String record})> joinMeeting(
      String org, String agentId, MeetingJoin join) async {
    final m = asMap(await request('POST', '/orgs/$org/agents/$agentId/meetings', body: join.toJson()));
    final session = asStr(m['sessionId']);
    final status = MeetingStatus.fromJson(m);
    if (session == null || status == null) throw BadResponseException();
    return (sessionId: session, status: status, record: asStr(m['record']) ?? 'audio');
  }

  String _meeting(String org, AgentMeeting m) =>
      '/orgs/$org/sessions/${Uri.encodeComponent(m.sessionId)}/meetings/${Uri.encodeComponent(m.meetingId)}';

  /// Makes the notetaker leave, or stop joining. 409 once it is over.
  Future<void> leaveMeeting(String org, AgentMeeting m) => request('POST', '${_meeting(org, m)}/leave');

  /// Turns a recording switch; answers how it then stands, which is unchanged when the call couldn't be told. 409 out
  /// of the call.
  Future<bool> setMeetingSwitch(String org, AgentMeeting m, MeetingSwitch what, bool on) async {
    final answer = asMap(await request('POST', '${_meeting(org, m)}/${what.name}', body: {'on': on}))['on'];
    if (answer is! bool) throw BadResponseException();
    return answer;
  }

  /// The meeting notes the caller can view. 409 `ARTIFACTS_NOT_ENABLED` where the deployment has no artifacts.
  Future<MeetingNotesPage> meetingNotes(String org, {String? cursor, int limit = 50}) async {
    final m = asMap(await request('GET', '/orgs/$org/notes', query: {'kind': 'meeting', 'limit': '$limit', 'cursor': cursor}));
    final next = asStr(m['nextCursor']);
    return MeetingNotesPage(
      asList(m['notes']).map(MeetingNotesEntry.fromJson).whereType<MeetingNotesEntry>().toList(),
      // A cursor that names its own page would never end.
      next == null || next.isEmpty || next == cursor ? null : next,
    );
  }

  /// 404 when the caller can't view the meeting's notes, 410 once the transcript is deleted.
  Future<MeetingTranscriptLink> meetingTranscript(String org, String meetingId) async {
    final link = MeetingTranscriptLink.fromJson(
        await request('GET', '/orgs/$org/meetings/${Uri.encodeComponent(meetingId)}/transcript'));
    if (link == null) throw BadResponseException();
    return link;
  }
}
