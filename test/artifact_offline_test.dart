import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/artifacts/revision_cache.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:agentconnect/features/settings/settings_screen.dart';
import 'package:docx_file_viewer/docx_file_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifact_docx_fixture.dart';
import 'artifact_revision_cache_test.dart' show fileOf, revisionBody;
import 'artifacts_test.dart' show artifactJson, id;

const _base = 'https://example.test/v1';
final _owner = ArtifactRevisionCache.ownerOf(apiBase: _base, orgId: 'org', userId: 'me');

/// Every route fails as it does without a connection.
class _OfflineApi extends FakeArtifactApi {
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    paths.add(path);
    throw NetworkException();
  }
}

/// A one-page PDF.
List<int> _pdf() {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>',
  ];
  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(out.length);
    out.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = out.length;
  out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    out.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  out.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return latin1.encode(out.toString());
}

void main() {
  late Directory dir;
  late ArtifactRevisionCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    RevisionSigner.debugReset();
    ArtifactsAvailability.debugSet(_base, true);
    dir = await Directory.systemTemp.createTemp('artifact-offline-test-');
    cache = ArtifactRevisionCache(dir);
    ArtifactRevisionCache.debugUse(cache);
  });
  tearDown(() async {
    ArtifactRevisionCache.debugReset();
    await dir.delete(recursive: true);
  });

  /// Real file work happens outside the test's fake clock: pumps until [until] shows, or a while without one.
  Future<void> settle(WidgetTester tester, {Finder? until}) async {
    for (var i = 0; i < (until == null ? 30 : 250); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      if (until != null && until.evaluate().isNotEmpty) return;
    }
  }

  /// Saves revision 2 of the artifact with [path] as its entry, as an online open would have.
  Future<void> saved(WidgetTester tester, String path, String type, List<int> body, {bool withFile = true}) async {
    final f = fileOf(path, body, type: type);
    await tester.runAsync(() async {
      await cache.putMeta(_owner, artifactJson(kept: [2]), revisionBody(2, [f]));
      if (withFile) await cache.put(_owner, id, 2, f, (dest) => dest.writeAsBytes(body));
    });
  }

  Future<void> open(WidgetTester tester, {Finder? until}) async {
    await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(_OfflineApi()), const ArtifactViewer(artifactId: id, revision: 2)));
    await settle(tester, until: until);
  }

  testWidgets('Markdown opens from the saved copy with the offline note', (tester) async {
    await saved(tester, 'notes.md', 'text/markdown', utf8.encode('# Saved notes\n\nRead on the train.\n'));
    await open(tester, until: find.textContaining('Read on the train.', findRichText: true));
    expect(find.text('Offline — showing a saved copy.'), findsOneWidget);
    expect(find.text('Q4 sales dashboard'), findsOneWidget);
    expect(find.textContaining('Read on the train.', findRichText: true), findsOneWidget);
  });

  testWidgets('code opens from the saved copy', (tester) async {
    await saved(tester, 'main.py', 'text/x-python', utf8.encode("print('saved')\n"));
    await open(tester, until: find.textContaining("print('saved')", findRichText: true));
    expect(find.textContaining("print('saved')", findRichText: true), findsWidgets);
  });

  testWidgets('a CSV opens as a table from the saved copy', (tester) async {
    await saved(tester, 'data.csv', 'text/csv', utf8.encode('name,qty\nalpha,1\n'));
    await open(tester, until: find.text('alpha'));
    expect(find.text('alpha'), findsOneWidget);
  });

  testWidgets('an SVG opens from the saved copy', (tester) async {
    await saved(tester, 'logo.svg', 'image/svg+xml',
        utf8.encode('<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></svg>'));
    await open(tester, until: find.byType(SvgPicture));
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('an image opens from the saved copy', (tester) async {
    await saved(tester, 'photo.png', 'image/png', img.encodePng(img.Image(width: 2, height: 2)));
    await open(tester, until: find.byType(Image));
    final image = tester.widget<Image>(find.byType(Image));
    final provider = (image.image as ResizeImage).imageProvider as FileImage;
    expect(provider.file.path, startsWith(dir.path));
  });

  testWidgets('a PDF opens from the saved file', (tester) async {
    // pdfrx asks for a temporary folder before it opens a document.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null));
    await saved(tester, 'report.pdf', 'application/pdf', _pdf());
    await open(tester, until: find.byType(PdfViewer));
    final viewer = tester.widget<PdfViewer>(find.byType(PdfViewer));
    expect((viewer.key! as ValueKey<String>).value, startsWith(dir.path));
    expect(find.text('Offline — showing a saved copy.'), findsOneWidget);
    // pdfrx's timers end with the viewer.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('DOCX renders from the saved revision without signing or fetching a file', (tester) async {
    await saved(tester, 'brief.docx', docxMime, artifactDocxFixture());
    await open(tester, until: find.byType(Image));
    expect(find.text('Offline — showing a saved copy.'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.widgetList<DocxParagraphRenderWidget>(find.byType(DocxParagraphRenderWidget))
        .map((p) => p.text.toPlainText()), contains(docxHeading));
  });

  for (final (path, type) in [
    ('index.html', 'text/html'),
    ('deck.pptx', 'application/vnd.openxmlformats-officedocument.presentationml.presentation'),
  ]) {
    testWidgets('$path stays online-only and says it is offline', (tester) async {
      await saved(tester, path, type, utf8.encode('<p>x</p>'));
      await open(tester, until: find.text("You're offline"));
      expect(find.text("You're offline"), findsOneWidget);
      expect(find.text('Try again'), findsWidgets);
    });
  }

  testWidgets('a saved revision without its file says it could not load', (tester) async {
    await saved(tester, 'notes.md', 'text/markdown', utf8.encode('# x'), withFile: false);
    await open(tester, until: find.text('The connection failed'));
    expect(find.text('Offline — showing a saved copy.'), findsOneWidget);
    expect(find.text('The connection failed'), findsOneWidget);
  });

  testWidgets('nothing saved: it is tried again, then the connection is named', (tester) async {
    await open(tester);
    expect(find.text('Offline — showing a saved copy.'), findsNothing);
    expect(find.text('Try again'), findsNothing);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 40));
      await settle(tester);
    }
    expect(find.text('The connection failed'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a deployment not yet asked about artifacts still opens the saved copy offline', (tester) async {
    ArtifactsAvailability.debugSet(_base, null);
    await saved(tester, 'notes.md', 'text/markdown', utf8.encode('Read on the train.'));
    await open(tester, until: find.textContaining('Read on the train.', findRichText: true));
    expect(find.textContaining('Read on the train.', findRichText: true), findsOneWidget);
  });

  testWidgets('opening online keeps the artifact and revision reads for offline use', (tester) async {
    final api = FakeArtifactApi()
      ..entry = 'notes.md'
      ..entryType = 'text/markdown';
    await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(api), const ArtifactViewer(artifactId: id, revision: 2)));
    await settle(tester, until: find.text('notes.md · 2.0 KB'));
    final kept = await tester.runAsync(() => cache.read(_owner, id, revision: 2));
    expect(kept!.artifact.title, 'Q4 sales dashboard');
    expect(kept.revision.entry, 'notes.md');
    expect(kept.saved, [2]);
  });

  testWidgets('Settings shows the saved size and Clear empties it', (tester) async {
    final body = List.filled(3000, 1);
    await tester.runAsync(() => cache.put(_owner, id, 1, fileOf('a.bin', body), (d) => d.writeAsBytes(body)));
    tester.view.physicalSize = const Size(375, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapArtifactApp(FakeArtifactApp(FakeArtifactApi()), const SettingsScreen()));
    await settle(tester, until: find.text('2.9 KB'));
    expect(find.text('Saved artifacts'), findsOneWidget);
    expect(find.text('2.9 KB'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Clear'));
    await settle(tester, until: find.text('0 B'));
    expect(find.text('0 B'), findsOneWidget);
    expect(await tester.runAsync(cache.size), 0);
  });
}
