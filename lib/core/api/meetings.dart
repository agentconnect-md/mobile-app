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

/// Where a meeting's transcript is (`GET /meetings/{id}/transcript`): a signed file once it is final. The URL opens
/// the file by itself for 15 minutes, so it is never logged or kept.
class MeetingTranscriptLink {
  const MeetingTranscriptLink({required this.startedAt, this.url});
  final DateTime startedAt;

  /// Null while the transcript still grows (the call is on, or was a moment ago).
  final Uri? url;

  static MeetingTranscriptLink? fromJson(dynamic j) {
    final m = asMap(j);
    final startedAt = asDate(m['startedAt']);
    if (startedAt == null) return null;
    final url = Uri.tryParse(asStr(m['url']) ?? '');
    if (url != null && (url.isScheme('https') || url.isScheme('http')) && url.host.isNotEmpty) {
      return MeetingTranscriptLink(startedAt: startedAt, url: url);
    }
    return m['live'] is Map ? MeetingTranscriptLink(startedAt: startedAt) : null;
  }
}

extension MeetingsApi on ApiClient {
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
