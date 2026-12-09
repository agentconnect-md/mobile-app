import 'models.dart';

/// A task an agent started from a conversation (`assistant/subsessions`).
class AgentTask {
  const AgentTask({
    required this.title,
    required this.state,
    this.sessionId,
    this.startedAt,
    this.summary,
    this.summaryAt,
    this.replies = 0,
    this.threaded = false,
    this.openedForMessageId,
    this.canStop = false,
    this.visible = true,
    this.kind,
    this.followUp,
    this.parentSessionId,
  });

  /// False when the caller can see the task exists but not its conversation.
  final bool visible;
  final String? sessionId;
  final String title;

  /// open / done / failed.
  final String state;
  final DateTime? startedAt;
  final String? summary;
  final DateTime? summaryAt;
  final int replies;
  final bool threaded;

  /// The message that started it: the card is shown under that message.
  final String? openedForMessageId;
  final bool canStop;

  /// delegated / follow-up / approved-proposal; null from a server that does
  /// not say (an older one), whose rows read as tasks.
  final String? kind;

  /// Present on a follow-up row (`kind: follow-up`): a reminder, or work the
  /// agent comes back to or checks on later.
  final TaskFollowUp? followUp;

  /// The conversation the row is listed under (`parent.sessionId`); a
  /// follow-up is ended under it.
  final String? parentSessionId;

  /// A follow-up runs only while it checks; any other task while it is open
  /// (the console's `taskRunning`).
  bool get running => followUp != null ? followUp!.status == 'checking' : state == 'open';

  /// A follow-up with no session yet (a reminder, or one before its first
  /// check) is ended by its own id under its conversation.
  bool get endsByFollowUpId => sessionId == null && followUp?.id != null && parentSessionId != null;

  /// What the viewer may stop: an open task with something to stop it by
  /// (the console's `canStop` and `taskStopKey`).
  bool get stoppable => state == 'open' && canStop && (sessionId != null || endsByFollowUpId);

  /// This row once its follow-up was ended here: stopped, nothing to stop.
  AgentTask ended() {
    final followUp = this.followUp;
    if (followUp == null) return this;
    return AgentTask(
      title: title,
      state: 'done',
      sessionId: sessionId,
      startedAt: startedAt,
      summary: summary,
      summaryAt: summaryAt,
      replies: replies,
      threaded: threaded,
      openedForMessageId: openedForMessageId,
      visible: visible,
      kind: kind,
      followUp: TaskFollowUp(
        id: followUp.id,
        status: 'stopped',
        once: followUp.once,
        gettingToKnow: followUp.gettingToKnow,
        lastCheckAt: followUp.lastCheckAt,
      ),
      parentSessionId: parentSessionId,
    );
  }

  factory AgentTask.fromJson(dynamic j) {
    final m = asMap(j);
    final kind = asStr(m['kind']);
    final r = m['replies'];
    return AgentTask(
      sessionId: asStr(m['sessionId']),
      title: asStr(m['title']) ?? '',
      state: asStr(m['state']) ?? 'open',
      startedAt: asDate(m['startedAt']),
      summary: asStr(m['summary']),
      summaryAt: asDate(m['summaryUpdatedAt']),
      replies: r is num ? r.toInt() : 0,
      threaded: m['threaded'] == true,
      openedForMessageId: asStr(m['openedForMessageId']),
      canStop: m['canStop'] == true,
      visible: m['visible'] != false,
      kind: kind,
      followUp: kind == 'follow-up' && m['followUp'] is Map ? TaskFollowUp.fromJson(m['followUp']) : null,
      parentSessionId: asStr(asMap(m['parent'])['sessionId']),
    );
  }
}

/// A follow-up's state on its task row (`followUp` on a subsessions row).
class TaskFollowUp {
  const TaskFollowUp({
    this.id,
    required this.status,
    this.nextCheck,
    this.once,
    this.gettingToKnow = false,
    this.lastCheckAt,
  });

  /// Its own id, from a daemon that ends a follow-up by it.
  final String? id;

  /// waiting / checking / paused / done / stopped.
  final String status;

  /// When it checks next, or when one that happens once does.
  final DateTime? nextCheck;

  /// It happens once at [nextCheck]: `do` comes back to its conversation,
  /// `remind` posts its fixed text (a reminder). Null for one that checks
  /// until done.
  final String? once;

  /// A getting-to-know task of its conversation.
  final bool gettingToKnow;

  /// Its newest check, where the row is visible.
  final DateTime? lastCheckAt;

  bool get reminder => once == 'remind';

  factory TaskFollowUp.fromJson(dynamic j) {
    final m = asMap(j);
    final checks = asList(m['recentChecks']);
    return TaskFollowUp(
      id: asStr(m['id']),
      status: asStr(m['status']) ?? 'waiting',
      nextCheck: asDate(m['nextCheck']),
      once: asStr(m['once']),
      gettingToKnow: m['gettingToKnow'] == true,
      lastCheckAt: checks.isEmpty ? null : asDate(asMap(checks.first)['at']),
    );
  }
}

class FileEntry {
  const FileEntry(this.name, this.type, {this.size, this.mtime});
  final String name;

  /// dir / file / symlink / other.
  final String type;
  final num? size;
  final DateTime? mtime;
  bool get isDir => type == 'dir';
  factory FileEntry.fromJson(dynamic j) {
    final m = asMap(j);
    final s = m['size'];
    return FileEntry(asStr(m['name']) ?? '', asStr(m['type']) ?? 'other',
        size: s is num ? s : null, mtime: asDate(m['mtime']));
  }
}

class DirPage {
  const DirPage(this.path, this.exists, this.entries, this.nextCursor);
  final String path;
  final bool exists;
  final List<FileEntry> entries;
  final String? nextCursor;

  /// This page and the [next] one, folders first again.
  DirPage followedBy(DirPage next) =>
      DirPage(path, exists, _sorted([...entries, ...next.entries]), next.nextCursor);

  static List<FileEntry> _sorted(List<FileEntry> list) => list
    ..sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  factory DirPage.fromJson(dynamic j) {
    final m = asMap(j);
    final list = _sorted(asList(m['entries']).map(FileEntry.fromJson).toList());
    return DirPage(asStr(m['path']) ?? '', m['exists'] != false, list, asStr(m['nextCursor']));
  }
}

class FileSlice {
  const FileSlice(this.text, this.binary, this.truncated, this.exists,
      {this.size, this.mtime, this.isDir = false, this.nextOffset});
  final String text;
  final bool binary;
  final bool truncated;
  final bool exists;

  /// Whole file size in bytes (not the slice's).
  final int? size;
  final DateTime? mtime;

  /// The path is a folder: the daemon answers `type: dir` with no bytes.
  final bool isDir;

  /// Where the next slice starts while [truncated].
  final int? nextOffset;

  /// This slice followed by [next] (the following page of the same file).
  FileSlice append(FileSlice next) => FileSlice(text + next.text, binary, next.truncated, exists,
      size: next.size ?? size, mtime: next.mtime ?? mtime, isDir: isDir, nextOffset: next.nextOffset);

  factory FileSlice.fromJson(dynamic j) {
    final m = asMap(j);
    int? n(dynamic v) => v is num ? v.toInt() : null;
    return FileSlice(
      asStr(m['content']) ?? asStr(m['data']) ?? '',
      asStr(m['encoding']) == 'none',
      m['truncated'] == true,
      m['exists'] != false,
      size: n(m['size']),
      mtime: asDate(m['mtime']),
      isDir: m['type'] == 'dir',
      nextOffset: n(m['nextOffset']),
    );
  }
}

class GitFile {
  const GitFile(this.path, this.index, this.workingDir, {this.additions, this.deletions});
  final String path;
  final String index;
  final String workingDir;
  final int? additions;
  final int? deletions;

  /// One letter like `git status --short`: M, A, D, R, ?.
  String get code {
    final c = index.trim().isNotEmpty && index != ' ' ? index : workingDir;
    if (c == '?') return 'A';
    return c.isEmpty ? 'M' : c.substring(0, 1).toUpperCase();
  }

  factory GitFile.fromJson(dynamic j) {
    final m = asMap(j);
    int? n(dynamic v) => v is num ? v.toInt() : null;
    return GitFile(asStr(m['path']) ?? '', asStr(m['index']) ?? '', asStr(m['workingDir']) ?? '',
        additions: n(m['additions']), deletions: n(m['deletions']));
  }
}

class GitStatus {
  const GitStatus({
    required this.isRepo,
    required this.clean,
    this.branch,
    this.tracking,
    this.dir,
    this.files = const [],
  });
  final bool isRepo;
  final bool clean;
  final String? branch;
  final String? tracking;
  final String? dir;
  final List<GitFile> files;

  /// "origin/main" → "main".
  String? get base {
    final t = tracking;
    if (t == null || t.isEmpty) return null;
    final i = t.indexOf('/');
    return i >= 0 ? t.substring(i + 1) : t;
  }

  factory GitStatus.fromJson(dynamic j) {
    final m = asMap(j);
    return GitStatus(
      isRepo: m['isRepo'] == true,
      clean: m['clean'] == true,
      branch: asStr(m['branch']),
      tracking: asStr(m['tracking']),
      dir: asStr(m['agentDir']),
      files: asList(m['files']).map(GitFile.fromJson).where((f) => f.path.isNotEmpty).toList(),
    );
  }
}

class CommitResult {
  const CommitResult(this.ok, {this.sha, this.reason});
  final bool ok;
  final String? sha;
  final String? reason;
  factory CommitResult.fromJson(dynamic j) {
    final m = asMap(j);
    final r = m['reason'];
    return CommitResult(m['ok'] == true, sha: asStr(m['sha']), reason: r is String ? r : asStr(asMap(r)['code']));
  }
}
