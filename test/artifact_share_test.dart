import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifact_shares.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/share_open.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/share_links.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifacts_test.dart' show artifactJson, env, id, revisionJson;

Map<String, Object?> shareJson(
  String shareId, {
  String kind = 'latest',
  int? revision,
  String audience = 'org',
  bool live = true,
  bool legacy = false,
  String? enabledBy = 'u-1',
  bool address = true,
}) =>
    {
      'id': shareId,
      'artifactId': id,
      'kind': kind,
      'revision': revision,
      'audience': audience,
      'live': live,
      'legacy': legacy,
      'displayTail': '…k3F9aQ',
      'enabledBy': {'userId': enabledBy, 'displayName': 'Dana', 'email': null, 'platform': null},
      'createdBy': {'userId': 'u-1', 'displayName': 'Dana', 'email': null, 'platform': null},
      'createdAt': '2026-12-01T09:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
      'revokedAt': live ? null : '2026-12-02T10:00:00.000Z',
      'token': address && !legacy ? 'tok-$shareId' : null,
      'linkPath': address && !legacy ? '/share/tok-$shareId' : null,
      'link': address && !legacy ? 'https://console.example.test/share/tok-$shareId' : null,
    };

Map<String, Object?> sharedJson({String kind = 'latest', String audience = 'public', int number = 3}) => {
      'artifactId': id,
      'title': 'Q4 sales dashboard',
      'kind': kind,
      'audience': audience,
      'organization': {'name': 'Example Org'},
      'sharedAt': '2026-12-01T09:00:00.000Z',
      'revision': {
        'number': number,
        'entry': 'index.md',
        'entryMediaType': 'text/markdown',
        'fileCount': 1,
        'totalBytes': 12,
        'createdAt': '2026-12-01T10:00:00.000Z',
        'manifest': {
          'entry': 'index.md',
          'files': [
            {'path': 'index.md', 'sha256': 'x', 'bytes': 12, 'mediaType': 'text/markdown'},
          ],
        },
      },
    };

class _Tokens implements TokenProvider {
  _Tokens(this.token);
  final String token;
  @override
  Future<String> accessToken() async => token;
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

/// A CP on a local port: the artifact share routes and the share-link reads, which admit `public` links without
/// credentials and `org` links for the bearer [member] only.
class _Server {
  late HttpServer server;
  final requests = <({String method, String path, String? auth, Object? body})>[];
  String audience = 'org';
  String member = 'member-token';
  int? readStatus;
  String? readCode;

  /// How the next POSTs to the shares route fail before one gets through: a status, or `drop` to close the
  /// connection before any answer.
  final postFailures = <Object>[];

  /// False: the link was on already (the lost request turned it on, or someone else did).
  bool postTurnedOn = true;

  String get base => 'http://127.0.0.1:${server.port}/v1';
  ApiClient client([String token = 'member-token']) => ApiClient(base, _Tokens(token));

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final raw = await utf8.decodeStream(req);
      final body = raw.isEmpty ? null : jsonDecode(raw);
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      final path = req.uri.path;
      requests.add((method: req.method, path: path, auth: auth, body: body));
      final res = req.response;
      Future<void> json(Object? out, [int status = 200]) async {
        res.statusCode = status;
        res.headers.contentType = ContentType.json;
        if (out != null) res.write(jsonEncode(out));
        await res.close();
      }

      final shares = '/v1/orgs/o/artifacts/$id/shares';
      if (path == shares && req.method == 'GET') {
        return json({
          'shares': [shareJson('s-1'), shareJson('s-2', kind: 'revision', revision: 2, audience: 'public')],
        });
      }
      if (path == shares && req.method == 'POST' && postFailures.isNotEmpty) {
        final f = postFailures.removeAt(0);
        if (f == 'drop') return (await res.detachSocket(writeHeaders: false)).destroy();
        return json({'statusCode': f, 'message': 'upstream connect error or disconnect/reset before headers'}, f as int);
      }
      if (path == shares && req.method == 'POST') {
        final m = body as Map;
        if (postTurnedOn == false) {
          return json({...shareJson('s-new', audience: m['audience'] as String), 'turnedOn': false});
        }
        final rev = m['revision'] as int?;
        return json({
          ...shareJson('s-new', kind: rev == null ? 'latest' : 'revision', revision: rev, audience: m['audience'] as String),
          'turnedOn': true,
        }, 201);
      }
      if (path == '$shares/s-1' && req.method == 'PATCH') {
        return json(shareJson('s-1', audience: (body as Map)['audience'] as String));
      }
      if (path == '$shares/s-1/reset' && req.method == 'POST') return json(shareJson('s-1'));
      if (path == '$shares/s-legacy/reset') {
        return json({'statusCode': 409, 'code': 'ARTIFACT_SHARE_LEGACY', 'message': 'no'}, 409);
      }
      if (path == '$shares/s-1' && req.method == 'DELETE') {
        res.statusCode = 204;
        await res.close();
        return;
      }
      if (path == '/v1/artifact-shares/read' || path == '/v1/artifact-shares/file') {
        if (readStatus != null) {
          return json({'statusCode': readStatus, 'code': ?readCode, 'message': 'no'}, readStatus!);
        }
        if (audience == 'org') {
          if (auth == null) return json({'statusCode': 401, 'message': 'sign in to open this link'}, 401);
          if (auth != 'Bearer $member') {
            return json({'statusCode': 404, 'code': 'ARTIFACT_SHARE_MEMBERS_ONLY', 'message': 'members only'}, 404);
          }
        }
        if (path.endsWith('/read')) return json(sharedJson(audience: audience));
        return json({
          'path': (body as Map)['path'],
          'sha256': 'x',
          'bytes': 12,
          'mediaType': 'text/markdown',
          'url': 'https://bucket.example.test/index.md?sig=1',
          'expiresAt': DateTime.now().toUtc().add(const Duration(minutes: 30)).toIso8601String(),
        });
      }
      return json({'statusCode': 404, 'message': 'not found'}, 404);
    });
  }
}

void main() {
  group('share models', () {
    test('a link reads its kind, audience, address and who turned it on', () {
      final s = ArtifactShare.fromJson(shareJson('s-1', kind: 'revision', revision: 2, audience: 'public'))!;
      expect(s.kind, 'revision');
      expect(s.revision, 2);
      expect(s.isPublic, isTrue);
      expect(s.live, isTrue);
      expect(s.enabledBy.userId, 'u-1');
      final origin = Uri.parse('https://console.example.test');
      expect(shareAddress(s, origin), isNull, reason: 'fixed links are only revocable');
      expect(shareAddress(ArtifactShare.fromJson(shareJson('s-1'))!, null), isNull);
      final absolute = ArtifactShare.fromJson({...shareJson('s-1'), 'linkPath': null})!;
      expect(shareAddress(absolute, origin).toString(), 'https://console.example.test/share/tok-s-1');
      expect(shareAddress(absolute, Uri.parse('https://other.example.test')), isNull);
      expect(shareAddress(absolute, Uri.parse('https://console.example.test:8443')), isNull);
      for (final path in ['//evil.example/share/x', '/share/../outside', '/share/a%2Fb']) {
        expect(shareAddress(ArtifactShare.fromJson({...shareJson('s-1'), 'linkPath': path})!, origin), isNull);
      }
      // Without the CP's absolute link, the path on the console origin.
      final pathOnly = ArtifactShare.fromJson({...shareJson('s-1'), 'link': null})!;
      expect(shareAddress(pathOnly, Uri.parse('https://console.example.test')).toString(),
          'https://console.example.test/share/tok-s-1');
      // A legacy link, or one the caller can't view, has no address.
      expect(shareAddress(ArtifactShare.fromJson(shareJson('s-9', legacy: true))!, Uri.parse('https://c.example.test')),
          isNull);
      expect(ArtifactShare.fromJson({...shareJson('x'), 'kind': 'other'}), isNull);
      expect(ArtifactShare.fromJson({...shareJson('x'), 'audience': 'everyone'}), isNull);
    });

    test('groups the target link, the other open links and the older ones', () {
      final shares = [
        ArtifactShare.fromJson(shareJson('latest'))!,
        ArtifactShare.fromJson(shareJson('r2', kind: 'revision', revision: 2))!,
        ArtifactShare.fromJson(shareJson('r1-off', kind: 'revision', revision: 1, live: false))!,
        ArtifactShare.fromJson(shareJson('old', kind: 'revision', revision: 1, legacy: true))!,
      ];
      final latest = groupShares(shares);
      expect(latest.target?.id, 'latest');
      expect(latest.others.map((s) => s.id), ['r2']);
      expect(latest.legacy.map((s) => s.id), ['old']);
      expect(groupShares(shares.skip(1).toList()).target, isNull);
    });

    test('a link turned off stays listed as off; an off legacy link leaves the list', () {
      final a = ArtifactShare.fromJson(shareJson('a'))!;
      final old = ArtifactShare.fromJson(shareJson('old', legacy: true))!;
      final at = DateTime.utc(2026, 12, 4);
      final off = turnedOffShare([a, old], a, at);
      expect(off.first.live, isFalse);
      expect(off.first.revokedAt, at);
      expect(turnedOffShare([a, old], old, at).map((s) => s.id), ['a']);
      final changed = upsertShare([a, old], a.copyWith(audience: 'public'));
      expect(changed.first.audience, 'public');
      expect(upsertShare([a], old).map((s) => s.id), ['old', 'a']);
    });

    test('a share token is what the CP could have minted', () {
      expect(shareTokenOf('abc_DEF-123'), 'abc_DEF-123');
      expect(shareTokenOf('a%2Fb'), isNull);
      expect(shareTokenOf(''), isNull);
      expect(shareTokenOf('a' * 257), isNull);
    });

    test('what a share link shows: the artifact, one revision and the source organization', () {
      final a = SharedArtifact.fromJson(sharedJson())!;
      expect(a.title, 'Q4 sales dashboard');
      expect(a.organization, 'Example Org');
      expect(a.isLatest, isTrue);
      expect(a.revision.summary.number, 3);
      expect(a.revision.entryFile?.path, 'index.md');
      expect(a.revision.manifest?['entry'], 'index.md');
      expect(SharedArtifact.fromJson({...sharedJson(), 'artifactId': 'nope'}), isNull);
    });

    test('a failed share read says why', () {
      expect(shareProblemOf(ApiException(410, 'ARTIFACT_SHARE_REVOKED')), ShareProblem.revoked);
      expect(shareProblemOf(ApiException(404, 'ARTIFACT_SHARE_MEMBERS_ONLY')), ShareProblem.membersOnly);
      expect(shareProblemOf(ApiException(404, 'ARTIFACT_SHARE_NOT_FOUND')), ShareProblem.notFound);
      expect(shareProblemOf(ApiException(409, 'ARTIFACTS_NOT_ENABLED')), ShareProblem.notEnabled);
      expect(shareProblemOf(ApiException(401)), ShareProblem.signIn);
      expect(shareProblemOf(ApiException(500)), ShareProblem.failed);
      expect(shareProblemOf(StateError('x')), ShareProblem.failed);
    });
  });

  group('rights', () {
    Artifact artifact({bool owner = false, String visibility = 'org', Map<String, Object?>? permissions}) =>
        Artifact.fromJson({
          ...artifactJson(),
          'viewerIsOwner': owner,
          'audience': {'visibility': visibility},
          'permissions': ?permissions,
        })!;

    test("the CP's permissions decide when it sends them", () {
      final r = ArtifactRights.of(
        artifact(owner: true, permissions: {'rename': true, 'changeAudience': false, 'sharePublic': false, 'revokeShares': true}),
        role: 'owner',
      );
      expect(r.rename, isTrue);
      expect(r.changeAudience, isFalse);
      expect(r.sharePublic, isFalse);
      expect(r.manageLinks, isTrue);
    });

    test('without them: the owner or an organization owner, as the console derives them', () {
      final member = ArtifactRights.of(artifact(), role: 'member', userId: 'u-2');
      expect([member.rename, member.changeAudience, member.sharePublic, member.manageLinks], everyElement(isFalse));
      final owner = ArtifactRights.of(artifact(owner: true), role: 'member');
      expect([owner.rename, owner.changeAudience, owner.sharePublic, owner.manageLinks], everyElement(isTrue));
      final orgOwner = ArtifactRights.of(artifact(), role: 'owner');
      expect(orgOwner.sharePublic, isTrue);
      // An audience copied from an external or editors session can't change.
      expect(ArtifactRights.of(artifact(owner: true, visibility: 'external')).changeAudience, isFalse);
      expect(ArtifactRights.of(artifact(owner: true, visibility: 'external')).rename, isTrue);
    });

    test('the member who last turned a link on may turn it off; a legacy link has no reset', () {
      final member = ArtifactRights.of(artifact(), role: 'member', userId: 'u-1');
      expect(member.canTurnOff(ArtifactShare.fromJson(shareJson('a', enabledBy: 'u-1'))!), isTrue);
      expect(member.canTurnOff(ArtifactShare.fromJson(shareJson('a', enabledBy: 'u-9'))!), isFalse);
      expect(member.canReset(ArtifactShare.fromJson(shareJson('a'))!), isFalse);
      final owner = ArtifactRights.of(artifact(owner: true));
      expect(owner.canReset(ArtifactShare.fromJson(shareJson('a'))!), isTrue);
      expect(owner.canReset(ArtifactShare.fromJson(shareJson('a', legacy: true))!), isFalse);
      expect(owner.canTurnOff(ArtifactShare.fromJson(shareJson('a', enabledBy: null))!), isTrue);
    });
  });

  group('share links', () {
    test('parses /share/<token> on the consoles the app knows', () {
      final l = parseShareLink('https://console.example.test/share/abc_DEF-1', env)!;
      expect(l.token, 'abc_DEF-1');
      expect(l.origin.toString(), 'https://console.example.test');
      expect(parseShareLink('https://other.example.test/share/abc', env), isNull);
      expect(parseShareLink('https://other.example.test/share/abc', env, hosts: ['other.example.test'])?.token, 'abc');
      expect(parseShareLink('https://console.example.test/share/', env), isNull);
      expect(parseShareLink('https://console.example.test/share/a/b', env), isNull);
      expect(parseShareLink('https://console.example.test/acme/share/abc', env), isNull);
      expect(parseShareLink('http://console.example.test/share/abc', env), isNull);
      expect(parseShareLink('https://console.example.test/share/a%2Fb', env), isNull);
      // Neither a session nor an artifact link.
      expect(parseConsoleLink('https://console.example.test/share/abc', env), isNull);
      expect(parseArtifactLink('https://console.example.test/share/abc', env), isNull);
      expect(parseShareLink('https://console.example.test/acme/artifacts/$id', env), isNull);
    });
  });

  group('share API', () {
    late _Server s;
    setUp(() async {
      s = _Server();
      await s.start();
    });
    tearDown(() => s.server.close(force: true));

    test('lists, turns on, switches, resets and turns off links', () async {
      final c = s.client();
      final list = await c.artifactShares('o', id);
      expect(list.map((x) => x.id), ['s-1', 's-2']);
      expect(list[1].revision, 2);

      final latest = await c.createArtifactShare('o', id, audience: 'org');
      expect(latest.turnedOn, isTrue);
      expect(latest.share.kind, 'latest');
      expect(s.requests.last.body, {'audience': 'org'});
      final public = await c.createArtifactShare('o', id, audience: 'public');
      expect(public.share.kind, 'latest');
      expect(s.requests.last.body, {'audience': 'public'});

      expect((await c.updateArtifactShare('o', id, 's-1', 'public')).audience, 'public');
      expect(s.requests.last.method, 'PATCH');
      expect(s.requests.last.body, {'audience': 'public'});
      await c.resetArtifactShare('o', id, 's-1');
      expect(s.requests.last.path, '/v1/orgs/o/artifacts/$id/shares/s-1/reset');
      await expectLater(c.resetArtifactShare('o', id, 's-legacy'),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', artifactShareLegacy)));
      await c.revokeArtifactShare('o', id, 's-1');
      expect(s.requests.last.method, 'DELETE');
      expect(s.requests.every((r) => r.auth == 'Bearer member-token'), isTrue);
    });

    test('turning a link on is sent once more after a dropped connection or a gateway error', () async {
      final c = s.client();
      for (final failure in <Object>['drop', 502, 503, 504]) {
        s.requests.clear();
        s.postFailures.add(failure);
        final created = await c.createArtifactShare('o', id, audience: 'public');
        expect(created.share.audience, 'public', reason: '$failure');
        expect(s.requests.where((r) => r.method == 'POST'), hasLength(2), reason: '$failure');
      }
      // The lost request found the link off and turned it on: the resent one finds it on with that audience.
      s.postFailures.add(503);
      s.postTurnedOn = false;
      expect((await c.createArtifactShare('o', id, audience: 'public')).turnedOn, isTrue);
      expect((await c.createArtifactShare('o', id, audience: 'public')).turnedOn, isFalse, reason: 'nothing was lost');
    });

    test('only once, and never for a refusal', () async {
      final c = s.client();
      s.postFailures.addAll([503, 503]);
      await expectLater(c.createArtifactShare('o', id, audience: 'org'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)));
      s.requests.clear();
      s.postFailures.add(500);
      await expectLater(c.createArtifactShare('o', id, audience: 'org'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 500)));
      expect(s.requests, hasLength(1));
      s.postFailures.addAll(['drop', 'drop']);
      await expectLater(c.createArtifactShare('o', id, audience: 'org'), throwsA(isA<NetworkException>()));
    });

    test('a public link is read without credentials; the token travels in the body', () async {
      s.audience = 'public';
      final anon = ApiClient.anonymous(s.base);
      final a = await anon.readSharedArtifact('tok');
      expect(a.audience, 'public');
      expect(s.requests.last.auth, isNull);
      expect(s.requests.last.body, {'token': 'tok'});
      expect(s.requests.last.path, '/v1/artifact-shares/read');
      final f = await anon.sharedArtifactFileUrl('tok', 'index.md', revision: 3);
      expect(f.url.host, 'bucket.example.test');
      expect(s.requests.last.body, {'token': 'tok', 'path': 'index.md', 'revision': 3});
      expect(s.requests.last.auth, isNull);
    });

    test('an org link: no credentials is 401, another organization is members-only', () async {
      await expectLater(ApiClient.anonymous(s.base).readSharedArtifact('tok'),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
      await expectLater(s.client('other').readSharedArtifact('tok'),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', artifactShareMembersOnly)));
      expect((await s.client().readSharedArtifact('tok')).audience, 'org');
    });
  });

  group('ShareOpener', () {
    late _Server s;
    setUp(() async {
      ShareOpener.debugReset();
      s = _Server();
      await s.start();
    });
    tearDown(() => s.server.close(force: true));

    ShareOpener opener(List<String> tokens) => ShareOpener(
          anonymous: ApiClient.anonymous(s.base),
          accounts: [for (final t in tokens) ShareReader(s.client(t), accountId: 'acct-$t')],
        );

    test('a public link opens with no credentials, even with accounts signed in', () async {
      s.audience = 'public';
      final r = await opener(['other', 'member-token']).open('tok');
      expect(r.artifact?.audience, 'public');
      expect(r.reader?.accountId, isNull);
      expect(s.requests.map((q) => q.auth), [null]);
    });

    test('an org link tries each account in turn, moving on at members-only', () async {
      final r = await opener(['other', 'member-token']).open('tok');
      expect(r.artifact, isNotNull);
      expect(r.reader?.accountId, 'acct-member-token');
      expect(s.requests.map((q) => q.auth), [null, 'Bearer other', 'Bearer member-token']);
    });

    test('the account that worked is tried first next time, for the process', () async {
      await opener(['other', 'member-token']).open('tok');
      s.requests.clear();
      final r = await opener(['other', 'member-token']).open('tok');
      expect(r.reader?.accountId, 'acct-member-token');
      expect(s.requests.map((q) => q.auth), ['Bearer member-token']);
    });

    test('no account of that organization: members only; no account on that server: sign in', () async {
      expect((await opener(['other', 'third']).open('tok')).problem, ShareProblem.membersOnly);
      expect((await opener([]).open('tok')).problem, ShareProblem.signIn);
    });

    test('a link turned off answers alike for everyone, with no account tried', () async {
      s
        ..readStatus = 410
        ..readCode = 'ARTIFACT_SHARE_REVOKED';
      final r = await opener(['member-token']).open('tok');
      expect(r.problem, ShareProblem.revoked);
      expect(s.requests, hasLength(1));
    });
  });

  test('the revision summaries a share link sends need no producer', () {
    final r = ArtifactRevision.fromJson({...revisionJson(2), 'producedBy': null, 'manifest': {'entry': 'index.md', 'files': []}});
    expect(r?.summary.agentName, isNull);
  });
}
