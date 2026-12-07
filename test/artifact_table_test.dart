import 'dart:convert';
import 'dart:typed_data';

import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/delimited.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/features/artifacts/artifact_body.dart';
import 'package:agentconnect/features/artifacts/artifact_table.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifacts_test.dart' show revisionJson;

/// Serves one file's bytes and records each read's cap.
class _Fetch extends SignedFetch {
  _Fetch(this.body);
  final Uint8List body;
  final maxes = <int>[];
  @override
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async {
    maxes.add(max);
    final n = body.length < max ? body.length : max;
    return (bytes: Uint8List.sublistView(body, 0, n), truncated: body.length > max);
  }
}

Widget _app(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

DelimitedTable _table(String csv) => readDelimited(Uint8List.fromList(utf8.encode(csv)), tsv: false);

void main() {
  testWidgets('shows column letters, row numbers and fields, with no notice for a whole file', (tester) async {
    await tester.pumpWidget(_app(ArtifactTable(table: _table('name,qty\n"Smith, J",007\nline\nbreak,x\n'))));
    for (final text in ['A', 'B', '1', '2', '3', 'name', 'qty', 'Smith, J', '007', 'line', 'break', 'x']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('Showing the first'), findsNothing);
  });

  testWidgets('keeps the header row in place while the rows scroll', (tester) async {
    final csv = List.generate(400, (i) => 'r$i,v$i').join('\n');
    await tester.pumpWidget(_app(ArtifactTable(table: _table(csv))));
    final top = tester.getTopLeft(find.text('A')).dy;
    await tester.drag(find.text('r5'), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('r0'), findsNothing);
    expect(tester.getTopLeft(find.text('A')).dy, top);
    // Rows far from the viewport are not built.
    expect(find.text('r399'), findsNothing);
  });

  testWidgets('says a long file was cut at 5,000 rows in the console\'s words', (tester) async {
    final csv = List.generate(delimitedMaxRows + 10, (i) => 'r$i,x').join('\n');
    await tester.pumpWidget(_app(ArtifactTable(table: _table(csv))));
    expect(find.text('Showing the first 5,000 rows. Download the file for the rest.'), findsOneWidget);
  });

  testWidgets('says a wide file was cut at 200 columns', (tester) async {
    await tester.pumpWidget(_app(ArtifactTable(table: _table(List.generate(350, (i) => 'c$i').join(',')))));
    expect(find.text('Showing the first 200 of 350 columns. Download the file for the rest.'), findsOneWidget);
  });

  testWidgets('an empty file says so', (tester) async {
    await tester.pumpWidget(_app(ArtifactTable(table: _table(''))));
    expect(find.text('This sheet is empty.'), findsOneWidget);
  });

  group('a CSV entry in the viewer', () {
    Future<_Fetch> pumpEntry(WidgetTester tester, String path, String type, String body, {bool settle = true}) async {
      final bytes = Uint8List.fromList(utf8.encode(body));
      final fetch = _Fetch(bytes);
      final file = ArtifactFile(path: path, bytes: bytes.length, mediaType: type);
      final files = ArtifactFiles.signedBy(
        RevisionSigner((p) async => ArtifactFileUrl(file: file, url: Uri.parse('https://store.example.test/$p'))),
        artifactId: 'a',
        revision: 1,
        fetch: fetch,
      );
      final revision = ArtifactRevision.fromJson({
        ...revisionJson(1, entry: path, type: type, bytes: bytes.length),
        'latestRevision': 1,
        'manifest': {
          'entry': path,
          'files': [
            {'path': path, 'sha256': 'x', 'bytes': bytes.length, 'mediaType': type},
          ],
        },
      })!;
      await tester.pumpWidget(
        _app(ArtifactBody(revision: revision, files: files, onDownload: () {}, onOpenInBrowser: () {})),
      );
      settle ? await tester.pumpAndSettle() : await tester.pump();
      return fetch;
    }

    testWidgets('opens as a table and switches to the source without reading again', (tester) async {
      final fetch = await pumpEntry(tester, 'data.csv', 'text/csv', 'name;qty\nalpha;1\n');
      expect(fetch.maxes, [maxArtifactMemoryBytes]);
      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);

      await tester.tap(find.text('Source'));
      await tester.pumpAndSettle();
      expect(find.text('A'), findsNothing);
      expect(find.textContaining('alpha;1'), findsOneWidget);
      expect(fetch.maxes, [maxArtifactMemoryBytes]);

      await tester.tap(find.text('Table'));
      await tester.pumpAndSettle();
      expect(find.text('alpha'), findsOneWidget);
    });

    testWidgets('splits a TSV, named by its extension, on tabs alone', (tester) async {
      await pumpEntry(tester, 'data.tsv', 'application/octet-stream', 'a,b\tc\n1\t2\n');
      expect(find.text('a,b'), findsOneWidget);
      expect(find.text('c'), findsOneWidget);
    });

    testWidgets('reads no more than its byte cap of a large file and drops the row it cut', (tester) async {
      // 4,003 bytes a row: the 8 MiB cap holds 2,095 whole rows and part of the next.
      final row = '${'x' * 4000},y\n';
      final fetch = await pumpEntry(tester, 'big.csv', 'text/csv', row * 2200, settle: false);
      // The parse runs on another isolate; let it finish.
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));
      await tester.pumpAndSettle();
      expect(fetch.maxes, [maxArtifactMemoryBytes]);
      expect(find.text('Showing the first 2,095 rows. Download the file for the rest.'), findsOneWidget);
    });
  });
}
