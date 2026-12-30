import '../api/api_client.dart';
import '../api/models.dart';
import 'shared_screens.dart';

/// A stretch of a meeting, in milliseconds from its start.
typedef Stretch = ({int startMs, int endMs});

/// One audio file of a meeting's recording. A notetaker that came back into the call began another.
class RecordingPart {
  const RecordingPart({required this.part, required this.url, this.startMs, this.endMs, this.sound, this.bytes});
  final int part;

  /// Opens the file by itself for 15 minutes, so it is never logged or kept.
  final Uri url;

  /// Where on the meeting's clock the file begins and ends.
  final int? startMs;
  final int? endMs;

  /// The stretches with sound, for a file only some of which was recorded; null when all of it was.
  final List<Stretch>? sound;
  final int? bytes;

  int get from => startMs ?? 0;
  Duration? get length => endMs == null ? null : Duration(milliseconds: endMs! - from);

  static RecordingPart? fromJson(dynamic j) {
    final m = asMap(j);
    final part = m['part'];
    final url = Uri.tryParse(asStr(m['url']) ?? '');
    if (part is! num || url == null || !(url.isScheme('https') || url.isScheme('http')) || url.host.isEmpty) return null;
    int? ms(String k) => m[k] is num ? (m[k] as num).round() : null;
    final sound = m['sound'];
    return RecordingPart(
      part: part.toInt(),
      url: url,
      startMs: ms('startMs'),
      endMs: ms('endMs'),
      bytes: ms('bytes'),
      sound: sound is! List
          ? null
          : [
              for (final s in sound)
                if (asMap(s) case {'startMs': num a, 'endMs': num b}) (startMs: a.round(), endMs: b.round()),
            ],
    );
  }

  bool _soundIn(int startMs, int endMs) => sound?.any((s) => s.startMs < endMs && s.endMs > startMs) ?? true;

  /// The stretches without sound, each a second or longer: less is only the moment before the switch was reported.
  List<Stretch> silences() {
    final on = sound;
    if (on == null) return const [];
    final end = endMs ?? on.lastOrNull?.endMs ?? 0;
    final out = <Stretch>[];
    var at = from;
    for (final s in [...on, (startMs: end, endMs: end)]) {
      if (s.startMs - at >= 1000) out.add((startMs: at, endMs: s.startMs));
      if (s.endMs > at) at = s.endMs;
    }
    return out;
  }
}

/// A meeting's recording (`GET /meetings/{id}/recording`).
class MeetingRecording {
  const MeetingRecording({
    this.parts = const [],
    this.state,
    this.title,
    this.endedAt,
    this.preparing = false,
    this.partial = false,
    this.record,
    this.audioKept,
    this.screens = const [],
    this.screensPartial = false,
  });
  final List<RecordingPart> parts;

  /// The files of what was shared on screen, and whether something of that is lost.
  final List<ScreenFile> screens;
  final bool screensPartial;

  /// The meeting's state, as `MeetingStatus.state`.
  final String? state;
  final String? title;
  final DateTime? endedAt;

  /// No part is ready yet.
  final bool preparing;

  /// Something of it is lost.
  final bool partial;

  /// What the meeting was to keep at first, and whether any audio was ever recorded (null from an older service).
  final String? record;
  final bool? audioKept;

  static MeetingRecording fromJson(dynamic j) {
    final m = asMap(j);
    final screens = asMap(m['screens']);
    return MeetingRecording(
      parts: [for (final f in asList(m['files'])) ?RecordingPart.fromJson(f)],
      state: asStr(m['state']),
      title: asStr(m['title']),
      endedAt: asDate(m['endedAt']),
      preparing: m['preparing'] == true,
      partial: m['partial'] == true,
      record: asStr(m['record']),
      audioKept: m['audioKept'] is bool ? m['audioKept'] as bool : null,
      screens: [for (final f in asList(screens['files'])) ?ScreenFile.fromJson(f)],
      screensPartial: screens['partial'] == true,
    );
  }

  /// The meeting is over and was only ever to be transcribed.
  bool get transcribedOnly {
    if (preparing || parts.isNotEmpty) return false;
    if (audioKept == null) return record == 'none';
    return !audioKept! && (state == 'ended' || state == 'failed');
  }

  /// There are files, and no sound in any of them.
  bool get silent => parts.isNotEmpty && parts.every((p) => p.sound?.isEmpty ?? false);

  /// The part that holds this moment. Where two do, the later one.
  RecordingPart? partAt(int ms) {
    RecordingPart? found;
    for (final p in parts) {
      // Only a sole part may leave its start out: it begins with the meeting's clock.
      final start = p.startMs ?? (parts.length == 1 ? 0 : null);
      if (start == null || ms < start || (p.endMs != null && ms >= p.endMs!)) continue;
      if (found == null || start > found.from) found = p;
    }
    return found;
  }

  /// Where something said from [startMs] to [endMs] plays, a little wider so its first and last words are whole; null
  /// where none of it was recorded.
  RecordingSpan? spanOf(int startMs, int endMs) {
    final p = partAt(startMs);
    if (p == null || !p._soundIn(startMs, endMs)) return null;
    final from = startMs - p.from - _lead;
    final end = (endMs > startMs ? endMs : startMs) - p.from;
    return (
      part: p,
      from: Duration(milliseconds: from < 0 ? 0 : from),
      // A recording was measured to fall 5 ms a minute behind its transcript.
      to: Duration(milliseconds: end + _tail + end ~/ 10000),
    );
  }

  /// Whether this was said in a recorded part while audio was off.
  bool saidWhileOff(int startMs, int endMs) {
    final p = partAt(startMs);
    return p != null && !p._soundIn(startMs, endMs);
  }

  static const _lead = 300;
  static const _tail = 300;
}

/// A stretch of one part, in that file's own time.
typedef RecordingSpan = ({RecordingPart part, Duration from, Duration to});

extension RecordingApi on ApiClient {
  /// 404 when the caller can view neither the meeting's conversation nor its notes, 410 once the recording is deleted.
  Future<MeetingRecording> meetingRecording(String org, String meetingId) async =>
      MeetingRecording.fromJson(await request('GET', '/orgs/$org/meetings/${Uri.encodeComponent(meetingId)}/recording'));
}
