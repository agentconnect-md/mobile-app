import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/share_open.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/share_links.dart';
import 'package:agentconnect/features/artifacts/artifact_open.dart';
import 'package:agentconnect/features/artifacts/artifact_share_sheet.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/artifacts/shared_artifact_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifact_share_test.dart' show shareJson, sharedJson;
import 'artifacts_test.dart' show artifactJson, env, id;

/// The artifact routes plus an artifact's links and the organization list (for the role).
class _ShareApi extends FakeArtifactApi {
  List<Map<String, Object?>> shares = [];
  String role = 'member';
  final calls = <({String method, String path, Object? body})>[];

  /// What the next POSTs throw before one gets through.
  final postFailures = <Object>[];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    calls.add((method: method, path: path, body: body));
    if (path == '/orgs') {
      return [
        {'id': 'org', 'name': 'Org', 'slug': 'org', 'role': role},
      ];
    }
    final base = '/orgs/org/artifacts/$id/shares';
    if (path == base && method == 'GET') return {'shares': shares};
    if (path == base && method == 'POST' && postFailures.isNotEmpty) throw postFailures.removeAt(0);
    if (path == base && method == 'POST') {
      final m = body! as Map;
      final rev = m['revision'] as int?;
      final s = shareJson('s-new', kind: rev == null ? 'latest' : 'revision', revision: rev, audience: m['audience'] as String);
      shares = [s, ...shares];
      return {...s, 'turnedOn': true};
    }
    if (path.startsWith('$base/') && method == 'PATCH') {
      final shareId = path.substring(base.length + 1);
      return shareJson(shareId, audience: (body! as Map)['audience'] as String);
    }
    return super.request(method, path, query: query, body: body);
  }
}

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true}) : super(consoleOrigin: 'https://console.example.test');
  final bool writable;
  @override
  bool get canWrite => writable;
}

Artifact _artifact({bool owner = false, Map<String, Object?>? permissions}) =>
    Artifact.fromJson({...artifactJson(), 'viewerIsOwner': owner, 'permissions': ?permissions})!;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ShareOpener.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  Future<_ShareApi> sheet(WidgetTester tester, {Artifact? artifact, List<Map<String, Object?>> shares = const [],
      String role = 'member'}) async {
    final api = _ShareApi()
      ..shares = shares
      ..role = role;
    await tester.pumpWidget(wrapArtifactApp(
      _App(api),
      Scaffold(body: ArtifactShareSheet(artifact: artifact ?? _artifact())),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  group('share sheet', () {
    testWidgets('no link yet: the latest link, both audiences, and Share turns it on for the organization',
        (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true));
      expect(find.text('Latest revision link'), findsOneWidget);
      expect(find.text("Use r3's own link instead"), findsNothing);
      expect(find.text('Everyone in Org'), findsOneWidget);
      expect(find.text('Anyone with the link'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.method == 'POST').single.body, {'audience': 'org'});
      expect(find.text('https://console.example.test/share/tok-s-new'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Who can open it'), findsOneWidget);
    });

    testWidgets('choosing Anyone asks once, then shares publicly', (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true));
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Share publicly'));
      await tester.pumpAndSettle();
      expect(find.text('They won’t need to sign in.'), findsOneWidget);
      expect(api.calls.where((c) => c.method == 'POST'), isEmpty);
      await tester.tap(find.text('Make public'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.method == 'POST').single.body, {'audience': 'public'});
    });

    testWidgets('a first Share publicly that loses its connection is sent again and turns the link on',
        (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true));
      api.postFailures.add(NetworkException());
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Share publicly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make public'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.method == 'POST'), hasLength(2));
      expect(find.text('https://console.example.test/share/tok-s-new'), findsOneWidget);
      expect(find.textContaining('already on'), findsNothing);
    });

    testWidgets("a connection that stays down says so, not that something went wrong", (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true));
      api.postFailures.addAll([NetworkException(), NetworkException()]);
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      await tester.pumpAndSettle();
      expect(find.text("Can't reach AgentConnect. Check your connection and try again."), findsOneWidget);
      expect(find.text('Something went wrong. Try again.'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      await tester.pumpAndSettle();
      expect(find.text('https://console.example.test/share/tok-s-new'), findsOneWidget);
    });

    testWidgets('sharing from history ignores an off revision link and creates only latest', (tester) async {
      final api = _ShareApi()..shares = [shareJson('old', kind: 'revision', revision: 2, live: false)];
      await tester.pumpWidget(wrapArtifactApp(_App(api), Scaffold(body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showArtifactShareSheet(context, artifact: _artifact(owner: true), revision: 2, newest: false),
          child: const Text('open'),
        ),
      ))));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Always opens the newest revision (now r3).'), findsOneWidget);
      expect(find.textContaining('same address'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Share'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.method == 'POST').single.body, {'audience': 'org'});
    });

    testWidgets('an explicit share refusal prevents writes even when sharing metadata is missing', (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true, permissions: {'share': false, 'sharePublic': true}));
      expect(find.text('Only the owner can change who has access.'), findsOneWidget);
      expect(find.text('Share'), findsNothing);
      expect(api.calls.where((c) => c.method != 'GET'), isEmpty);
    });

    testWidgets('a member who may not share publicly sees Anyone disabled, with the reason', (tester) async {
      final api = await sheet(tester);
      expect(find.text("Only the artifact's owner or an organization owner can share it with anyone."), findsOneWidget);
      await tester.tap(find.text('Anyone with the link'));
      await tester.pumpAndSettle();
      expect(find.text('Share publicly'), findsNothing);
      expect(find.textContaining("can't be recalled"), findsNothing);
      expect(api.calls.any((c) => c.path == '/orgs'), isTrue, reason: 'no permissions: the role decides');
    });

    testWidgets('an organization owner may share publicly without owning the artifact', (tester) async {
      await sheet(tester, role: 'owner');
      expect(find.text('No sign-in needed.'), findsOneWidget);
      expect(find.textContaining('Only the artifact'), findsNothing);
    });

    testWidgets("the CP's permissions decide over the role", (tester) async {
      final api = await sheet(tester,
          role: 'owner',
          artifact: _artifact(permissions: {'rename': false, 'changeAudience': false, 'sharePublic': false, 'revokeShares': false}));
      expect(find.textContaining('Only the artifact'), findsOneWidget);
      expect(api.calls.any((c) => c.path == '/orgs'), isFalse);
    });

    testWidgets('a live link: address, copy, audience (locked for a member), meta, no reset', (tester) async {
      final api = await sheet(tester, shares: [shareJson('s-1', enabledBy: 'u-9')]);
      expect(find.text('https://console.example.test/share/tok-s-1'), findsOneWidget);
      expect(find.text('Org members'), findsOneWidget);
      expect(find.text('Anyone'), findsOneWidget);
      expect(find.text("Only the artifact's owner or an organization owner can change who can open it."), findsOneWidget);
      expect(find.textContaining('Turned on by Dana'), findsOneWidget);
      expect(find.text('Reset link'), findsNothing);
      expect(find.text('Turn off'), findsNothing);
      await tester.tap(find.text('Anyone'));
      await tester.pumpAndSettle();
      expect(api.calls.where((c) => c.method == 'PATCH'), isEmpty);
    });

    testWidgets('the member who turned a link on may turn it off', (tester) async {
      await sheet(tester, shares: [shareJson('s-1', enabledBy: 'me')]);
      expect(find.text('Turn off'), findsOneWidget);
      expect(find.text('Reset link'), findsNothing);
    });

    testWidgets('the owner switches a live link to Anyone after confirmation', (tester) async {
      final api = await sheet(tester, artifact: _artifact(owner: true), shares: [shareJson('s-1')]);
      expect(find.text('Reset link'), findsOneWidget);
      expect(find.text('Turn off'), findsOneWidget);
      await tester.tap(find.text('Anyone'));
      await tester.pumpAndSettle();
      expect(find.text('Make this link public?'), findsOneWidget);
      expect(find.text('They won’t need to sign in.'), findsOneWidget);
      await tester.tap(find.text('Make public'));
      await tester.pumpAndSettle();
      final patch = api.calls.where((c) => c.method == 'PATCH').single;
      expect(patch.path, '/orgs/org/artifacts/$id/shares/s-1');
      expect(patch.body, {'audience': 'public'});
    });

    testWidgets('other open links and older links are listed apart', (tester) async {
      await sheet(tester, artifact: _artifact(owner: true), shares: [
        shareJson('s-1'),
        shareJson('s-2', kind: 'revision', revision: 2, audience: 'public'),
        shareJson('s-old', kind: 'revision', revision: 1, legacy: true),
      ]);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Reset link'), findsOneWidget);
      expect(find.text('Turn off'), findsNWidgets(3));
      expect(find.text('Other open links (1)'), findsOneWidget);
      expect(find.text('Revision 2 · Anyone with the link'), findsOneWidget);
      expect(find.text('Older links (1)'), findsOneWidget);
      expect(find.text('Revision 1 · Everyone in Org'), findsOneWidget);
    });

    testWidgets('an off link says sharing again brings back the same address', (tester) async {
      await sheet(tester, artifact: _artifact(owner: true), shares: [shareJson('s-1', live: false)]);
      expect(find.text('This link was shared before. Sharing it again brings back the same address.'), findsOneWidget);
    });
  });

  group('viewer', () {
    Future<void> openMore(WidgetTester tester, {required bool writable}) async {
      await tester.pumpWidget(wrapArtifactApp(
          _App(FakeArtifactApi(), writable: writable), const ArtifactViewer(artifactId: id, sessionId: 's-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
    }

    testWidgets('More offers Share with write access', (tester) async {
      await openMore(tester, writable: true);
      expect(find.text('Share'), findsOneWidget);
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(find.text('Share “Q4 sales dashboard”'), findsOneWidget);
    });

    testWidgets('a view-only sign-in gets no Share', (tester) async {
      await openMore(tester, writable: false);
      expect(find.text('Share'), findsNothing);
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.textContaining('View only.'), findsOneWidget);
    });
  });

  testWidgets('a share link tapped in the app opens the share viewer, not the browser', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(wrapArtifactApp(_App(FakeArtifactApi()), Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    })));
    expect(openIfArtifactLink(ctx, Uri.parse('https://console.example.test/share/tok')), isTrue);
    expect(openIfArtifactLink(ctx, Uri.parse('https://elsewhere.example.test/share/tok')), isFalse);
    await tester.pump();
    await tester.pump();
    expect(find.byType(SharedArtifactViewer), findsOneWidget);
  });

  group('share viewer', () {
    const link = 'https://console.example.test/share/tok';

    Future<void> view(WidgetTester tester, ShareOpener opener) async {
      await tester.pumpWidget(wrapArtifactApp(
        _App(FakeArtifactApi()),
        SharedArtifactViewer(link: parseShareLink(link, env)!, apiBase: 'https://example.test/v1', opener: opener),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the artifact under the app-drawn banner, with no Fork or Edit', (tester) async {
      final reader = _ShareReadApi(sharedJson(kind: 'revision', number: 2)
        ..['revision'] = {
          ...(sharedJson()['revision']! as Map<String, Object?>),
          'number': 2,
          'entry': 'report.bin',
          'entryMediaType': 'application/octet-stream',
          'manifest': {
            'entry': 'report.bin',
            'files': [
              {'path': 'report.bin', 'sha256': 'x', 'bytes': 12, 'mediaType': 'application/octet-stream'},
            ],
          },
        });
      await view(tester, ShareOpener(anonymous: reader, accounts: const []));
      expect(find.text('Q4 sales dashboard'), findsOneWidget);
      expect(find.text('Revision 2'), findsOneWidget);
      expect(find.text('User-generated content · Example Org'), findsOneWidget);
      expect(find.textContaining('not by AgentConnect'), findsOneWidget);
      expect(find.text('report.bin'), findsOneWidget);
      expect(find.textContaining('Fork'), findsNothing);
      expect(find.textContaining('Edit with'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Share'), findsNothing);
      expect(find.textContaining('Fork'), findsNothing);
      expect(reader.reads, 1);
    });

    testWidgets('a shared DOCX revision has a local size limit and offers the original download', (tester) async {
      final reader = _ShareReadApi(sharedJson(kind: 'revision', number: 2)
        ..['revision'] = {
          ...(sharedJson()['revision']! as Map<String, Object?>),
          'entry': 'report.docx',
          'entryMediaType': 'application/octet-stream',
          'manifest': {
            'entry': 'report.docx',
            'files': [
              {'path': 'report.docx', 'bytes': 24 * 1024 * 1024, 'mediaType': 'application/octet-stream'},
              {'path': 'image.png', 'bytes': 12, 'mediaType': 'image/png'},
            ],
          },
        });
      await view(tester, ShareOpener(anonymous: reader, accounts: const []));
      expect(find.text('This file is too large to preview here.'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Open in browser'), findsNothing);
      expect(find.text('Download in browser'), findsNothing);
      expect(find.text('Copy link'), findsOneWidget);
    });

    Map<String, Object?> sharedFiles(List<String> paths, {String type = 'application/octet-stream'}) => sharedJson()
      ..['revision'] = {
        ...(sharedJson()['revision']! as Map<String, Object?>),
        'entry': paths.first,
        'entryMediaType': type,
        'manifest': {
          'entry': paths.first,
          'files': [
            for (final p in paths) {'path': p, 'sha256': 'x', 'bytes': 12, 'mediaType': 'application/octet-stream'},
          ],
        },
      };

    /// Runs the download a tap started, whose temporary folder is made for real.
    Future<void> download(WidgetTester tester, _ShareReadApi reader) async {
      await tester.pump();
      for (var i = 0; i < 100 && reader.signs == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('a program is named with its type before it is saved, from the page and from More', (tester) async {
      final reader = _ShareReadApi(sharedFiles(['bin/setup.exe']));
      await view(tester, ShareOpener(anonymous: reader, accounts: const []));
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.text('Check this download first'), findsOneWidget);
      expect(find.textContaining('This file can run or change things on your device:'), findsOneWidget);
      expect(find.textContaining('\u2068setup.exe\u2069 is a program (.exe)'), findsOneWidget);
      expect(find.textContaining('a person or agent in Example Org, not from AgentConnect'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(reader.signs, 0, reason: 'nothing is fetched before the person agrees');
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download').last);
      await tester.pumpAndSettle();
      expect(find.text('Check this download first'), findsOneWidget);
      await tester.tap(find.text('Download anyway'));
      await download(tester, reader);
      expect(reader.signs, greaterThan(0));
    });

    testWidgets('several files: five are named, the rest counted', (tester) async {
      await view(tester, ShareOpener(
          anonymous: _ShareReadApi(sharedFiles(['a.bin', for (var i = 0; i < 6; i++) 'tool$i.sh', 'readme.txt'])), accounts: const []));
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.textContaining('These files can run'), findsOneWidget);
      expect(find.textContaining('tool4.sh'), findsNothing);
      expect(find.textContaining('2 more files'), findsOneWidget);
    });

    testWidgets('long names on a short screen leave the advice in reach', (tester) async {
      final name = 'a-long-name-' * 14;
      await view(tester,
          ShareOpener(anonymous: _ShareReadApi(sharedFiles([for (var i = 0; i < 5; i++) '$name$i.sh'])), accounts: const []));
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(375, 520) * tester.view.devicePixelRatio;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Download anyway').hitTestable(), findsOneWidget);
      final body = find.textContaining('These files can run');
      final end = tester.getBottomLeft(body).dy;
      final buttons = tester.getTopLeft(find.text('Download anyway')).dy;
      expect(end, greaterThan(buttons), reason: 'more than fits');
      await tester.drag(find.ancestor(of: body, matching: find.byType(SingleChildScrollView)).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(body).dy, lessThanOrEqualTo(buttons));
    });

    testWidgets('an ordinary file is saved without asking', (tester) async {
      final reader = _ShareReadApi(sharedFiles(['report.dat']));
      await view(tester, ShareOpener(anonymous: reader, accounts: const []));
      await tester.tap(find.text('Download'));
      await download(tester, reader);
      expect(find.text('Check this download first'), findsNothing);
      expect(reader.signs, greaterThan(0));
    });

    testWidgets('an org link none of the accounts here belong to', (tester) async {
      final anon = _ShareReadApi(null, status: 401);
      final other = _ShareReadApi(null, status: 404, code: 'ARTIFACT_SHARE_MEMBERS_ONLY');
      await view(tester, ShareOpener(anonymous: anon, accounts: [ShareReader(other, accountId: 'a-2')]));
      expect(find.text('Members of that organization only'), findsOneWidget);
      expect(find.text('Open in browser'), findsOneWidget);
      expect(find.textContaining('User-generated content'), findsNothing);
      expect(other.reads, 1);
    });

    testWidgets('a link turned off', (tester) async {
      await view(tester,
          ShareOpener(anonymous: _ShareReadApi(null, status: 410, code: 'ARTIFACT_SHARE_REVOKED'), accounts: const []));
      expect(find.text('This link has been turned off'), findsOneWidget);
    });
  });
}

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

/// `POST /artifact-shares/read`, answered with [shared] or refused with [status].
class _ShareReadApi extends ApiClient {
  _ShareReadApi(this.shared, {this.status = 200, this.code}) : super('https://example.test/v1', _NoTokens());
  final Map<String, Object?>? shared;
  final int status;
  final String? code;
  int reads = 0;
  int signs = 0;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (path == '/artifact-shares/read') {
      reads++;
      if (status != 200) throw ApiException(status, code);
      return shared;
    }
    if (path.startsWith('/artifact-shares/file')) signs++;
    throw ApiException(404);
  }
}
