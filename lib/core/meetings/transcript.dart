import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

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
  const TranscriptLine(super.at,
      {required this.text, this.speaker, this.chat = false, this.startMs = 0, this.endMs = 0});
  final String text;

  /// When it was said, on the meeting's clock.
  final int startMs;
  final int endMs;

  /// Null when the speaker isn't known.
  final String? speaker;
  final bool chat;
}

/// A stretch that was not transcribed.
class TranscriptGap extends TranscriptItem {
  const TranscriptGap(super.at, this.until, {this.lost = false});
  final DateTime until;

  /// The notetaker lost the call and did not come back: the rest of the meeting is missing.
  final bool lost;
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
    final gap = asStr(s['gap']) ?? '';
    if (gap.isNotEmpty) {
      items.add((i, TranscriptGap(at, moment(end is num && end.isFinite ? end : from), lost: gap == 'call_lost')));
      continue;
    }
    final text = asStr(s['text'])?.trim() ?? '';
    if (text.isEmpty) continue;
    final speaker = asStr(s['speaker'])?.trim() ?? '';
    items.add((i, TranscriptLine(
          at,
          text: text,
          speaker: speaker.isEmpty ? null : speaker,
          chat: s['chat'] == true,
          startMs: from.round(),
          endMs: (end is num && end.isFinite ? end : from).round(),
        )));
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

  /// The call is on, or ended a moment ago: [MeetingTranscript.items] are the lines so far.
  live,

  /// Not final yet, and the server doesn't say where the lines so far are.
  growing,

  /// Deleted at the end of the meeting's retention period.
  deleted,

  /// Not the caller's to read, or the server has none.
  hidden,
  failed,
}

/// The most of a transcript that is read: far more than the longest meeting makes.
const maxTranscriptBytes = 32 * 1024 * 1024;

/// Reads one meeting's transcript: asks the server where it is, then fetches it with a client that sends no app
/// credentials. During the call the lines so far are read page by page and new ones followed while [active]; the final
/// transcript then takes their place. A link that expired in between is asked for again.
class MeetingTranscript extends ChangeNotifier {
  MeetingTranscript({required this.client, required this.org, required this.meetingId, SignedFetch? fetch})
      : _fetch = fetch ?? SignedFetch();
  final ApiClient client;
  final String org;
  final String meetingId;
  final SignedFetch _fetch;

  static const _every = Duration(seconds: 2);

  /// Between reads once the notetaker has left, until the final transcript is there.
  static const _overEvery = Duration(seconds: 15);
  static const _slowest = Duration(seconds: 30);

  /// The most lines the service answers at once: after as many, more are there already.
  static const _fullPage = 500;

  /// This many failed reads in a row are told.
  static const _stalledAfter = 3;

  TranscriptState get state => _state;
  TranscriptState _state = TranscriptState.loading;

  List<TranscriptItem> get items => _items;
  List<TranscriptItem> _items = const [];

  /// The notetaker is in the call, as the last line read says.
  bool get inCall => _state == TranscriptState.live && !_over;

  /// The call was still on, or barely over, when this transcript was first read.
  bool get wasLive => _wasLive;
  bool _wasLive = false;

  /// No new lines could be read for a while; it goes on trying.
  bool get stalled => _state == TranscriptState.live && _failures >= _stalledAfter;

  MeetingTranscriptLink? _live;
  final List<Map<String, dynamic>> _segments = [];
  final Set<int> _seen = {};
  int _after = 0;
  bool _over = false;
  bool _renew = false;
  int _failures = 0;

  bool _active = false;
  bool _busy = false;
  bool _disposed = false;
  Timer? _timer;

  /// An answer to a read begun before the page went out of sight is dropped.
  int _generation = 0;

  /// Follows a growing transcript while true: the page is on screen and the app in front.
  set active(bool on) {
    if (on == _active || _disposed) return;
    _active = on;
    _generation++;
    _timer?.cancel();
    if (on && _live != null) unawaited(_tick(_generation));
  }

  /// Reads it from the start, or again after a failure.
  Future<void> load() async {
    if (_busy || _live != null) return;
    _busy = true;
    _set(TranscriptState.loading);
    try {
      final s = await _read();
      if (_disposed) return;
      if (s != TranscriptState.live) return _set(s);
      _wasLive = true;
      if (_active) unawaited(_tick(++_generation));
    } finally {
      _busy = false;
    }
  }

  /// Where the transcript is now. [TranscriptState.live] leaves the lines so far to [_tick].
  Future<TranscriptState> _read() async {
    try {
      for (var renewed = false;; renewed = true) {
        final link = await client.meetingTranscript(org, meetingId);
        final url = link.url;
        if (url == null) {
          if (link.live == null) return TranscriptState.growing;
          _live = link;
          return TranscriptState.live;
        }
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

  /// One read of a growing transcript, and when the next one is due.
  Future<void> _tick(int gen) async {
    bool stale() => _disposed || gen != _generation;
    Duration next;
    try {
      if (_renew) {
        final s = await _read();
        if (stale()) {
          // Read all the same: nothing is left to follow.
          if (s != TranscriptState.live && s != TranscriptState.failed) _settle(s);
          return;
        }
        if (s != TranscriptState.live && s != TranscriptState.failed) return _settle(s);
        if (s == TranscriptState.failed) throw NetworkException();
        _renew = false;
      }
      final link = _live!;
      final url = link.live!;
      final file = await _fetch.head(
          url.replace(queryParameters: {...url.queryParameters, 'after': '$_after'}), maxTranscriptBytes);
      final page = file.truncated ? null : MeetingLivePage.fromJson(jsonDecode(utf8.decode(file.bytes)));
      if (page == null) throw BadResponseException();
      if (stale()) return;
      next = _took(link, page);
    } catch (e) {
      if (stale()) return;
      final gone = e is SignedFetchException && (e.status == 403 || e.status == 410);
      // An expired link, or lines that gave way to the final transcript: the server has the next one.
      if (gone) _renew = true;
      _failures++;
      if (_failures == _stalledAfter) _set(TranscriptState.live);
      next = gone && _failures == 1
          ? Duration.zero
          : Duration(seconds: math.min(_slowest.inSeconds, _every.inSeconds << math.min(_failures - 1, 5)));
    }
    _timer = Timer(next, () => unawaited(_tick(gen)));
  }

  Duration _took(MeetingTranscriptLink link, MeetingLivePage page) {
    var news = _state != TranscriptState.live || _failures >= _stalledAfter || page.over != _over;
    _failures = 0;
    for (final s in page.segments) {
      final seq = s['seq'];
      // A line that comes twice stays where it was first.
      if (seq is num && !_seen.add(seq.toInt())) continue;
      _segments.add(s);
      news = true;
    }
    final more = page.segments.length >= _fullPage && page.next > _after;
    _after = math.max(_after, page.next);
    _over = page.over;
    if (news) {
      _items = transcriptTimeline(link.startedAt, _segments);
      // The first pages come at once: they show together.
      if (!more || _state == TranscriptState.live) _set(TranscriptState.live);
    }
    if (more) return Duration.zero;
    if (!page.over) return _every;
    _renew = true;
    return _overEvery;
  }

  /// The transcript no longer grows.
  void _settle(TranscriptState s) {
    _live = null;
    _segments.clear();
    _seen.clear();
    _after = _failures = 0;
    _over = _renew = false;
    _set(s);
  }

  void _set(TranscriptState s) {
    if (_disposed) return;
    _state = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
