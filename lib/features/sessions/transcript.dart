import '../../core/api/models.dart';
import '../../core/webchat/attachments.dart';
import '../../core/webchat/task_reply.dart';

enum ItemKind { user, agent, reasoning, tool, other }

class TranscriptItem {
  TranscriptItem({
    required this.seq,
    required this.kind,
    required this.text,
    this.sender,
    this.toolCallId,
    this.toolStatus,
    this.body,
    this.truncated = false,
    this.senderName,
    this.ts,
    this.postId,
    this.thread,
    this.handedTo,
    this.images = const [],
    this.files = const [],
    this.rawKind,
    this.eventTimeUs,
    this.taskReply,
  });

  final TaskReply? taskReply;

  /// The row's own kind, for an [ItemKind.other] row a card can be drawn for.
  final String? rawKind;

  /// The thread root this row replies in (`view=roots`); null at the root.
  final String? thread;

  /// The task thread root this message was handed to.
  final String? handedTo;

  final List<ImageAttachment> images;

  /// Files named in the message's `[attached: …]` marker (cut from [text]).
  final List<MarkedFile> files;

  /// Message id; tasks name the message that started them.
  final String? postId;
  final String? senderName;
  final DateTime? ts;
  final int? eventTimeUs;
  final int seq;
  final ItemKind kind;
  final String text;
  final String? sender;
  final String? toolCallId;
  final String? toolStatus;
  String? body;
  bool truncated;

  /// The member session this row was read from, in a transcript merged from several (null otherwise).
  String? source;

  /// When the row happened, in microseconds: the daemon's event time, else its timestamp.
  int? get timeUs => eventTimeUs ?? ts?.microsecondsSinceEpoch;
}

/// Maps API messages to display items, sorted by seq. [agentIds] are the
/// sender ids that count as agents.
List<TranscriptItem> buildTranscript(
    Iterable<ApiMessage> messages, Set<String> agentIds, {bool slack = false}) {
  final seen = <int>{};
  final out = <TranscriptItem>[];
  final sorted = messages.toList()..sort((a, b) => a.seq.compareTo(b.seq));
  for (final m in sorted) {
    if (!seen.add(m.seq)) continue;
    final ItemKind k;
    switch (m.kind) {
      case 'text':
        k = agentIds.contains(m.sender) ? ItemKind.agent : ItemKind.user;
      case 'reasoning':
        k = ItemKind.reasoning;
      case 'tool':
        k = ItemKind.tool;
      default:
        k = ItemKind.other;
    }
    var text = m.text;
    var files = const <MarkedFile>[];
    if (k == ItemKind.user || k == ItemKind.agent) (text, files) = splitFilesMarker(text);
    out.add(TranscriptItem(
      seq: m.seq,
      kind: k,
      text: text,
      images: m.images,
      files: files,
      sender: m.sender,
      toolCallId: m.toolCallId,
      toolStatus: m.toolStatus,
      body: m.body,
      taskReply: k == ItemKind.agent ? TaskReply.fromBody(m.body) : null,
      truncated: m.bodyTruncated,
      senderName: m.senderName,
      ts: m.ts,
      eventTimeUs: m.eventTimeUs,
      postId: slack ? slackThreadId(m.postId) ?? slackThreadId(m.platformTs) ?? m.postId : m.postId,
      thread: m.thread,
      handedTo: m.handedTo,
      rawKind: m.kind,
    ));
  }
  return out;
}

/// Slack thread pages are ordered by platform event time, with seq as a tie-breaker.
int compareSlackThreadItems(TranscriptItem a, TranscriptItem b) {
  final at = a.eventTimeUs ?? a.ts?.microsecondsSinceEpoch ?? a.seq;
  final bt = b.eventTimeUs ?? b.ts?.microsecondsSinceEpoch ?? b.seq;
  return at == bt ? a.seq.compareTo(b.seq) : at.compareTo(bt);
}

int compareTranscriptSeq(TranscriptItem a, TranscriptItem b) => a.seq.compareTo(b.seq);

/// Merges a refreshed newest page of a thread into [loaded], keeping replies
/// before the new page's boundary and the root if it appeared on an older page.
({List<TranscriptItem> items, bool keptOlder}) mergeThreadPage(
  List<TranscriptItem> loaded,
  List<TranscriptItem> fresh,
  String rootId, {
  int Function(TranscriptItem, TranscriptItem) compare = compareTranscriptSeq,
}) {
  final seqs = fresh.map((e) => e.seq).toSet();
  TranscriptItem? boundary;
  for (final e in fresh) {
    if (e.postId == rootId) continue;
    if (boundary == null || compare(e, boundary) < 0) boundary = e;
  }
  final kept = boundary == null
      ? const <TranscriptItem>[]
      : loaded.where((e) => !seqs.contains(e.seq) && compare(e, boundary!) < 0).toList();
  return (
    items: [...kept, ...fresh]..sort(compare),
    keptOlder: kept.isNotEmpty,
  );
}

/// Whether a thread's loaded pages reach back to the message [seq] a link
/// names. The root is always on the newest page, so it doesn't count.
bool threadReaches(List<TranscriptItem> items, String rootId, int seq) =>
    items.any((e) => e.seq == seq || (e.postId != rootId && e.seq <= seq));

/// Where the "New" divider goes: the seq of the first loaded row after
/// [lastRead], the last seq read on this device before this visit. Null when
/// the conversation was never read here, nothing is newer, or every loaded
/// row is newer: the divider then shows once "Load earlier" reaches the last
/// row read, never above the first row loaded.
int? newDividerSeq(List<TranscriptItem> items, int? lastRead) {
  if (lastRead == null || items.isEmpty || items.first.seq > lastRead) return null;
  for (final i in items) {
    if (i.seq > lastRead) return i.seq;
  }
  return null;
}

/// Merges a refreshed newest page of the main timeline into [loaded], so
/// pages loaded with "Load earlier" stay. Rows from the page's lowest seq up
/// are replaced by [fresh] (tool rows change in place); older rows are kept
/// when the page reaches back into them. `keptOlder` is false when [fresh]
/// stands alone: it is the whole conversation ([freshHasOlder] false), nothing
/// older was loaded, or so much arrived that rows may be missing in between;
/// the caller then pages back from the fresh page's own cursor.
({List<TranscriptItem> items, bool keptOlder}) mergeNewestPage(
    List<TranscriptItem> loaded, List<TranscriptItem> fresh,
    {required bool freshHasOlder}) {
  if (fresh.isEmpty || !freshHasOlder || loaded.isEmpty) return (items: fresh, keptOlder: false);
  final boundary = fresh.first.seq;
  final kept = loaded.where((e) => e.seq < boundary).toList();
  // No loaded row at or above the boundary: the page starts past what is loaded.
  if (kept.isEmpty || kept.length == loaded.length) return (items: fresh, keptOlder: false);
  return (items: [...kept, ...fresh], keptOlder: true);
}
