import 'package:agentconnect/core/api/artifact_folders.dart';
import 'package:agentconnect/core/api/artifact_sharing.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_sharing_test.dart' show memberEntry, sharedArtifactJson;

// What the folders above an artifact give it (agentconnect `artifacts.md` §6.1 rule 9, §6.4; #4772), ported with the
// console's cases from `lib/artifact-share.test.ts` ("what folders above give an item").

/// `getArtifactFolder`'s body: [ownerId] (null: organization owners manage it), its list and general access, and the
/// folders above it, top first.
Map<String, Object?> folderJson(
  String id,
  String name, {
  String? ownerId,
  String? ownerName,
  List<Map<String, Object?>> entries = const [],
  String tier = 'restricted',
  String tierRole = 'viewer',
  bool conversation = false,
  List<(String, String)> path = const [],
}) =>
    {
      'id': id,
      'name': name,
      'path': [for (final (pid, pname) in path) {'id': pid, 'name': pname}],
      'owner': ownerId == null ? null : {'userId': ownerId, 'displayName': ownerName, 'email': null, 'platform': null},
      'viewerIsOwner': false,
      'role': 'viewer',
      'sharing': {
        'owner': ownerId == null ? null : {'userId': ownerId, 'displayName': ownerName, 'email': null, 'platform': null},
        'generalAccess': {'tier': tier, 'role': tierRole, 'listed': tier == 'organization'},
        'editorsCanShare': false,
        'conversation': conversation ? {'provider': 'slack', 'scopeId': 'scope-f'} : null,
        'entries': entries,
      },
      'createdAt': '2026-12-01T00:00:00Z',
      'updatedAt': '2026-12-01T00:00:00Z',
      'permissions': {
        'addTo': false, 'rename': false, 'share': false, 'move': false,
        'transferOwnership': false, 'setEditorsCanShare': false, 'delete': false,
      },
    };

ArtifactAccessEntry _entry(String userId, String name, ArtifactGrantRole role) =>
    ArtifactAccessEntry.fromJson(memberEntry(userId, name, role: role.name))!;

void main() {
  final near = ArtifactFolder.fromJson(
      folderJson('near', 'Launch', ownerId: 'u-dan', ownerName: 'Dan', entries: [memberEntry('u-ben', 'Ben')], path: [('far', 'Team')]))!;
  final far = ArtifactFolder.fromJson(folderJson('far', 'Team',
      entries: [memberEntry('u-ben', 'Ben', role: 'editor'), memberEntry('u-cleo', 'Cleo')], tier: 'organization'))!;

  group('reading', () {
    test('an artifact names its folder; outside one, or from a CP before folders, it has none', () {
      expect(Artifact.fromJson(sharedArtifactJson(fields: {'folder': {'id': 'f1', 'name': 'Launch'}}))!.folder,
          const ArtifactFolderRef(id: 'f1', name: 'Launch'));
      expect(Artifact.fromJson(sharedArtifactJson(fields: {'folder': null}))!.folder, isNull);
      expect(Artifact.fromJson(sharedArtifactJson())!.folder, isNull);
    });

    test("a sharing write's answer replaces the folder; one without sharing keeps it", () {
      final inFolder = Artifact.fromJson(sharedArtifactJson(fields: {'folder': {'id': 'f1', 'name': 'Launch'}}))!;
      expect(Artifact.fromJson(sharedArtifactJson())!.keeping(inFolder).folder, isNull);
      final bare = Artifact.fromJson({...sharedArtifactJson()}..remove('sharing'))!;
      expect(bare.keeping(inFolder).folder?.id, 'f1');
    });

    test("a folder's sharing and the folders above it", () {
      expect(near.name, 'Launch');
      expect(near.path.map((f) => f.id), ['far']);
      expect(near.sharing.owner?.userId, 'u-dan');
      expect(far.sharing.generalAccess, const GeneralAccess(tier: GeneralAccessTier.organization));
      expect(ArtifactFolder.fromJson({'id': 'x'}), isNull, reason: 'no sharing');
    });
  });

  group('what folders above give an item (rule 9)', () {
    test("keeps each principal's highest role, the folder owner as an editor, and the widest general access", () {
      final inherited = inheritedFrom([near, far]);
      expect([for (final e in inherited.entries.values) (e.key, e.role, e.folder.name)], [
        ('identity:user:u-dan', ArtifactGrantRole.editor, 'Launch'),
        ('identity:user:u-ben', ArtifactGrantRole.editor, 'Team'),
        ('identity:user:u-cleo', ArtifactGrantRole.viewer, 'Team'),
      ]);
      final g = inherited.generalAccess!;
      expect(g.access, const GeneralAccess(tier: GeneralAccessTier.organization));
      expect(g.folder.name, 'Team');
    });

    test('effective access keeps named roles and folder owners without adding an ancestor tier', () {
      final inherited = inheritedFrom([near, far], legacyGeneralAccess: false);
      expect(inherited.generalAccess, isNull);
      expect(inherited.entries['identity:user:u-dan']!.role, ArtifactGrantRole.editor);
      expect(inherited.entries['identity:user:u-ben']!.folder.name, 'Team');
      const restricted = GeneralAccess(tier: GeneralAccessTier.restricted);
      for (final flag in [true, false]) {
        final org = GeneralAccess(tier: GeneralAccessTier.organization, inherited: flag);
        expect(generalAccessHeldByFolder(org, restricted, inheritedFrom([far]).generalAccess), isFalse);
      }
    });

    test('between equal roles the nearest folder is named; nothing is inherited from no folder', () {
      final inherited = inheritedFrom([
        ArtifactFolder.fromJson(folderJson('a', 'A', entries: [memberEntry('u-ben', 'Ben')]))!,
        ArtifactFolder.fromJson(folderJson('b', 'B', entries: [memberEntry('u-ben', 'Ben')]))!,
      ]);
      expect(inherited.entries['identity:user:u-ben']!.folder.name, 'A');
      expect(inherited.generalAccess, isNull);
      expect(inheritedFrom(const []).entries, isEmpty);
    });

    test("merges an own entry a folder matches into the folder's row, and adds what only folders give", () {
      final inherited = inheritedFrom([near, far]);
      final own = [_entry('u-ben', 'Ben', ArtifactGrantRole.viewer), _entry('u-cleo', 'Cleo', ArtifactGrantRole.editor)];
      final rows = shareRows(own, inherited, 'identity:user:u-dan');
      expect([
        for (final r in rows)
          switch (r) {
            OwnShareRow(:final entry) => ('own', entry.key),
            InheritedShareRow(:final inherited) => ('inherited', inherited.key),
          },
      ], [
        ('inherited', 'identity:user:u-ben'),
        ('own', 'identity:user:u-cleo'),
      ]);
      expect((rows.first as InheritedShareRow).own?.key, 'identity:user:u-ben');
      // The item's owner is not listed again for owning a folder above.
      expect([for (final r in shareRows(const [], inherited, null)) (r as InheritedShareRow).inherited.key], [
        'identity:user:u-dan',
        'identity:user:u-ben',
        'identity:user:u-cleo',
      ]);
    });

    test('says a lower role or general access only changes on the folder', () {
      final editor = inheritedFrom([far]).entries['identity:user:u-ben']!;
      final viewer = inheritedFrom([far]).entries['identity:user:u-cleo']!;
      expect(lowersInherited(ArtifactGrantRole.viewer, editor), isTrue);
      expect(lowersInherited(ArtifactGrantRole.editor, viewer), isFalse);
      final from = inheritedFrom([far]).generalAccess;
      const org = GeneralAccess(tier: GeneralAccessTier.organization);
      const restricted = GeneralAccess(tier: GeneralAccessTier.restricted);
      expect(generalAccessHeldByFolder(org, restricted, from), isTrue);
      // An item that gives more than the folder can come down to it.
      expect(generalAccessHeldByFolder(const GeneralAccess(tier: GeneralAccessTier.link), restricted, from), isFalse);
      expect(generalAccessHeldByFolder(restricted, org, from), isFalse);
      expect(generalAccessHeldByFolder(org, restricted, null), isFalse);
      // A lower role on the same tier is held too, unless the item's role is above the folder's.
      const orgEditor = GeneralAccess(tier: GeneralAccessTier.organization, role: ArtifactGrantRole.editor);
      expect(generalAccessHeldByFolder(orgEditor, org, from), isFalse);
      final editorFrom = inheritedFrom([ArtifactFolder.fromJson(folderJson('e', 'E', tier: 'organization', tierRole: 'editor'))!]).generalAccess;
      expect(generalAccessHeldByFolder(orgEditor, org, editorFrom), isTrue);
    });
  });
}
