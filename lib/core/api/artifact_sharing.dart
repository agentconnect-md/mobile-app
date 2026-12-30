import 'artifact_shares.dart';
import 'models.dart';

// The control plane returns effective General access (artifacts.md D53–55). Named grants still accumulate separately.

/// The CP's refusals of the sharing routes.
const artifactAccessPrincipalInvalid = 'ARTIFACT_ACCESS_PRINCIPAL_INVALID';
const artifactTransferForbidden = 'ARTIFACT_TRANSFER_FORBIDDEN';
const artifactTransferTargetInvalid = 'ARTIFACT_TRANSFER_TARGET_INVALID';
const artifactNoConversation = 'ARTIFACT_NO_CONVERSATION';

/// Whoever runs the deployment keeps this one, or every one, from being public (403; artifacts.md §8.5).
const artifactPublicBlocked = 'ARTIFACT_PUBLIC_BLOCKED';
const artifactPublicDisabled = 'ARTIFACT_PUBLIC_DISABLED';

/// The owner changed while a transfer was on its way (409); trying again is safe.
const artifactChanged = 'ARTIFACT_CHANGED';

/// A role someone on the list, or general access, gives.
enum ArtifactGrantRole { viewer, editor }

ArtifactGrantRole _role(dynamic v) => v == 'editor' ? ArtifactGrantRole.editor : ArtifactGrantRole.viewer;

/// The four tiers of general access, narrowest first (§6.2).
enum GeneralAccessTier { restricted, conversation, organization, link }

GeneralAccessTier? _tier(dynamic v) => GeneralAccessTier.values.where((t) => t.name == v).firstOrNull;

/// Who an entry on the list is: a person (or a chat identity not linked yet), the organization, one conversation's
/// members, or an agent's editors.
sealed class ArtifactPrincipal {
  const ArtifactPrincipal();

  /// The entry's name in the CP (`principalKey`), which `DELETE /access?key=` takes.
  String get key;

  /// The principal as a request names it, without what the CP added to show it.
  Map<String, Object> toJson();

  static ArtifactPrincipal? fromJson(dynamic j) {
    final m = asMap(j);
    switch (asStr(m['kind'])) {
      case 'identity':
        final identity = asStr(m['identity']);
        if (identity == null || identity.isEmpty) return null;
        return IdentityPrincipal(identity, person: m['person'] is Map ? ArtifactSharePerson.fromJson(m['person']) : null);
      case 'organization':
        return const OrganizationPrincipal();
      case 'conversation':
        final provider = asStr(m['provider']);
        final scopeId = asStr(m['scopeId']);
        if (provider == null || scopeId == null) return null;
        return ConversationPrincipal(provider: provider, scopeId: scopeId);
      case 'agentEditors':
        final agentId = asStr(m['agentId']);
        if (agentId == null) return null;
        return AgentEditorsPrincipal(agentId, agentName: asStr(m['agentName']));
    }
    return null;
  }

  @override
  bool operator ==(Object other) => other is ArtifactPrincipal && other.key == key;
  @override
  int get hashCode => key.hashCode;
  @override
  String toString() => key;
}

/// `user:<id>` for a member, or `<platform>:<workspace>:<uid>` for a chat user who takes effect once linked.
class IdentityPrincipal extends ArtifactPrincipal {
  const IdentityPrincipal(this.identity, {this.person});
  final String identity;

  /// How the CP names the person; absent on a principal built here.
  final ArtifactSharePerson? person;

  factory IdentityPrincipal.member(String userId) => IdentityPrincipal('user:$userId');

  /// The member's user id, or null for a chat identity.
  String? get userId => identity.startsWith('user:') ? identity.substring(5) : null;
  bool get isMember => userId != null;

  @override
  String get key => 'identity:$identity';
  @override
  Map<String, Object> toJson() => {'kind': 'identity', 'identity': identity};
}

class OrganizationPrincipal extends ArtifactPrincipal {
  const OrganizationPrincipal();
  @override
  String get key => 'organization';
  @override
  Map<String, Object> toJson() => {'kind': 'organization'};
}

class ConversationPrincipal extends ArtifactPrincipal {
  const ConversationPrincipal({required this.provider, required this.scopeId});
  final String provider;
  final String scopeId;
  @override
  String get key => 'conversation:$provider:$scopeId';
  @override
  Map<String, Object> toJson() => {'kind': 'conversation', 'provider': provider, 'scopeId': scopeId};
}

/// An agent's editors as a group; the CP only lets an existing entry's role change, or the entry go.
class AgentEditorsPrincipal extends ArtifactPrincipal {
  const AgentEditorsPrincipal(this.agentId, {this.agentName});
  final String agentId;

  /// Null once the agent was deleted.
  final String? agentName;
  @override
  String get key => 'agent-editors:$agentId';
  @override
  Map<String, Object> toJson() => {'kind': 'agentEditors', 'agentId': agentId};
}

/// One People-with-access entry; [key] names it to `removeArtifactAccess`.
class ArtifactAccessEntry {
  const ArtifactAccessEntry({required this.key, required this.principal, required this.role});
  final String key;
  final ArtifactPrincipal principal;
  final ArtifactGrantRole role;

  static ArtifactAccessEntry? fromJson(dynamic j) {
    final m = asMap(j);
    final principal = ArtifactPrincipal.fromJson(m['principal']);
    if (principal == null) return null;
    final key = asStr(m['key']);
    return ArtifactAccessEntry(key: key == null || key.isEmpty ? principal.key : key, principal: principal, role: _role(m['role']));
  }
}

/// General access: its tier and the role the last three give. There is no "listed" setting any more: whoever has
/// access finds the artifact under Artifacts, so the CP's `generalAccess.listed` is not read.
class GeneralAccess {
  const GeneralAccess({
    required this.tier,
    this.role = ArtifactGrantRole.viewer,
    this.inherited,
    this.sourceFolderId,
    this.linkPath,
  });

  /// Null only on older servers where ancestor access was additive.
  final bool? inherited;
  final String? sourceFolderId;
  final String? linkPath;

  final GeneralAccessTier tier;

  /// Meaningless for [GeneralAccessTier.restricted].
  final ArtifactGrantRole role;

  GeneralAccess copyWith({ArtifactGrantRole? role}) => GeneralAccess(
        tier: tier, role: role ?? this.role, inherited: inherited, sourceFolderId: sourceFolderId, linkPath: linkPath);

  /// `PUT /general-access`'s body. `listed` is always true: the CP still takes it, defaults it to false when it is
  /// left out, and keeps it on the organization tier only, so nothing this app writes becomes unlisted.
  Map<String, Object> toJson() => {'tier': tier.name, 'role': role.name, 'listed': true};

  @override
  bool operator ==(Object other) => other is GeneralAccess && other.tier == tier && other.role == role &&
      other.inherited == inherited && other.sourceFolderId == sourceFolderId && other.linkPath == linkPath;
  @override
  int get hashCode => Object.hash(tier, role, inherited, sourceFolderId, linkPath);
  @override
  String toString() => 'GeneralAccess(${tier.name}, ${role.name})';
}

/// The effective scope. Only the server can authorize disclosing its name.
class ArtifactConversation {
  const ArtifactConversation({required this.provider, required this.scopeId, this.displayName});
  final String provider;
  final String scopeId;
  final String? displayName;

  ConversationPrincipal get principal => ConversationPrincipal(provider: provider, scopeId: scopeId);
}

/// `getArtifact`'s `sharing`: absent from a CP before the sharing model. Its `editorsCanShare` is not read: editors
/// never change who has access (the CP keeps sending it, always off, for older builds).
class ArtifactSharing {
  const ArtifactSharing({
    this.owner,
    required this.generalAccess,
    this.conversation,
    this.entries = const [],
  });

  /// Null when organization owners manage the artifact; `userId` null for an owner known only by a chat identity.
  final ArtifactSharePerson? owner;
  final GeneralAccess generalAccess;
  final ArtifactConversation? conversation;
  final List<ArtifactAccessEntry> entries;

  static ArtifactSharing? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final g = asMap(m['generalAccess']);
    final tier = _tier(g['tier']);
    if (tier == null) return null;
    final c = asMap(m['conversation']);
    final provider = asStr(c['provider']);
    final scopeId = asStr(c['scopeId']);
    return ArtifactSharing(
      owner: m['owner'] is Map ? ArtifactSharePerson.fromJson(m['owner']) : null,
      generalAccess: GeneralAccess(
        tier: tier,
        role: _role(g['role']),
        inherited: g['inherited'] is bool ? g['inherited'] as bool : null,
        sourceFolderId: asStr(g['sourceFolderId']),
        linkPath: asStr(g['linkPath']),
      ),
      conversation: provider != null && scopeId != null
          ? ArtifactConversation(provider: provider, scopeId: scopeId, displayName: asStr(c['displayName']))
          : null,
      entries: asList(m['entries']).map(ArtifactAccessEntry.fromJson).whereType<ArtifactAccessEntry>().toList(),
    );
  }

  /// The keys of the entries on the list, and the owner's, which the add field leaves out.
  Set<String> get listedKeys => {
        for (final e in entries) e.key,
        if (owner?.userId case final id?) IdentityPrincipal.member(id).key,
      };

  /// The general access tiers offered: Anyone in the conversation only on an artifact created in one (§6.2).
  List<GeneralAccessTier> get tiers => conversation != null
      ? GeneralAccessTier.values
      : const [GeneralAccessTier.restricted, GeneralAccessTier.organization, GeneralAccessTier.link];
}

/// Used only for the additive folder model on older servers.
bool narrowsAccess(GeneralAccessTier from, GeneralAccessTier to) => to.index < from.index;

/// The general access a tier picked from the menu sets: the role carries over between the wider tiers (the console's
/// `pickTier`).
GeneralAccess nextGeneralAccess(GeneralAccess current, GeneralAccessTier tier) => GeneralAccess(
      tier: tier,
      role: tier == GeneralAccessTier.restricted || current.tier == GeneralAccessTier.restricted
          ? ArtifactGrantRole.viewer
          : current.role,
    );

// The CP's chat identity shape: a platform, then at least a workspace and a user id, no colon or whitespace inside.
final _chatIdentity = RegExp(r'^[a-z][a-z0-9_-]*(?::[^:\s]+){2,}$');

/// A typed `<platform>:<workspace>:<uid>` that can go on the list before it is linked; null for anything else.
String? chatIdentityOf(String text) {
  final identity = text.trim();
  return identity.length <= 512 && !identity.startsWith('user:') && _chatIdentity.hasMatch(identity) ? identity : null;
}

/// The member an entry can transfer ownership to: a member's own entry, never a group or a chat identity, and only
/// a current member (§6.4). [memberIds] null when the members could not be read: the CP decides then.
String? transferTargetOf(ArtifactAccessEntry entry, Set<String>? memberIds) {
  final p = entry.principal;
  if (p is! IdentityPrincipal) return null;
  final userId = p.person?.userId ?? p.userId;
  if (!p.isMember || userId == null || userId.isEmpty) return null;
  return memberIds == null || memberIds.contains(userId) ? userId : null;
}

/// The live `latest` public link, which is Anyone with the link (§8.3).
ArtifactShare? publicLatestShare(List<ArtifactShare> shares) =>
    shares.where((s) => s.kind == 'latest' && s.live && !s.legacy && s.audience == 'public').firstOrNull;

/// Copy and system share use the same latest address. Never substitute a standalone token
/// for a folder link, even while its path is unavailable.
Uri? copyLinkAddress(GeneralAccess general, List<ArtifactShare>? shares, Uri? consoleAddress, Uri? origin,
    {required String artifactId}) {
  if (general.tier != GeneralAccessTier.link) return consoleAddress;
  if (general.inherited == true) {
    final path = general.linkPath;
    if (path == null || origin == null || origin.scheme != 'https' || origin.host.isEmpty || origin.userInfo.isNotEmpty) {
      return null;
    }
    if (!RegExp(r'^/share/folders/[A-Za-z0-9_-]{1,256}\?').hasMatch(path)) return null;
    final relative = Uri.tryParse(path);
    if (relative == null || relative.hasFragment) return null;
    try {
      final ids = relative.queryParametersAll['artifact'];
      if (ids == null || ids.length != 1 || ids.single != artifactId) return null;
    } on FormatException {
      return null;
    }
    return origin.resolveUri(relative);
  }
  final latest = shares == null ? null : publicLatestShare(shares);
  return latest == null ? null : shareAddress(latest, origin);
}

/// Old links still available for revocation, separate from Copy link.
List<ArtifactShare> linksApart(List<ArtifactShare> shares) =>
    [for (final s in shares) if (s.live && (s.legacy || !s.isLatest || !s.isPublic)) s];
