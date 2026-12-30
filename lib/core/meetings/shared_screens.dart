import 'dart:convert';
import 'dart:typed_data';

import '../api/models.dart';

// Which shared screens a recording has, and which file shows a moment of them (agentconnect
// `google-meeting-service.md` §7.6; the console's `shared-screens.ts`). Times are milliseconds on the meeting's clock.

/// One video file of a shared screen, ten minutes of it at most.
class ScreenFile {
  const ScreenFile({
    required this.part,
    required this.share,
    required this.startMs,
    required this.endMs,
    required this.url,
    this.contentType = 'video/webm',
    this.presenter,
    this.bytes,
    this.expiresAt,
  });

  /// The recording's part it belongs to, and which of that part's shares.
  final int part;
  final int share;
  final int startMs;
  final int endMs;
  final String contentType;
  final String? presenter;
  final int? bytes;

  /// Opens the file by itself until [expiresAt], so it is never logged or kept.
  final Uri url;
  final DateTime? expiresAt;

  /// The same for the file whenever its link was signed.
  String get key => '$part:$share:$startMs';

  static ScreenFile? fromJson(dynamic j) {
    final m = asMap(j);
    final url = Uri.tryParse(asStr(m['url']) ?? '');
    if (url == null || !(url.isScheme('https') || url.isScheme('http')) || url.host.isEmpty) return null;
    if (m case {'part': num part, 'share': num share, 'startMs': num from, 'endMs': num to}) {
      return ScreenFile(
        part: part.toInt(),
        share: share.toInt(),
        startMs: from.round(),
        endMs: to.round(),
        url: url,
        contentType: asStr(m['contentType']) ?? 'video/webm',
        presenter: asStr(m['presenter']),
        bytes: m['bytes'] is num ? (m['bytes'] as num).round() : null,
        expiresAt: asDate(m['expiresAt']),
      );
    }
    return null;
  }
}

/// One person's screen from when they shared it until they stopped, in one part of the recording.
class ScreenShare {
  ScreenShare._(this.files);

  /// In time order.
  final List<ScreenFile> files;

  String get key => '${files.first.part}:${files.first.share}';
  int get startMs => files.first.startMs;
  int get endMs => files.map((f) => f.endMs).reduce((a, b) => a > b ? a : b);
  String? get presenter => files.map((f) => f.presenter).nonNulls.firstOrNull;

  /// A cut between two files this short keeps the earlier one's last picture.
  static const _cutMs = 1000;

  ScreenFile? fileAt(int ms) {
    for (final (i, f) in files.indexed) {
      final next = i + 1 < files.length ? files[i + 1].startMs : null;
      final end = next != null && next - f.endMs <= _cutMs ? next : f.endMs;
      if (f.startMs <= ms && ms < end) return f;
    }
    return null;
  }
}

/// The shares of one part, in the order they started.
List<ScreenShare> sharesOf(Iterable<ScreenFile> files, int part) {
  final shares = <int, ScreenShare>{};
  for (final f in files.where((f) => f.part == part).toList()..sort((a, b) => a.startMs.compareTo(b.startMs))) {
    (shares[f.share] ??= ScreenShare._([])).files.add(f);
  }
  return [...shares.values];
}

/// A share's number among those with the same name; null where no two of them are ever on at once.
int? shareNumber(List<ScreenShare> shares, ScreenShare share) {
  final same = [for (final s in shares) if (s.presenter == share.presenter) s];
  final atOnce = same.indexed.any((a) => same.skip(a.$1 + 1).any((b) => b.startMs < a.$2.endMs));
  return atOnce ? same.indexOf(share) + 1 : null;
}

/// What a web view is asked whether it can play, from the first bytes of a WebM file; null when they don't say.
String? webmTypeOf(Uint8List head) {
  final s = latin1.decode(head);
  for (final (id, codec) in const [
    // The profile of 8-bit video, at a level any size of a shared screen fits.
    ('V_AV1', 'av01.0.08M.08'),
    ('V_VP9', 'vp9'),
    ('V_VP8', 'vp8'),
  ]) {
    if (s.contains(id)) return 'video/webm; codecs="$codec"';
  }
  return null;
}
