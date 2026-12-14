import 'dart:convert';

import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/auth/native.dart';
import 'package:agentconnect/core/share_links.dart';
import 'package:flutter_test/flutter_test.dart';

const id = '0b6d1d55-5f43-4c8e-9a51-2f0a8f5b1c3d';

/// The protocol's `formatArtifactMarker`: the title as a JSON string.
String marker(String artifactId, int revision, String title) => '[artifact: $artifactId r$revision ${jsonEncode(title)}]';

const env = AppEnv(
  name: 'Test',
  apiBase: 'https://api.example.test/v1',
  callbackHost: 'console.example.test',
  callbackPath: '/mobile/oauth/callback',
  urlScheme: 'agentconnect-test',
);

Map<String, Object?> revisionJson(int n, {String entry = 'index.md', String type = 'text/markdown', int bytes = 2048}) => {
      'number': n,
      'entry': entry,
      'entryMediaType': type,
      'fileCount': 1,
      'totalBytes': bytes,
      'producedBy': {'agentId': 'a-1', 'name': 'writer'},
      'producedInSessionId': 's-1',
      'createdAt': '2026-12-01T10:00:00.000Z',
    };

Map<String, Object?> artifactJson({int latest = 3, List<int> kept = const [3, 2, 1]}) => {
      'id': id,
      'title': 'Q4 sales dashboard',
      'audience': {'visibility': 'org', 'externalProvider': null, 'editorsAgentId': null},
      'owner': {'userId': 'u-1', 'displayName': 'Dana', 'email': null, 'platform': null},
      'viewerIsOwner': false,
      'originSessionId': 's-1',
      'latestRevision': latest,
      'forkedFrom': null,
      'createdAt': '2026-12-01T09:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
      'edit': {
        'action': 'edit',
        'reason': null,
        'agentId': 'a-1',
        'session': {'id': 's-1', 'conversationId': 'c-1'},
      },
      'revisions': [for (final n in kept) revisionJson(n)],
    };

void main() {
  group('parseArtifactMarker', () {
    // The console's cases (web `lib/artifact.test.ts`), with the protocol's answers.
    final m = marker(id, 3, 'Q3 "report" [draft]\nfinal');

    test('reads the marker on the last line, the title as a JSON string', () {
      final r = parseArtifactMarker('Here it is.\n$m')!;
      expect(r.caption, 'Here it is.');
      expect(r.artifact, const ArtifactMarker(artifactId: id, revision: 3, title: 'Q3 "report" [draft]\nfinal'));
      final alone = parseArtifactMarker(m)!;
      expect(alone.caption, '');
      expect(alone.artifact.revision, 3);
    });

    test('refuses what the protocol refuses', () {
      for (final text in [
        '$m\nmore',
        '[artifact: $id r0 "x"]',
        '[artifact: ${id.toUpperCase()} r1 "x"]',
        '[artifact: $id r1 "unterminated]',
        '[artifact: $id r1 "bad \\q escape"]',
        'caption [artifact: $id r1 "inline"]',
        'no marker at all',
        '[artifact: 0b6d1d55-5f43-4c8e-9a51-2f0a8f5b1c3 r1 "short id"]',
        '[artifact: $id r1234567890 "too many digits"]',
      ]) {
        expect(parseArtifactMarker(text), isNull, reason: text);
      }
    });

    test('keeps escapes and unicode in the title', () {
      final r = parseArtifactMarker('Done.\n${marker(id, 12, 'Ünïcode \\ back\tslash')}')!;
      expect(r.artifact.title, 'Ünïcode \\ back\tslash');
      expect(r.artifact.revision, 12);
      expect(parseArtifactMarker('[artifact: $id r1 "\\u00e9t\\u00e9"]')!.artifact.title, 'été');
    });
  });

  test('artifactKind picks how an entry opens, as the console does', () {
    expect(artifactKind('text/html', 'index.html'), ArtifactKind.page);
    expect(artifactKind('text/markdown', 'README'), ArtifactKind.document);
    expect(artifactKind('text/plain', 'notes.md'), ArtifactKind.document);
    expect(artifactKind('image/svg+xml', 'chart.svg'), ArtifactKind.image);
    expect(artifactKind('application/pdf', 'report.pdf'), ArtifactKind.pdf);
    expect(artifactKind('application/json', 'data.json'), ArtifactKind.code);
    expect(artifactKind('text/x-python', 'job.py'), ArtifactKind.code);
    expect(artifactKind('application/vnd.api+json', 'x'), ArtifactKind.code);
    expect(artifactKind('application/vnd.ms-powerpoint', 'deck.ppt'), ArtifactKind.other);
    const docx = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    expect(artifactKind(docx, 'report'), ArtifactKind.document);
    expect(artifactKind('application/octet-stream', 'Report.DOCX'), ArtifactKind.document);
    expect(artifactKind('application/zip', 'deck.pptx'), ArtifactKind.slides);
    expect(artifactKind('text/csv; charset=utf-8', 'data'), ArtifactKind.spreadsheet);
    expect(artifactKind('application/octet-stream', 'book.ods'), ArtifactKind.spreadsheet);
    expect(artifactKind('text/plain', 'data.csv'), ArtifactKind.code);
    expect(artifactKind('text/html', 'page.docx'), ArtifactKind.page);
    expect(officeFormat('$docx; charset=binary', 'report'), OfficeFormat.docx);
    expect(officeFormat('application/msword', 'report.doc'), isNull);
  });

  test('artifactRender splits the kinds by what draws natively', () {
    expect(artifactRender('text/markdown', 'a.md'), ArtifactRender.markdown);
    expect(artifactRender('image/svg+xml', 'a.svg'), ArtifactRender.svg);
    expect(artifactRender('image/png', 'a.png'), ArtifactRender.image);
    expect(artifactRender('text/csv', 'a.csv'), ArtifactRender.csv);
    expect(artifactRender('application/json', 'a.json'), ArtifactRender.text);
    expect(artifactRender('application/pdf', 'a.pdf'), ArtifactRender.pdf);
    expect(artifactRender('text/html', 'index.html'), ArtifactRender.web);
    expect(artifactRender('application/octet-stream', 'Report.DOCX'), ArtifactRender.docx);
    expect(artifactRender('application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'report'), ArtifactRender.docx);
    expect(artifactRender('application/pdf', 'report.docx'), ArtifactRender.pdf);
    expect(artifactRender('application/octet-stream', 'deck.pptx'), ArtifactRender.web);
    expect(artifactRender('application/octet-stream', 'sheet.xlsx'), ArtifactRender.web);
    expect(artifactRender('application/zip', 'a.zip'), ArtifactRender.other);
  });

  test('resolveArtifactRef stays inside the revision', () {
    expect(resolveArtifactRef('README.md', 'img/chart.png'), 'img/chart.png');
    expect(resolveArtifactRef('docs/report.md', './chart.png?x=1#top'), 'docs/chart.png');
    expect(resolveArtifactRef('docs/report.md', '../assets/a%20b.png'), 'assets/a b.png');
    expect(resolveArtifactRef('README.md', '/etc/passwd'), isNull);
    expect(resolveArtifactRef('README.md', 'https://example.test/a.png'), isNull);
    expect(resolveArtifactRef('README.md', 'data:image/png;base64,AAAA'), isNull);
    expect(resolveArtifactRef('README.md', '../outside.png'), isNull);
    expect(resolveArtifactRef('README.md', '%E0%A4%A'), isNull);
  });

  test('models read the CP shapes; edit and permissions are kept for later phases', () {
    final a = Artifact.fromJson(artifactJson())!;
    expect(a.title, 'Q4 sales dashboard');
    expect(a.latestRevision, 3);
    expect(a.visibility, 'org');
    expect(a.ownerName, 'Dana');
    expect(a.revisions!.map((r) => r.number), [3, 2, 1]);
    expect(a.newest!.number, 3);
    expect(a.revision(2)!.agentName, 'writer');
    expect(a.revision(2)!.kind, ArtifactKind.document);
    expect(a.edit.action, 'edit');
    expect(a.edit.conversationId, 'c-1');
    expect(a.permissions, isNull);

    final row = Artifact.fromJson({
      ...artifactJson(),
      'revisions': null,
      'latest': revisionJson(3, entry: 'deck.pptx', type: 'application/octet-stream'),
      'permissions': {'rename': true, 'changeAudience': false, 'sharePublic': true, 'revokeShares': false},
    })!;
    expect(row.revisions, isNull);
    expect(row.newest!.kind, ArtifactKind.slides);
    expect(row.permissions!.rename, isTrue);
    expect(row.permissions!.changeAudience, isFalse);
    expect(Artifact.fromJson({'title': 'no id'}), isNull);

    final page = ArtifactPage.fromJson({
      'artifacts': [
        {...artifactJson(), 'latest': revisionJson(3)},
        {'bad': true},
      ],
      'nextCursor': 'next',
    });
    expect(page.artifacts, hasLength(1));
    expect(page.nextCursor, 'next');

    final rev = ArtifactRevision.fromJson({
      ...revisionJson(2, entry: 'site/index.html', type: 'text/html'),
      'artifactId': id,
      'latestRevision': 3,
      'manifest': {
        'entry': 'site/index.html',
        'files': [
          {'path': 'site/index.html', 'sha256': 'a', 'bytes': 120, 'mediaType': 'text/html'},
          {'path': 'site/app.js', 'sha256': 'b', 'bytes': 80, 'mediaType': 'text/javascript'},
        ],
      },
    })!;
    expect(rev.latestRevision, 3);
    expect(rev.entryFile!.bytes, 120);
    expect(rev.file('site/app.js')!.mediaType, 'text/javascript');

    final url = ArtifactFileUrl.fromJson({
      'path': 'site/index.html',
      'sha256': 'a',
      'bytes': 120,
      'mediaType': 'text/html',
      'url': 'https://bucket.example.test/o?sig=x',
      'expiresAt': '2026-12-01T10:30:00.000Z',
    })!;
    expect(url.stale(DateTime.utc(2026, 12, 1, 10, 0)), isFalse);
    expect(url.stale(DateTime.utc(2026, 12, 1, 10, 29, 30)), isTrue);
  });

  test('runtime config says whether artifacts are offered; older servers say nothing', () {
    final on = RuntimeConfig.fromJson({
      'fileTransfer': {'maxBytes': 1000},
      'artifacts': {'enabled': true, 'contentDomain': 'content.example.test'},
    });
    expect(on.artifactsEnabled, isTrue);
    expect(on.artifactsContentDomain, 'content.example.test');
    expect(on.fileTransfer!.maxBytes, 1000);
    expect(RuntimeConfig.fromJson({'artifacts': {'enabled': false, 'contentDomain': null}}).artifactsEnabled, isFalse);
    expect(RuntimeConfig.fromJson({'schemaVersion': '1'}).artifactsEnabled, isFalse);
  });

  test('shownRevision falls back to the newest kept revision and names the missing one', () {
    final a = Artifact.fromJson(artifactJson(kept: [3, 2]))!;
    expect(shownRevision(a, 2), (shown: 2, missing: null));
    expect(shownRevision(a, null), (shown: 3, missing: null));
    expect(shownRevision(a, 1), (shown: 3, missing: 1));
  });

  test('console artifact links of a known console', () {
    final a = parseArtifactLink('https://console.example.test/acme/artifacts/$id?revision=4', env)!;
    expect(a.slug, 'acme');
    expect(a.artifactId, id);
    expect(a.revision, 4);
    expect(parseArtifactLink('https://Console.Example.Test/acme/artifacts/$id', env)!.revision, isNull);
    expect(parseArtifactLink('https://console.example.test/acme/artifacts/$id?revision=0', env)!.revision, isNull);
    // Another console an account here came from.
    expect(parseArtifactLink('https://qr.example.test/acme/artifacts/$id', env, hosts: ['qr.example.test']), isNotNull);
    // Not this console, not https, not an artifact id, or a share link (phase 2).
    expect(parseArtifactLink('https://evil.example/acme/artifacts/$id', env), isNull);
    expect(parseArtifactLink('http://console.example.test/acme/artifacts/$id', env), isNull);
    expect(parseArtifactLink('https://console.example.test/acme/artifacts/not-an-id', env), isNull);
    expect(parseArtifactLink('https://console.example.test/share/tok3n', env), isNull);
    expect(parseArtifactLink('https://console.example.test/acme/sessions/s-1', env), isNull);
    // And a session link stays a session link.
    expect(parseConsoleLink('https://console.example.test/acme/artifacts/$id', env), isNull);
  });
}
