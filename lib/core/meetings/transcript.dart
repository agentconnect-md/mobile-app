import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/meetings.dart';
import '../api/models.dart';
import '../artifacts/files.dart';

/// Something at one moment of a meeting's transcript, in local time.
sealed class TranscriptItem {
  const TranscriptItem(this.at);
  final DateTime at;
}

/// The first moment of a calendar day.
class TranscriptDay extends TranscriptItem {
  const TranscriptDay(super.at);
}

/// What one person said, or typed in the meeting's chat.
class TranscriptLine extends TranscriptItem {
  const TranscriptLine(super.at, {required this.text, this.speaker, this.chat = false});
  final String text;

  /// Null when the speaker isn't known.
  final String? speaker;
  final bool chat;
}

/// A stretch that was not transcribed.
class TranscriptGap extends TranscriptItem {
  const TranscriptGap(super.at, this.until);
  final DateTime until;
}

/// A transcript file's segments in time order under their days, as the console lays them out: times count in
/// milliseconds from [startedAt], a gap goes ahead of a line at the same instant, and an entry of a kind not known
/// here shows its text, or nothing.
List<TranscriptItem> transcriptTimeline(DateTime startedAt, Iterable<dynamic> segments) {
  final start = startedAt.toLocal();
  DateTime moment(num ms) => start.add(Duration(milliseconds: ms.round()));
  final items = <(int, TranscriptItem)>[];
  for (final (i, raw) in segments.indexed) {
    final s = asMap(raw);
    final from = s['startMs'];
    if (from is! num || !from.isFinite) continue;
    final end = s['endMs'];
    final at = moment(from);
    if ((asStr(s['gap']) ?? '').isNotEmpty) {
      items.add((i, TranscriptGap(at, moment(end is num && end.isFinite ? end : from))));
      continue;
    }
    final text = asStr(s['text'])?.trim() ?? '';
    if (text.isEmpty) continue;
    final speaker = asStr(s['speaker'])?.trim() ?? '';
    items.add((i, TranscriptLine(at, text: text, speaker: speaker.isEmpty ? null : speaker, chat: s['chat'] == true)));
  }
  items.sort((a, b) {
    final byTime = a.$2.at.compareTo(b.$2.at);
    if (byTime != 0) return byTime;
    final gaps = (a.$2 is TranscriptGap ? 0 : 1) - (b.$2 is TranscriptGap ? 0 : 1);
    return gaps != 0 ? gaps : a.$1 - b.$1;
  });
  final out = <TranscriptItem>[];
  DateTime? day;
  for (final (_, item) in items) {
    final d = DateTime(item.at.year, item.at.month, item.at.day);
    if (d != day) out.add(TranscriptDay(day = d));
    out.add(item);
  }
  return out;
}

enum TranscriptState {
  loading,
  ready,

  /// The call is on, or ended a moment ago: the transcript is not final yet.
  growing,

  /// Deleted at the end of the meeting's retention period.
  deleted,

  /// Not the caller's to read, or the server has none.
  hidden,
  failed,
}

/// The most of a transcript that is read: far more than the longest meeting makes.
const maxTranscriptBytes = 32 * 1024 * 1024;

/// Reads one meeting's finished transcript: asks the server where it is, then fetches the file with a client that
/// sends no app credentials. A link that expired in between is asked for again, once.
class MeetingTranscript extends ChangeNotifier {
  MeetingTranscript({required this.client, required this.org, required this.meetingId, SignedFetch? fetch})
      : _fetch = fetch ?? SignedFetch();
  final ApiClient client;
  final String org;
  final String meetingId;
  final SignedFetch _fetch;

  TranscriptState get state => _state;
  TranscriptState _state = TranscriptState.loading;

  List<TranscriptItem> get items => _items;
  List<TranscriptItem> _items = const [];

  bool _busy = false;
  bool _disposed = false;

  Future<void> load() async {
    if (_busy) return;
    _busy = true;
    _set(TranscriptState.loading);
    try {
      _set(await _read());
    } finally {
      _busy = false;
    }
  }

  Future<TranscriptState> _read() async {
    try {
      for (var renewed = false;; renewed = true) {
        final link = await client.meetingTranscript(org, meetingId);
        final url = link.url;
        if (url == null) return TranscriptState.growing;
        try {
          final file = await _fetch.head(url, maxTranscriptBytes);
          if (file.truncated) return TranscriptState.failed;
          final body = jsonDecode(utf8.decode(file.bytes));
          if (body is! Map || body['segments'] is! List) return TranscriptState.failed;
          _items = transcriptTimeline(link.startedAt, body['segments'] as List);
          return TranscriptState.ready;
        } on SignedFetchException catch (e) {
          if (e.status == 410) return TranscriptState.deleted;
          if (e.status != 403 || renewed) return TranscriptState.failed;
        }
      }
    } on ApiException catch (e) {
      return switch (e.status) {
        404 => TranscriptState.hidden,
        410 => TranscriptState.deleted,
        _ => TranscriptState.failed,
      };
    } catch (_) {
      return TranscriptState.failed;
    }
  }

  void _set(TranscriptState s) {
    if (_disposed) return;
    _state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
