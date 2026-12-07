import '../../core/api/api_client.dart';
import '../../core/api/models.dart';
import 'transcript.dart';
import 'transcript_pager.dart';

/// One member session of a conversation and the pager reading its transcript.
class MergeSource {
  MergeSource(this.session, this.pager);
  final SessionRow session;
  final TranscriptPager pager;
}

/// Every member session's transcript as one timeline (merged-conversation-view.md §6, design §5.13): text rows
/// copied into several transcripts show once (same `postId`, the author's own copy wins), work rows stay with
/// the agent that ran them, and rows sort on event time. A member that can't be read is left out.
class MergedPager implements TranscriptReader {
  MergedPager(List<MergeSource> sources) : sources = [...sources]..sort((a, b) => a.session.sessionId.compareTo(b.session.sessionId));

  /// The members, in a fixed order (by session id) so ties and duplicates settle the same way on every read.
  final List<MergeSource> sources;

  /// Members whose read failed (403/404, offline daemon): left out of the timeline.
  final Set<String> unreadable = {};

  /// The unreadable members whose failure wasn't a refusal (403/404): worth saying.
  final Set<String> offline = {};

  @override
  List<TranscriptItem> items = [];

  /// Time (µs) of the oldest row shown when the conversation opened: rows before it came from older pages.
  int? _anchor;

  @override
  Map<String, ThreadSummary> get threads => {for (final s in _readable) ...s.pager.threads};

  @override
  bool get roots => _readable.any((s) => s.pager.roots);

  @override
  bool get hasOlder => _readable.any((s) => s.pager.hasOlder);

  @override
  List<TranscriptItem> get earlier {
    final a = _anchor;
    return a == null ? const [] : items.where((i) => (i.timeUs ?? a) < a).toList();
  }

  @override
  List<TranscriptItem> get recent {
    final a = _anchor;
    return a == null ? items : items.where((i) => (i.timeUs ?? a) >= a).toList();
  }

  Iterable<MergeSource> get _readable => sources.where((s) => !unreadable.contains(s.session.sessionId));

  /// Reads every member's newest page; throws only when none can be read.
  @override
  Future<void> loadNewest() async {
    unreadable.clear();
    offline.clear();
    await _each((s) => s.pager.loadNewest());
    _merge();
    _anchor = items.isEmpty ? null : items.first.timeUs;
  }

  @override
  Future<void> refresh() async {
    await _each((s) => s.pager.refresh(), keepFailed: true);
    _merge();
  }

  /// Pages back the members whose loaded rows end latest, so the merged window moves back without a gap.
  @override
  Future<bool> loadOlder() async {
    final bound = _bound();
    final limiting = _readable.where((s) => s.pager.hasOlder && (_oldest(s) ?? bound) >= bound).toList();
    if (limiting.isEmpty) return false;
    final ok = await Future.wait([for (final s in limiting) s.pager.loadOlder()]);
    _merge();
    return ok.any((x) => x);
  }

  /// Runs [read] on every member at once; a failed member is left out, and only all failing throws.
  Future<void> _each(Future<void> Function(MergeSource) read, {bool keepFailed = false}) async {
    Object? last;
    var failed = 0;
    final targets = keepFailed ? _readable.toList() : sources;
    await Future.wait([
      for (final s in targets)
        read(s).catchError((Object e) {
          last = e;
          failed++;
          if (!keepFailed) {
            unreadable.add(s.session.sessionId);
            if (!(e is ApiException && (e.status == 403 || e.status == 404))) offline.add(s.session.sessionId);
          }
        }),
    ]);
    if (failed == targets.length && last != null) throw last!;
  }

  /// Time (µs) of a member's oldest loaded row.
  int? _oldest(MergeSource s) {
    for (final i in s.pager.items) {
      final t = i.timeUs;
      if (t != null) return t;
    }
    return null;
  }

  /// Rows older than this may still be missing from a member with older pages: they aren't shown yet.
  int _bound() {
    var bound = -1;
    for (final s in _readable) {
      if (!s.pager.hasOlder) continue;
      final t = _oldest(s);
      if (t != null && t > bound) bound = t;
    }
    return bound;
  }

  void _merge() {
    final bound = _bound();
    items = mergeTranscripts([
      for (final s in _readable) (sessionId: s.session.sessionId, agentId: s.session.agentId, items: s.pager.items),
    ]).where((i) => (i.timeUs ?? bound) >= bound).toList();
  }
}

/// The union of member transcripts, deduplicated and ordered (see [MergedPager]). Sources come in a fixed
/// order; each source's rows are in its own seq order.
List<TranscriptItem> mergeTranscripts(
    List<({String sessionId, String agentId, List<TranscriptItem> items})> sources) {
  final byPost = <String, (int, TranscriptItem, bool)>{};
  final work = <String>{};
  final rows = <(int, int, int, TranscriptItem)>[];
  for (final (k, src) in sources.indexed) {
    var last = 0;
    for (final (n, i) in src.items.indexed) {
      i.source = src.sessionId;
      // A row without a time keeps its place after the source's previous one.
      final t = i.timeUs ?? last;
      last = t;
      final text = i.kind == ItemKind.user || i.kind == ItemKind.agent;
      final post = i.postId;
      if (text && post != null) {
        final author = i.sender == src.agentId;
        final had = byPost[post];
        if (had != null) {
          // The author's own copy has the full row; otherwise the first source's.
          if (author && !had.$3) {
            rows.removeWhere((r) => identical(r.$4, had.$2));
          } else {
            continue;
          }
        }
        byPost[post] = (k, i, author);
      } else if (!text) {
        // Members on one daemon read the same stored rows: one copy of each.
        final id = '${i.rawKind}|${i.seq}|${i.toolCallId ?? i.text}';
        if (!work.add(id)) continue;
      }
      rows.add((t, k, n, i));
    }
  }
  rows.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : (a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.compareTo(b.$3)));
  return [for (final r in rows) r.$4];
}

/// Where the "New" divider goes in a merged timeline: the first row newer than what was last read of its own
/// member here. Null when nothing was read here, nothing is newer, or every loaded row is newer.
TranscriptItem? mergedNewDivider(List<TranscriptItem> items, Map<String, int?> lastRead) {
  bool read(TranscriptItem i) {
    final m = lastRead[i.source];
    return m != null && i.seq <= m;
  }

  if (!items.any(read)) return null;
  for (final i in items) {
    final m = lastRead[i.source];
    if (m != null && i.seq > m) return i;
  }
  return null;
}
