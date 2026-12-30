import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/upload.dart';
import 'package:agentconnect/core/auth/account.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';

import 'artifacts_test.dart' show artifactJson, id, revisionJson;

// Fakes for the artifact widget tests: the artifact routes answered from memory, and an app signed in to `org`.

class _FakeTokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

/// The artifact routes, answered from memory.
class FakeArtifactApi extends ApiClient {
  FakeArtifactApi() : super('https://example.test/v1', _FakeTokens());
  int latest = 3;
  List<int> kept = [3, 2, 1];
  int status = 200;
  String? code;
  String entry = 'index.html';
  String entryType = 'text/html';
  int bytes = 2048;

  /// The revision's other files, beside its entry.
  List<String> extraFiles = const [];

  /// The artifact's revision summaries name [entry] and [entryType] too (the default keeps Markdown there).
  bool entryInSummary = false;
  final paths = <String>[];

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    paths.add(path);
    if (path == '/runtime-config') return {'artifacts': {'enabled': true, 'contentDomain': 'c.example.test'}};
    // A server without the upload routes.
    if (path == '/orgs/org/artifacts/uploads') throw ApiException(404);
    if (path == '/orgs/org/artifacts/$id') {
      if (status != 200) throw ApiException(status, code);
      final a = artifactJson(latest: latest, kept: kept);
      if (!entryInSummary) return a;
      return {
        ...a,
        'revisions': [for (final n in kept) revisionJson(n, entry: entry, type: entryType)],
      };
    }
    final rev = RegExp('^/orgs/org/artifacts/$id/revisions/(\\d+)\$').firstMatch(path);
    if (rev != null) {
      final n = int.parse(rev.group(1)!);
      return {
        ...revisionJson(n, entry: entry, type: entryType),
        'artifactId': id,
        'latestRevision': latest,
        'manifest': {
          'entry': entry,
          'files': [
            {'path': entry, 'sha256': 'x', 'bytes': bytes, 'mediaType': entryType},
            for (final f in extraFiles) {'path': f, 'sha256': 'y', 'bytes': 100, 'mediaType': 'image/png'},
          ],
        },
      };
    }
    if (path == '/orgs/org/sessions/s-1/artifacts') {
      return {
        'artifacts': [
          {...artifactJson(latest: latest), 'revisions': null, 'latest': revisionJson(latest)},
        ],
        'nextCursor': null,
      };
    }
    return null;
  }
}

class FakeArtifactApp extends AppState {
  FakeArtifactApp(this.client, {String? consoleOrigin}) {
    current = Account(
      id: 'account',
      apiBase: 'https://example.test/v1',
      orgId: 'org',
      orgName: 'Org',
      userId: 'me',
      userName: 'Me',
      auth: const AuthInfo(issuer: 'test', tokenEndpoint: 'test', clientId: 'test'),
      consoleOrigin: consoleOrigin,
    );
  }
  @override
  final FakeArtifactApi client;
  @override
  late final ArtifactUploads artifactUploads = ArtifactUploads(client, 'org');
}

Widget wrapArtifactApp(AppState app, Widget child) => AppScope(
      state: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: child,
      ),
    );

