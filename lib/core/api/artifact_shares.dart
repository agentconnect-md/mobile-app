import 'api_client.dart';
import 'artifacts.dart';
import 'models.dart';

// Share links (agentconnect `artifacts.md` §6.3, §8.3; `mobile-artifacts.md` §5.1, §5.3): one `latest` link and one link
// per revision, `public` or `org`, as the CP's `artifacts.ts` / `artifact-shares.ts` routes send them. Ported from the
// console's `lib/artifact-share.ts`.

/// §6.3 refused the share action (403).
const artifactShareForbidden = 'ARTIFACT_SHARE_FORBIDDEN';
const artifactRevisionNotReady = 'ARTIFACT_REVISION_NOT_READY';
const artifactShareNotFound = 'ARTIFACT_SHARE_NOT_FOUND';

/// A link turned off, or an address a reset replaced (410).
const artifactShareRevoked = 'ARTIFACT_SHARE_REVOKED';

/// An `org` link read by someone who is no member of its organization (404).
const artifactShareMembersOnly = 'ARTIFACT_SHARE_MEMBERS_ONLY';

/// A reset of a link made before one link per kind, whose address was never stored (409).
const artifactShareLegacy = 'ARTIFACT_SHARE_LEGACY';

/// A share file read after its `latest` link moved on to a newer revision (409).
const artifactShareRevisionChanged = 'ARTIFACT_SHARE_REVISION_CHANGED';

/// Who turned a link on or made it; `userId` is null for someone known only by a platform identity.
class ArtifactSharePerson {
  const ArtifactSharePerson({this.userId, this.displayName, this.email, this.platform});
  final String? userId;
  final String? displayName;
  final String? email;
  final String? platform;

  static ArtifactSharePerson fromJson(dynamic j) {
    final m = asMap(j);
    return ArtifactSharePerson(
      userId: asStr(m['userId']),
      displayName: asStr(m['displayName']),
      email: asStr(m['email']),
      platform: asStr(m['platform']),
    );
  }
}

/// One link as its managers see it; the address ([link], [linkPath], [token]) only for a caller who can view the
/// artifact, and never for a legacy link.
class ArtifactShare {
  const ArtifactShare({
    required this.id,
    required this.kind,
    required this.audience,
    this.revision,
    this.live = true,
    this.legacy = false,
    this.displayTail = '',
    this.enabledBy = const ArtifactSharePerson(),
    this.createdBy = const ArtifactSharePerson(),
    this.createdAt,
    this.updatedAt,
    this.revokedAt,
    this.token,
    this.linkPath,
    this.link,
  });
  final String id;

  /// `latest` or `revision`.
  final String kind;

  /// `public` or `org`.
  final String audience;

  /// The link's own revision; null for a `latest` link.
  final int? revision;
  final bool live;
  final bool legacy;

  /// The token's last characters behind an ellipsis, to tell links apart.
  final String displayTail;
  final ArtifactSharePerson enabledBy;
  final ArtifactSharePerson createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? revokedAt;
  final String? token;
  final String? linkPath;
  final String? link;

  bool get isLatest => kind == 'latest';
  bool get isPublic => audience == 'public';

  ArtifactShare copyWith({String? audience, bool? live, DateTime? revokedAt}) => ArtifactShare(
        id: id,
        kind: kind,
        audience: audience ?? this.audience,
        revision: revision,
        live: live ?? this.live,
        legacy: legacy,
        displayTail: displayTail,
        enabledBy: enabledBy,
        createdBy: createdBy,
        createdAt: createdAt,
        updatedAt: updatedAt,
        revokedAt: revokedAt ?? this.revokedAt,
        token: token,
        linkPath: linkPath,
        link: link,
      );

  static ArtifactShare? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    final kind = asStr(m['kind']);
    final audience = asStr(m['audience']);
    if (id == null || id.isEmpty) return null;
    if (kind != 'latest' && kind != 'revision') return null;
    if (audience != 'public' && audience != 'org') return null;
    final rev = m['revision'];
    return ArtifactShare(
      id: id,
      kind: kind!,
      audience: audience!,
      revision: rev is num ? rev.toInt() : null,
      live: m['live'] != false,
      legacy: m['legacy'] == true,
      displayTail: asStr(m['displayTail']) ?? '',
      enabledBy: ArtifactSharePerson.fromJson(m['enabledBy']),
      createdBy: ArtifactSharePerson.fromJson(m['createdBy']),
      createdAt: asDate(m['createdAt']),
      updatedAt: asDate(m['updatedAt']),
      revokedAt: asDate(m['revokedAt']),
      token: asStr(m['token']),
      linkPath: asStr(m['linkPath']),
      link: asStr(m['link']),
    );
  }
}

/// The link a share sheet gives: the artifact's `latest` link, or one revision's own.
sealed class ShareTarget {
  const ShareTarget();
}

class LatestTarget extends ShareTarget {
  const LatestTarget();
  @override
  bool operator ==(Object other) => other is LatestTarget;
  @override
  int get hashCode => 0;
}

class RevisionTarget extends ShareTarget {
  const RevisionTarget(this.revision);
  final int revision;
  @override
  bool operator ==(Object other) => other is RevisionTarget && other.revision == revision;
  @override
  int get hashCode => revision;
}

/// The latest link while the newest revision is shown; the shown revision's own link otherwise (§8.3).
ShareTarget defaultShareTarget(int shown, {required bool newest}) => newest ? const LatestTarget() : RevisionTarget(shown);

bool isTargetShare(ArtifactShare s, ShareTarget target) {
  if (s.legacy) return false;
  return switch (target) {
    LatestTarget() => s.kind == 'latest',
    RevisionTarget(:final revision) => s.kind == 'revision' && s.revision == revision,
  };
}

/// The create body for a target: no revision asks for the `latest` link.
Map<String, Object> shareRequest(ShareTarget target, String audience) => switch (target) {
      LatestTarget() => {'audience': audience},
      RevisionTarget(:final revision) => {'revision': revision, 'audience': audience},
    };

/// The sheet's groups: the target link (live or off), the other live links, and the live links made before D27.
({ArtifactShare? target, List<ArtifactShare> others, List<ArtifactShare> legacy}) groupShares(
    List<ArtifactShare> shares, ShareTarget target) {
  return (
    target: shares.where((s) => isTargetShare(s, target)).firstOrNull,
    others: [for (final s in shares) if (s.live && !s.legacy && !isTargetShare(s, target)) s],
    legacy: [for (final s in shares) if (s.live && s.legacy) s],
  );
}

/// The list after one link changed: replaced in place, or first when it is new.
List<ArtifactShare> upsertShare(List<ArtifactShare> shares, ArtifactShare share) => shares.any((s) => s.id == share.id)
    ? [for (final s in shares) s.id == share.id ? share : s]
    : [share, ...shares];

/// The list after a link was turned off: an off legacy link leaves the list, any other stays as off.
List<ArtifactShare> turnedOffShare(List<ArtifactShare> shares, ArtifactShare share, DateTime at) => share.legacy
    ? [for (final s in shares) if (s.id != share.id) s]
    : upsertShare(shares, share.copyWith(live: false, revokedAt: at));

/// A link's absolute address: the CP's when it knows the console origin, else [origin] + its path; null when it is
/// not shown to the caller.
Uri? shareAddress(ArtifactShare s, Uri? origin) {
  final link = s.link == null ? null : Uri.tryParse(s.link!);
  if (link != null && link.scheme == 'https' && link.host.isNotEmpty) return link;
  final path = s.linkPath;
  if (path == null || origin == null || !path.startsWith('/')) return null;
  return origin.resolve(path);
}

/// What the caller may do with an artifact and its links (§6.3). The CP's `permissions` decide where it sends them;
/// without them the app derives them as the console does: the artifact's owner or an organization owner.
class ArtifactRights {
  const ArtifactRights({
    required this.rename,
    required this.changeAudience,
    required this.sharePublic,
    required this.manageLinks,
    required this.userId,
    required this.delete,
    this.share = false,
  });
  final bool rename;
  final bool changeAudience;

  /// Turn a link on as `public`, and switch a link's audience.
  final bool sharePublic;

  /// Turn off or reset any link.
  final bool manageLinks;

  /// Change People with access and general access (the sharing model; false from an older CP).
  final bool share;

  /// Delete the artifact.
  final bool delete;

  /// The caller's user id, which may turn off a link it last turned on.
  final String? userId;

  factory ArtifactRights.of(Artifact a, {String? role, String? userId}) {
    final p = a.permissions;
    final owns = a.viewerIsOwner || role == 'owner';
    final movable = a.visibility == 'private' || a.visibility == 'org';
    final manageLinks = p?.moderateLinks ?? p?.revokeShares ?? owns;
    return ArtifactRights(
      rename: p?.rename ?? owns,
      changeAudience: p?.changeAudience ?? (owns && movable),
      sharePublic: p?.sharePublic ?? owns,
      manageLinks: manageLinks,
      // Before the sharing model, whoever managed links could delete; now only the owner (and organization owners as
      // moderation), as the CP's `delete` says.
      delete: p?.delete ?? manageLinks,
      share: p?.share ?? false,
      userId: userId,
    );
  }

  /// The member who last turned a link on may turn it off too; the server confirms with their linked identities.
  bool canTurnOff(ArtifactShare s) => manageLinks || (userId != null && userId!.isNotEmpty && s.enabledBy.userId == userId);

  /// A legacy link's address was never stored, so it has nothing to reset.
  bool canReset(ArtifactShare s) => !s.legacy && manageLinks;
}

/// `POST /artifacts/:id/shares`: the link, and whether this request turned it on (false: it was live already, with
/// the audience it has).
class CreatedArtifactShare {
  const CreatedArtifactShare(this.share, {required this.turnedOn});
  final ArtifactShare share;
  final bool turnedOn;
}

/// What a share link shows (`POST /artifact-shares/read`): the artifact and one revision, nothing about the session,
/// owner or conversation.
class SharedArtifact {
  const SharedArtifact({
    required this.artifactId,
    required this.title,
    required this.kind,
    required this.audience,
    required this.organization,
    required this.revision,
    this.sharedAt,
  });
  final String artifactId;
  final String title;

  /// `latest`: [revision] is the newest ready one at this read; `revision`: the link's own.
  final String kind;
  final String audience;

  /// The source organization's display name, for the user-generated-content banner.
  final String organization;
  final DateTime? sharedAt;
  final ArtifactRevision revision;

  bool get isLatest => kind == 'latest';

  static SharedArtifact? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['artifactId']);
    final kind = asStr(m['kind']);
    final rev = asMap(m['revision']);
    if (id == null || !isArtifactId(id.toLowerCase()) || (kind != 'latest' && kind != 'revision')) return null;
    final r = ArtifactRevision.fromJson({...rev, 'artifactId': id});
    if (r == null) return null;
    return SharedArtifact(
      artifactId: id,
      title: asStr(m['title']) ?? '',
      kind: kind!,
      audience: asStr(m['audience']) ?? 'org',
      organization: asStr(asMap(m['organization'])['name']) ?? '',
      sharedAt: asDate(m['sharedAt']),
      revision: r,
    );
  }
}

/// What the share viewer shows for a read that failed.
enum ShareProblem { notEnabled, revoked, notFound, membersOnly, signIn, failed }

ShareProblem shareProblemOf(Object error) {
  if (error is! ApiException) return ShareProblem.failed;
  if (error.code == artifactsNotEnabled) return ShareProblem.notEnabled;
  if (error.status == 410 || error.code == artifactShareRevoked) return ShareProblem.revoked;
  if (error.code == artifactShareMembersOnly) return ShareProblem.membersOnly;
  if (error.status == 401) return ShareProblem.signIn;
  if (error.status == 404) return ShareProblem.notFound;
  return ShareProblem.failed;
}

/// A share token from a link's path segment; null for anything the CP could never have minted.
String? shareTokenOf(String? segment) {
  if (segment == null || segment.isEmpty) return null;
  final String token;
  try {
    token = Uri.decodeComponent(segment);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
  return RegExp(r'^[A-Za-z0-9_-]{1,256}$').hasMatch(token) ? token : null;
}
