import 'artifact_sharing.dart';
import 'models.dart';

// What the folders above an artifact give it (agentconnect `artifacts.md` §6.1 rule 9, §6.4, §15; agentconnect#4769,
// #4770, #4772). Folders stay out of the app; only the share panel reads them, to show the access a folder gives the
// artifact as the console does. Ported from the console's `lib/artifact-share.ts` (`inheritedFrom`, `shareRows`,
// `lowersInherited`, `generalAccessHeldByFolder`).

/// A folder as an artifact or a path names it.
class ArtifactFolderRef {
  const ArtifactFolderRef({required this.id, required this.name});
  final String id;
  final String name;

  static ArtifactFolderRef? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final id = asStr(m['id']);
    if (id == null || id.isEmpty) return null;
    return ArtifactFolderRef(id: id, name: asStr(m['name']) ?? '');
  }

  @override
  bool operator ==(Object other) => other is ArtifactFolderRef && other.id == id && other.name == name;
  @override
  int get hashCode => Object.hash(id, name);
}

/// `GET /orgs/{org}/artifact-folders/{folderId}`, as far as the share panel reads it: the folder's sharing and
/// [path], the folders above it the caller can view, top first.
class ArtifactFolder {
  const ArtifactFolder({required this.id, required this.name, this.path = const [], required this.sharing});
  final String id;
  final String name;
  final List<ArtifactFolderRef> path;
  final ArtifactSharing sharing;

  ArtifactFolderRef get ref => ArtifactFolderRef(id: id, name: name);

  static ArtifactFolder? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    final sharing = ArtifactSharing.fromJson(m['sharing']);
    if (id == null || id.isEmpty || sharing == null) return null;
    return ArtifactFolder(
      id: id,
      name: asStr(m['name']) ?? '',
      path: asList(m['path']).map(ArtifactFolderRef.fromJson).whereType<ArtifactFolderRef>().toList(),
      sharing: sharing,
    );
  }
}

int _roleRank(ArtifactGrantRole r) => r.index;

int _accessRank(GeneralAccessTier tier, ArtifactGrantRole role) => tier.index * 2 + _roleRank(role);

/// One grant a folder above gives an artifact, shown greyed in its share panel with the folder's name.
class InheritedEntry {
  const InheritedEntry({required this.key, required this.principal, required this.role, required this.folder});
  final String key;
  final ArtifactPrincipal principal;
  final ArtifactGrantRole role;
  final ArtifactFolderRef folder;

  /// The grant as a People-with-access entry, to name it as the panel names its own.
  ArtifactAccessEntry get entry => ArtifactAccessEntry(key: key, principal: principal, role: role);
}

/// The general access a folder above gives an artifact: the widest one in the chain.
class InheritedGeneralAccess {
  const InheritedGeneralAccess({required this.access, required this.folder, this.conversation});
  final GeneralAccess access;
  final ArtifactFolderRef folder;

  /// The folder's conversation, which names "Anyone in the conversation".
  final ArtifactConversation? conversation;
}

/// What the folders above an artifact give it.
class Inherited {
  const Inherited({this.entries = const {}, this.generalAccess});

  /// By entry key, in the order the folders were read (nearest first).
  final Map<String, InheritedEntry> entries;
  final InheritedGeneralAccess? generalAccess;

  static const nothing = Inherited();
}

/// What the folders above an artifact give it (rule 9), [chain] nearest folder first: each list entry, each folder's
/// owner (as an Editor, rule 10), and the widest general access. A principal keeps its highest role; between equals,
/// the nearest folder, which is the one to change.
Inherited inheritedFrom(List<ArtifactFolder> chain, {bool legacyGeneralAccess = true}) {
  final entries = <String, InheritedEntry>{};
  InheritedGeneralAccess? general;
  void keep(InheritedEntry next) {
    final held = entries[next.key];
    if (held == null || _roleRank(next.role) > _roleRank(held.role)) entries[next.key] = next;
  }

  for (final folder in chain) {
    final ref = folder.ref;
    final s = folder.sharing;
    if (s.owner?.userId case final userId? when userId.isNotEmpty) {
      final principal = IdentityPrincipal('user:$userId', person: s.owner);
      keep(InheritedEntry(key: principal.key, principal: principal, role: ArtifactGrantRole.editor, folder: ref));
    }
    for (final e in s.entries) {
      keep(InheritedEntry(key: e.key, principal: e.principal, role: e.role, folder: ref));
    }
    // D53: newer servers already resolved the tier, even when it is Restricted.
    if (!legacyGeneralAccess) continue;
    final g = s.generalAccess;
    if (g.tier != GeneralAccessTier.restricted &&
        (general == null || _accessRank(g.tier, g.role) > _accessRank(general.access.tier, general.access.role))) {
      general = InheritedGeneralAccess(access: g, folder: ref, conversation: s.conversation);
    }
  }
  return Inherited(entries: entries, generalAccess: general);
}

/// A row of People with access: the artifact's own entry, or one a folder gives at least as much as the artifact's
/// own entry for the same principal ([own]) does.
sealed class ShareRow {
  const ShareRow();
}

class OwnShareRow extends ShareRow {
  const OwnShareRow(this.entry);
  final ArtifactAccessEntry entry;
}

class InheritedShareRow extends ShareRow {
  const InheritedShareRow(this.inherited, {this.own});
  final InheritedEntry inherited;
  final ArtifactAccessEntry? own;
}

/// The list's rows: the artifact's entries in order, each merged into what a folder gives the same principal when that
/// is at least as much, then the rest of what folders give, leaving out the artifact's owner ([ownerKey]).
List<ShareRow> shareRows(List<ArtifactAccessEntry> entries, Inherited inherited, String? ownerKey) {
  final rows = <ShareRow>[
    for (final e in entries)
      if (inherited.entries[e.key] case final from? when _roleRank(e.role) <= _roleRank(from.role))
        InheritedShareRow(from, own: e)
      else
        OwnShareRow(e),
  ];
  final own = {for (final e in entries) e.key};
  for (final from in inherited.entries.values) {
    if (!own.contains(from.key) && from.key != ownerKey) rows.add(InheritedShareRow(from));
  }
  return rows;
}

/// Whether [role], picked on a row a folder gives, is lower than what the folder gives: only the folder can change that.
bool lowersInherited(ArtifactGrantRole role, InheritedEntry inherited) => _roleRank(role) < _roleRank(inherited.role);

/// Whether lowering general access from [current] to [next] changes nothing because a folder above already gives the
/// current access (rule 9).
bool generalAccessHeldByFolder(GeneralAccess current, GeneralAccess next, InheritedGeneralAccess? inherited) {
  if (current.inherited != null || inherited == null) return false;
  final lowers = narrowsAccess(current.tier, next.tier) ||
      (current.tier == next.tier &&
          current.tier != GeneralAccessTier.restricted &&
          _roleRank(next.role) < _roleRank(current.role));
  return lowers &&
      _accessRank(current.tier, current.role) <= _accessRank(inherited.access.tier, inherited.access.role);
}
