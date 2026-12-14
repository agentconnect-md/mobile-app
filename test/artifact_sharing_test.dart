import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifact_shares.dart';
import 'package:agentconnect/core/api/artifact_sharing.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_share_test.dart' show shareJson;
import 'artifacts_test.dart' show artifactJson, id;

// The sharing model as `getArtifact` sends it (agentconnect#4752) and the console's rules for it (#4756).

/// `getArtifact`'s sharing fields: [role] for the caller, the owner Dana, and the given list and general access.
Map<String, Object?> sharingFields({
  String role = 'owner',
  String tier = 'restricted',
  String tierRole = 'viewer',
  bool listed = false,
  bool? inherited,
  String? sourceFolderId,
  String? linkPath,
  String? displayName,
  bool editorsCanShare = false,
  bool conversation = false,
  List<Map<String, Object?>> entries = const [],
  bool share = true,
  bool transfer = true,
  bool delete = true,
}) =>
    {
      'role': role,
      'viewerIsOwner': role == 'owner',
      'sharing': {
        'owner': {'userId': 'u-1', 'displayName': 'Dana', 'email': 'dana@example.test', 'platform': null},
        'generalAccess': {
          'tier': tier, 'role': tierRole, 'listed': listed,
          'inherited': ?inherited, 'sourceFolderId': ?sourceFolderId, 'linkPath': ?linkPath,
        },
        'editorsCanShare': editorsCanShare,
        'conversation': conversation ? {'provider': 'slack', 'scopeId': 'scope-1', 'displayName': ?displayName} : null,
        'entries': entries,
      },
      'permissions': {
        'rename': role != 'viewer',
        'changeAudience': share,
        'sharePublic': share,
        'revokeShares': share,
        'share': share,
        'transferOwnership': transfer,
        'delete': delete,
        'moderateLinks': share,
      },
    };

Map<String, Object?> memberEntry(String userId, String name, {String role = 'viewer'}) => {
      'key': 'identity:user:$userId',
      'role': role,
      'principal': {
        'kind': 'identity',
        'identity': 'user:$userId',
        'person': {'userId': userId, 'displayName': name, 'email': '$userId@example.test', 'platform': null},
      },
    };

Map<String, Object?> sharedArtifactJson({Map<String, Object?> fields = const {}}) =>
    {...artifactJson(), ...sharingFields(), ...fields};

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 't';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api() : super('https://example.test/v1', _Tokens());
  final calls = <List<Object?>>[];
  Object? answer;

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    calls.add([method, path, query, body]);
    return answer;
  }
}

void main() {
  group('reads the sharing model', () {
    test("role, sharing and the new permissions", () {
      final a = Artifact.fromJson(sharedArtifactJson(fields: sharingFields(
        role: 'editor',
        tier: 'conversation',
        tierRole: 'editor',
        conversation: true,
        transfer: false,
        delete: false,
        entries: [
          memberEntry('u-2', 'Ben', role: 'editor'),
          {'key': 'identity:slack:T1:U9', 'role': 'viewer', 'principal': {'kind': 'identity', 'identity': 'slack:T1:U9', 'person': {'userId': null, 'displayName': null, 'email': null, 'platform': 'slack'}}},
          {'key': 'organization', 'role': 'viewer', 'principal': {'kind': 'organization'}},
          {'key': 'agent-editors:ag-1', 'role': 'editor', 'principal': {'kind': 'agentEditors', 'agentId': 'ag-1', 'agentName': null}},
          {'key': 'x', 'role': 'viewer', 'principal': {'kind': 'folder'}},
        ],
      )))!;
      expect(a.role, 'editor');
      final s = a.sharing!;
      expect(s.owner!.displayName, 'Dana');
      expect(s.generalAccess, const GeneralAccess(tier: GeneralAccessTier.conversation, role: ArtifactGrantRole.editor));
      expect(s.conversation!.principal.key, 'conversation:slack:scope-1');
      // A principal this build doesn't know is left out, not shown wrong.
      expect(s.entries.map((e) => e.key), ['identity:user:u-2', 'identity:slack:T1:U9', 'organization', 'agent-editors:ag-1']);
      final ben = s.entries.first.principal as IdentityPrincipal;
      expect((ben.userId, ben.person!.displayName, s.entries.first.role), ('u-2', 'Ben', ArtifactGrantRole.editor));
      expect((s.entries[1].principal as IdentityPrincipal).isMember, isFalse);
      expect((s.entries[3].principal as AgentEditorsPrincipal).agentName, isNull);
      expect(s.listedKeys, containsAll(['identity:user:u-1', 'identity:user:u-2', 'organization']));
      final p = a.permissions!;
      expect((p.share, p.transferOwnership, p.delete, p.moderateLinks), (true, false, false, true));
    });

    test('a CP before the sharing model sends neither, and the old rights still apply', () {
      final a = Artifact.fromJson({
        ...artifactJson(),
        'permissions': {'rename': true, 'changeAudience': true, 'sharePublic': true, 'revokeShares': true},
      })!;
      expect((a.role, a.sharing), (null, null));
      expect(a.permissions!.share, isNull);
      final r = ArtifactRights.of(a);
      expect((r.share, r.delete, r.manageLinks), (false, true, true));
    });

    test('only the owner deletes on the sharing model, whatever the link rights', () {
      final a = Artifact.fromJson(sharedArtifactJson(fields: sharingFields(role: 'editor', delete: false)))!;
      final r = ArtifactRights.of(a);
      expect((r.share, r.manageLinks, r.delete), (true, true, false));
    });

    test('a change keeps the sharing it does not carry', () {
      final full = Artifact.fromJson(sharedArtifactJson())!;
      final bare = Artifact.fromJson(artifactJson())!;
      expect(bare.keeping(full).sharing, same(full.sharing));
      expect(bare.keeping(full).role, 'owner');
    });
  });

  group("the console's rules", () {
    test('tiers: Anyone in the conversation only where there is one', () {
      final none = ArtifactSharing.fromJson(sharingFields()['sharing'])!;
      final chat = ArtifactSharing.fromJson(sharingFields(conversation: true)['sharing'])!;
      expect(none.tiers, [GeneralAccessTier.restricted, GeneralAccessTier.organization, GeneralAccessTier.link]);
      expect(chat.tiers, GeneralAccessTier.values);
    });

    test('effective access distinguishes an override from an older server and keeps metadata off writes', () {
      final legacy = ArtifactSharing.fromJson(sharingFields()['sharing'])!;
      expect(legacy.generalAccess.inherited, isNull);
      expect(ArtifactSharing.fromJson(sharingFields(inherited: false)['sharing'])!.generalAccess.inherited, isFalse);
      final sharing = ArtifactSharing.fromJson(sharingFields(
          tier: 'conversation', conversation: true, displayName: 'team', sourceFolderId: 'f', inherited: true)['sharing'])!;
      expect(sharing.conversation!.displayName, 'team');
      expect(sharing.generalAccess.sourceFolderId, 'f');
      expect(sharing.generalAccess.copyWith(role: ArtifactGrantRole.editor).toJson(),
          {'tier': 'conversation', 'role': 'editor', 'listed': true});
    });

    test('a general access write always sends listed: true, whatever the CP said', () {
      final a = Artifact.fromJson(sharedArtifactJson(fields: sharingFields(tier: 'organization', listed: false)))!;
      expect(a.sharing!.generalAccess, const GeneralAccess(tier: GeneralAccessTier.organization));
      expect(a.sharing!.generalAccess.toJson(), {'tier': 'organization', 'role': 'viewer', 'listed': true});
      expect(const GeneralAccess(tier: GeneralAccessTier.link, role: ArtifactGrantRole.editor).toJson(),
          {'tier': 'link', 'role': 'editor', 'listed': true});
    });

    test('a picked tier: viewer from Restricted, the role kept between wider tiers', () {
      const restricted = GeneralAccess(tier: GeneralAccessTier.restricted);
      const orgEditor = GeneralAccess(tier: GeneralAccessTier.organization, role: ArtifactGrantRole.editor);
      expect(nextGeneralAccess(restricted, GeneralAccessTier.organization),
          const GeneralAccess(tier: GeneralAccessTier.organization));
      expect(nextGeneralAccess(orgEditor, GeneralAccessTier.link),
          const GeneralAccess(tier: GeneralAccessTier.link, role: ArtifactGrantRole.editor));
      expect(nextGeneralAccess(const GeneralAccess(tier: GeneralAccessTier.link, role: ArtifactGrantRole.editor), GeneralAccessTier.organization),
          const GeneralAccess(tier: GeneralAccessTier.organization, role: ArtifactGrantRole.editor));
      expect(nextGeneralAccess(orgEditor, GeneralAccessTier.restricted), restricted);
    });

    test("a typed chat identity, as the CP's shape", () {
      expect(chatIdentityOf(' slack:T01:U9 '), 'slack:T01:U9');
      expect(chatIdentityOf('slack:U9'), isNull);
      expect(chatIdentityOf('user:abc:def'), isNull);
      expect(chatIdentityOf('Slack:T:U'), isNull);
      expect(chatIdentityOf('dana@example.test'), isNull);
    });

    test('ownership goes only to a member on the list', () {
      final entries = ArtifactSharing.fromJson(sharingFields(entries: [
        memberEntry('u-2', 'Ben'),
        {'key': 'organization', 'role': 'viewer', 'principal': {'kind': 'organization'}},
        {'key': 'identity:slack:T:U', 'role': 'viewer', 'principal': {'kind': 'identity', 'identity': 'slack:T:U', 'person': {}}},
      ])['sharing'])!.entries;
      expect(transferTargetOf(entries[0], {'u-2'}), 'u-2');
      expect(transferTargetOf(entries[0], {'u-3'}), isNull);
      expect(transferTargetOf(entries[0], null), 'u-2');
      expect(transferTargetOf(entries[1], {'u-2'}), isNull);
      expect(transferTargetOf(entries[2], {'u-2'}), isNull);
    });

    test('Copy link: the console address, or the public latest link under Anyone with the link', () {
      final console = Uri.parse('https://console.example.test/orgs/o/artifacts/$id');
      final origin = Uri.parse('https://console.example.test');
      final shares = [
        ArtifactShare.fromJson(shareJson('r2', kind: 'revision', revision: 2, audience: 'public'))!,
        ArtifactShare.fromJson(shareJson('lt', audience: 'public'))!,
      ];
      const link = GeneralAccess(tier: GeneralAccessTier.link);
      const org = GeneralAccess(tier: GeneralAccessTier.organization);
      expect(copyLinkAddress(org, null, console, origin, artifactId: id), console);
      expect(copyLinkAddress(link, null, console, origin, artifactId: id), isNull);
      expect(copyLinkAddress(link, shares, console, origin, artifactId: id).toString(), 'https://console.example.test/share/tok-lt');
      expect(copyLinkAddress(link, [shares.first], console, origin, artifactId: id), isNull);
    });

    test('inherited links must target this item on the trusted origin, even if a standalone link is live', () {
      final origin = Uri.parse('https://console.example.test:8443');
      Uri? copy(String? path, Uri? base) => copyLinkAddress(
          GeneralAccess(tier: GeneralAccessTier.link, inherited: true, linkPath: path),
          [ArtifactShare.fromJson(shareJson('lt', audience: 'public'))!], null, base, artifactId: id);
      const path = '/share/folders/T_ok-1?artifact=$id&extra=1';
      expect(copy(path, origin).toString(), '$origin$path');
      expect(copy(path, null), isNull);
      expect(copy(path, Uri.parse('http://console.example.test')), isNull);
      for (final bad in [null, '', '//evil.example$path', 'https://evil.example$path',
        '/share/tok?artifact=$id', '/share/folders/token', '/share/folders/token?artifact=other',
        '/share/folders/a%2Fb?artifact=$id', '$path#fragment', '$path&artifact=other']) {
        expect(copy(bad, origin), isNull);
      }
    });

    test('links apart: fixed-revision ones and an old members latest link, not the public latest', () {
      final shares = [
        ArtifactShare.fromJson(shareJson('lt', audience: 'public'))!,
        ArtifactShare.fromJson(shareJson('lo', audience: 'org', live: true))!,
        ArtifactShare.fromJson(shareJson('r2', kind: 'revision', revision: 2))!,
        ArtifactShare.fromJson(shareJson('r1', kind: 'revision', revision: 1, live: false))!,
        ArtifactShare.fromJson(shareJson('old', kind: 'revision', revision: 1, legacy: true))!,
      ];
      final apart = linksApart(shares);
      expect(apart.map((s) => s.id), ['lo', 'r2', 'old']);
    });
  });

  group('the sharing routes', () {
    test('send what the CP takes and read the answer', () async {
      final api = _Api()..answer = sharedArtifactJson();
      final a = await api.setArtifactAccess('o', id, IdentityPrincipal.member('u-2'), ArtifactGrantRole.editor);
      expect(a!.sharing, isNotNull);
      await api.removeArtifactAccess('o', id, 'identity:user:u-2');
      await api.setArtifactGeneralAccess('o', id, const GeneralAccess(tier: GeneralAccessTier.organization));
      await api.transferArtifactOwnership('o', id, 'u-2');
      await api.setArtifactAccess('o', id, const IdentityPrincipal('slack:T1:U9'), ArtifactGrantRole.viewer);
      final base = '/orgs/o/artifacts/$id';
      expect(api.calls, [
        ['PUT', '$base/access', null, {'principal': {'kind': 'identity', 'identity': 'user:u-2'}, 'role': 'editor'}],
        ['DELETE', '$base/access', {'key': 'identity:user:u-2'}, null],
        ['PUT', '$base/general-access', null, {'tier': 'organization', 'role': 'viewer', 'listed': true}],
        ['POST', '$base/transfer', null, {'userId': 'u-2'}],
        ['PUT', '$base/access', null, {'principal': {'kind': 'identity', 'identity': 'slack:T1:U9'}, 'role': 'viewer'}],
      ]);
    });

    test('204: the caller can no longer view it', () async {
      final api = _Api()..answer = null;
      expect(await api.setArtifactGeneralAccess('o', id, const GeneralAccess(tier: GeneralAccessTier.restricted)), isNull);
      expect(await api.removeArtifactAccess('o', id, 'identity:user:me'), isNull);
    });

    test('an answer that is not an artifact is a bad response', () async {
      final api = _Api()..answer = {'nope': true};
      expect(() => api.transferArtifactOwnership('o', id, 'u-2'), throwsA(isA<BadResponseException>()));
    });
  });
}
