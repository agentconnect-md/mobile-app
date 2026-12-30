import 'dart:convert';
import 'dart:typed_data';

import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/features/artifacts/artifact_body.dart';
import 'package:agentconnect/features/files/file_view_screen.dart';
import 'package:agentconnect/features/files/workspace_files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'artifact_revision_cache_test.dart' show fileOf;
import 'artifacts_test.dart' show id;

const _source = '200MHz~1000MHz; 500mV~1200mV ~one~ ~~gone~~';

class _Store extends SignedFetch {
  @override
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async =>
      (bytes: utf8.encode(_source), truncated: false);
}

class _Api extends FakeArtifactApi {
  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async =>
      {'content': _source, 'encoding': 'utf8', 'exists': true, 'size': _source.length};
}

/// Documents (artifacts and workspace files) strike `~~text~~` only.
void main() {
  Future<void> expectShown(WidgetTester tester) async {
    final shown = find.textContaining('200MHz', findRichText: true);
    for (var i = 0; i < 250 && shown.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    final text = tester.widget<RichText>(shown).text;
    expect(text.toPlainText(), '200MHz~1000MHz; 500mV~1200mV ~one~ gone');
    final struck = <String?>[];
    text.visitChildren((s) {
      if (s is TextSpan && s.text != null && s.style?.decoration == TextDecoration.lineThrough) struck.add(s.text);
      return true;
    });
    expect(struck, ['gone']);
  }

  testWidgets('an artifact', (tester) async {
    final entry = fileOf('ranges.md', utf8.encode(_source), type: 'text/markdown');
    final revision = ArtifactRevision(
      summary: ArtifactRevisionSummary(number: 2, entry: entry.path, entryMediaType: entry.mediaType),
      latestRevision: 2,
      files: [entry],
    );
    final files = ArtifactFiles.signedBy(
      RevisionSigner((path) async => ArtifactFileUrl(file: entry, url: Uri.https('store.example.test', '/$path'))),
      artifactId: id,
      revision: 2,
      fetch: _Store(),
    )..manifest(revision.files);
    addTearDown(files.dispose);
    await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(FakeArtifactApi()),
      Scaffold(body: ArtifactBody(revision: revision, files: files, onDownload: () {}, onOpenInBrowser: () {})),
    ));
    await expectShown(tester);
  });

  testWidgets('a workspace file', (tester) async {
    await tester.pumpWidget(wrapArtifactApp(
      FakeArtifactApp(_Api()),
      const FileViewScreen(ws: WorkspaceRef(agentId: 'a', agentName: 'Agent'), path: 'ranges.md'),
    ));
    await expectShown(tester);
  });
}
