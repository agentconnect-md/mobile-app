import 'dart:io';

import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/features/artifacts/artifact_body.dart';
import 'package:agentconnect/features/artifacts/artifact_web_view.dart';
import 'package:archive/archive.dart';
import 'package:docx_file_viewer/docx_file_viewer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_docx_fixture.dart';
import 'artifact_fakes.dart';
import 'artifact_revision_cache_test.dart' show fileOf;
import 'artifacts_test.dart' show id;

class _Store extends SignedFetch {
  _Store(this.bytes);
  final List<int> bytes;
  final requests = <Uri>[];

  @override
  Future<int> toFile(Uri url, File dest, {void Function(int, int?)? onProgress, Future<void>? cancel}) async {
    requests.add(url);
    await dest.writeAsBytes(bytes);
    return bytes.length;
  }
}

void main() {
  late int outside;

  setUp(() => outside = 0);

  Future<_Store> open(WidgetTester tester, List<int> bytes, {required String path, required String type}) async {
    final entry = fileOf(path, bytes, type: type);
    final revision = ArtifactRevision(
      summary: ArtifactRevisionSummary(number: 2, entry: path, entryMediaType: type),
      latestRevision: 2,
      files: [entry],
    );
    final store = _Store(bytes);
    final files = ArtifactFiles.signedBy(
      RevisionSigner((requested) async {
        expect(requested, path);
        return ArtifactFileUrl(file: entry, url: Uri.https('store.example.test', '/signed/$requested'));
      }),
      artifactId: id,
      revision: 2,
      fetch: store,
    )..manifest(revision.files);
    addTearDown(files.dispose);
    await tester.pumpWidget(
      wrapArtifactApp(
        FakeArtifactApp(FakeArtifactApi()),
        Scaffold(
          body: ArtifactBody(
            revision: revision,
            files: files,
            onDownload: () {},
            onOpenInBrowser: () => outside++,
            onOpenPage: () => outside++,
            onSystemPreview: () => outside++,
          ),
        ),
      ),
    );
    return store;
  }

  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 250 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(finder, findsOneWidget);
  }

  for (final (platform, path, type) in [
    (TargetPlatform.android, 'brief.DOCX', 'application/octet-stream'),
    (TargetPlatform.iOS, 'brief', '$docxMime; charset=binary'),
  ]) {
    testWidgets('${platform.name} renders a signed DOCX with text, a table and an embedded image', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bytes = artifactDocxFixture();
      final store = await open(tester, bytes, path: path, type: type);
      await until(
        tester,
        find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal),
      );
      expect(find.byType(ArtifactWebHost), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      final text = tester
          .widgetList<DocxParagraphRenderWidget>(find.byType(DocxParagraphRenderWidget))
          .map((p) => p.text.toPlainText());
      expect(text, containsAll([docxHeading, 'Status', '完成', 'Project source']));
      final preview = tester.widget<DocxView>(find.byType(DocxView));
      const rels = 'word/_rels/document.xml.rels';
      expect(
        String.fromCharCodes(ZipDecoder().decodeBytes(preview.bytes!).findFile(rels)!.content),
        isNot(contains('rLink')),
      );
      expect(String.fromCharCodes(ZipDecoder().decodeBytes(bytes).findFile(rels)!.content), contains('rLink'));
      expect(store.requests.single, Uri.https('store.example.test', '/signed/$path'));
      expect(outside, 0);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('a corrupt DOCX stays in the app and retry fetches the signed file again', (tester) async {
    final archive = Archive()..add(ArchiveFile.string('word/document.xml', 'invalid XML'));
    final store = await open(tester, ZipEncoder().encodeBytes(archive), path: 'brief.docx', type: docxMime);
    final failure = find.text("This file couldn't be previewed");
    await until(tester, failure);
    expect(store.requests, hasLength(1));
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await until(tester, failure);
    expect(store.requests, hasLength(2));
    expect(find.byType(ArtifactWebHost), findsNothing);
    expect(find.text('Open in browser'), findsNothing);
    expect(find.text('Open in system preview'), findsNothing);
    expect(outside, 0);
  });

  testWidgets('a small download with oversized expanded parts offers Download', (tester) async {
    final archive = Archive()..add(ArchiveFile.bytes('word/document.xml', Uint8List(32 * 1024 * 1024 + 1)));
    final bytes = ZipEncoder().encodeBytes(archive);
    expect(bytes.length, lessThan(maxArtifactMemoryBytes));
    await open(tester, bytes, path: 'brief.docx', type: docxMime);
    await until(tester, find.text('This file is too large to preview here.'));
    expect(find.text('Download'), findsOneWidget);
    expect(find.byType(DocxView), findsNothing);
    expect(outside, 0);
  });
}
