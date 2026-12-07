import 'models.dart';

/// One check on the pull request's head commit.
class PrCheck {
  const PrCheck({required this.name, required this.state, this.detail, this.startedAt, this.completedAt, this.url});
  final String name;

  /// success / failure / pending / skipped / neutral.
  final String state;

  /// GitHub's own word for it, verbatim.
  final String? detail;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? url;

  /// How long a finished check ran; null when either end is missing (the console shows none either).
  Duration? get duration {
    final s = startedAt, c = completedAt;
    if (s == null || c == null) return null;
    final d = c.difference(s);
    return d.isNegative ? null : d;
  }

  factory PrCheck.fromJson(dynamic j) {
    final m = asMap(j);
    return PrCheck(
      name: asStr(m['name']) ?? '',
      state: asStr(m['state']) ?? 'neutral',
      detail: asStr(m['detail']),
      startedAt: asDate(m['startedAt']),
      completedAt: asDate(m['completedAt']),
      url: asStr(m['url']),
    );
  }
}

/// One reviewer's current review.
class PrReview {
  const PrReview({required this.author, required this.state, this.isBot = false});
  final String author;

  /// approved / changes_requested / commented / dismissed / pending.
  final String state;
  final bool isBot;
  factory PrReview.fromJson(dynamic j) {
    final m = asMap(j);
    return PrReview(author: asStr(m['author']) ?? '', state: asStr(m['state']) ?? 'commented', isBot: m['isBot'] == true);
  }
}

/// One unresolved review thread. The body is user content, shown as plain text.
class PrThread {
  const PrThread({required this.location, required this.body, required this.author, this.isOutdated = false});

  /// `path:line`, the path alone, or empty for a pull-request-level thread.
  final String location;
  final String body;
  final String author;
  final bool isOutdated;
  factory PrThread.fromJson(dynamic j) {
    final m = asMap(j);
    return PrThread(
      location: asStr(m['location']) ?? '',
      body: asStr(m['body']) ?? '',
      author: asStr(m['author']) ?? '',
      isOutdated: m['isOutdated'] == true,
    );
  }
}

/// `GET /sessions/:id/pull-request`: the pull request this session works on, with GitHub's live state
/// (mirrors the console's `SessionPullRequestDto`; a field an older server omits reads as the console reads it).
class SessionPullRequest {
  const SessionPullRequest({
    required this.repoFullName,
    required this.pullNumber,
    required this.title,
    required this.url,
    required this.headRef,
    required this.baseRef,
    this.provider = 'github',
    this.body = '',
    this.state,
    this.isDraft,
    this.headOid,
    this.additions,
    this.deletions,
    this.reviewDecision,
    this.checks = const [],
    this.checksTruncated = false,
    this.reviews = const [],
    this.threads = const [],
    this.unresolvedCount = 0,
    this.threadsTruncated = false,
    this.autoMergeArmed,
    this.autoMergePlacement,
    this.autoMergeWaitingOn,
    this.autoMergeError,
    this.autoMergeSessionPlaced = false,
    this.canArmAutoMerge = false,
    this.canMerge,
    this.degraded = false,
    this.degradedReason,
    this.agentReview,
    this.linkedBy = 'run',
    this.linkBranch,
    this.linkScope,
    this.linkAmbiguous = false,
  });

  /// The code host; GitHub when the server does not say.
  final String provider;
  final String repoFullName;
  final int pullNumber;
  final String title;

  /// The description as plain text; empty while degraded.
  final String body;

  /// open / closed / merged; null only when degraded with no stored fact.
  final String? state;
  final bool? isDraft;
  final String url;
  final String headRef;
  final String baseRef;

  /// The head commit this answer describes; null when degraded or from an older server.
  final String? headOid;
  final int? additions;
  final int? deletions;

  /// approved / changes_requested / review_required.
  final String? reviewDecision;
  final List<PrCheck> checks;
  final bool checksTruncated;
  final List<PrReview> reviews;
  final List<PrThread> threads;

  /// A floor when [threadsTruncated].
  final int unresolvedCount;
  final bool threadsTruncated;

  /// Whether a merge-when-ready watcher is armed; null when nobody could be asked.
  final bool? autoMergeArmed;
  final String? autoMergePlacement;
  final String? autoMergeWaitingOn;
  final String? autoMergeError;
  final bool autoMergeSessionPlaced;

  /// The owning agent's access allows merging.
  final bool canArmAutoMerge;

  /// This caller may merge; null from a server that predates the check, which offers no writes in the app.
  final bool? canMerge;
  final bool degraded;

  /// rate_limited / denied / unreachable.
  final String? degradedReason;

  /// The agent's own recorded review; present only when degraded.
  final String? agentReview;

  /// run / head-branch.
  final String linkedBy;
  final String? linkBranch;

  /// session / shared.
  final String? linkScope;
  final bool linkAmbiguous;

  bool get open => state == 'open';
  bool get shared => linkScope == 'shared';

  /// Checks by state, for the collapsed summary.
  int count(String checkState) => checks.where((c) => c.state == checkState).length;

  static int _int(dynamic v, [int or = 0]) => v is num ? v.toInt() : or;
  static int? _intOrNull(dynamic v) => v is num ? v.toInt() : null;
  static bool? _boolOrNull(dynamic v) => v is bool ? v : null;

  factory SessionPullRequest.fromJson(dynamic j) {
    final m = asMap(j);
    final number = _intOrNull(m['pullNumber']);
    final repo = asStr(m['repoFullName']);
    if (number == null || repo == null) throw const FormatException('pull request');
    return SessionPullRequest(
      provider: asStr(m['provider']) ?? 'github',
      repoFullName: repo,
      pullNumber: number,
      title: asStr(m['title']) ?? '',
      body: asStr(m['body']) ?? '',
      state: asStr(m['state']),
      isDraft: _boolOrNull(m['isDraft']),
      url: asStr(m['url']) ?? '',
      headRef: asStr(m['headRef']) ?? '',
      baseRef: asStr(m['baseRef']) ?? '',
      headOid: asStr(m['headOid']),
      additions: _intOrNull(m['additions']),
      deletions: _intOrNull(m['deletions']),
      reviewDecision: asStr(m['reviewDecision']),
      checks: [for (final c in asList(m['checks'])) PrCheck.fromJson(c)],
      checksTruncated: m['checksTruncated'] == true,
      reviews: [for (final r in asList(m['reviews'])) PrReview.fromJson(r)],
      threads: [for (final t in asList(m['threads'])) PrThread.fromJson(t)],
      unresolvedCount: _int(m['unresolvedCount']),
      threadsTruncated: m['threadsTruncated'] == true,
      autoMergeArmed: _boolOrNull(m['autoMergeArmed']),
      autoMergePlacement: asStr(m['autoMergePlacement']),
      autoMergeWaitingOn: asStr(m['autoMergeWaitingOn']),
      autoMergeError: asStr(m['autoMergeError']),
      autoMergeSessionPlaced: m['autoMergeSessionPlaced'] == true,
      canArmAutoMerge: m['canArmAutoMerge'] == true,
      canMerge: _boolOrNull(m['canMerge']),
      degraded: m['degraded'] == true,
      degradedReason: asStr(m['degradedReason']),
      agentReview: asStr(m['agentReview']),
      linkedBy: asStr(m['linkedBy']) ?? 'run',
      linkBranch: asStr(m['linkBranch']),
      linkScope: asStr(m['linkScope']),
      linkAmbiguous: m['linkAmbiguous'] == true,
    );
  }
}

/// The edge watcher's state after an arm or disarm (`POST …/pull-request/auto-merge`).
class AutoMergeState {
  const AutoMergeState({required this.armed, this.placement, this.waitingOn, this.error});
  final bool armed;
  final String? placement;
  final String? waitingOn;
  final String? error;
  factory AutoMergeState.fromJson(dynamic j) {
    final m = asMap(j);
    return AutoMergeState(
      armed: m['armed'] == true,
      placement: asStr(m['placement']),
      waitingOn: asStr(m['waitingOn']),
      error: asStr(m['error']),
    );
  }
}

/// The merge route's refusal when the head the caller saw is no longer the head.
const prHeadMoved = 'PULL_REQUEST_HEAD_MOVED';

/// Arming would merge at once: use Merge, which is confirmed.
const autoMergeAlreadyMergeable = 'AUTO_MERGE_ALREADY_MERGEABLE';

/// The pod the watcher belongs in is asleep.
const autoMergeSandboxAsleep = 'AUTO_MERGE_SANDBOX_ASLEEP';
