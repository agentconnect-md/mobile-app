import 'dart:convert';
import 'dart:typed_data';

import 'package:agentconnect/core/artifacts/delimited.dart';
import 'package:flutter_test/flutter_test.dart';

// The console's delimited-file cases (web artifact-viewer/delimited.test.ts, sheet.test.ts), ported.

List<List<String>> parse(String text, [String separator = ',', int maxRows = 100]) =>
    parseDelimited(text, separator, maxRows);

Uint8List bytesOf(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  group('parseDelimited', () {
    test('splits rows and fields and leaves every value as written', () {
      expect(parse('name,qty,note\nSmith,007,=1+1\n@cmd,1e3,2024-01-02\n'), [
        ['name', 'qty', 'note'],
        ['Smith', '007', '=1+1'],
        ['@cmd', '1e3', '2024-01-02'],
      ]);
    });

    test('reads quoted fields with separators, doubled quotes and line breaks in them', () {
      expect(parse('"Smith, J","say ""hi""","two\nlines"\r\n"",x\r\n'), [
        ['Smith, J', 'say "hi"', 'two\nlines'],
        ['', 'x'],
      ]);
    });

    test('takes a file that opens like another format as the fields it is', () {
      expect(parse('<table><tr><td>hello</td></tr></table>,literal'), [
        ['<table><tr><td>hello</td></tr></table>', 'literal'],
      ]);
      expect(parse('ID,name\n1,alpha'), [
        ['ID', 'name'],
        ['1', 'alpha'],
      ]);
      expect(parse(r'{\rtf1 x},y'), [
        [r'{\rtf1 x}', 'y'],
      ]);
    });

    test('keeps empty fields and rows, and no row for a final line break', () {
      expect(parse('a,,c\n,\n\nlast'), [
        ['a', '', 'c'],
        ['', ''],
        [''],
        ['last'],
      ]);
      expect(parse('a\n'), [
        ['a'],
      ]);
      expect(parse(''), isEmpty);
    });

    test('reads every kind of line ending, and a quote inside an unquoted field as text', () {
      expect(parse('a,b\rc,d\r\ne,f\ng"h,i'), [
        ['a', 'b'],
        ['c', 'd'],
        ['e', 'f'],
        ['g"h', 'i'],
      ]);
    });

    test('takes an unclosed quote to the end of the file', () {
      expect(parse('a,"open\nstill open'), [
        ['a', 'open\nstill open'],
      ]);
    });

    test('splits on tabs alone when told to, and stops at the row limit', () {
      expect(parse('a,b\tc\n1\t2', '\t'), [
        ['a,b', 'c'],
        ['1', '2'],
      ]);
      expect(parse('1\n2\n3\n4\n5', ',', 3), [
        ['1'],
        ['2'],
        ['3'],
      ]);
    });
  });

  group('sniffSeparator', () {
    for (final (text, separator) in [
      ('a,b,c\n1,2,3', ','),
      ('a;b;c\n1;2;3', ';'),
      ('a\tb\tc', '\t'),
      ('a|b|c', '|'),
      ('"x;y;z",b,c', ','),
      ('single', ','),
      ('', ','),
    ]) {
      test('reads ${jsonEncode(text)} as separated by ${jsonEncode(separator)}', () {
        expect(sniffSeparator(text), separator);
      });
    }
  });

  group('readDelimited', () {
    test('drops a byte order mark and keeps every field as text', () {
      final t = readDelimited(bytesOf('﻿name,qty,note\n"Smith, J",007,=1+1\n@cmd,1e3,2024-01-02\n'), tsv: false);
      expect(t.data, [
        ['name', 'qty', 'note'],
        ['Smith, J', '007', '=1+1'],
        ['@cmd', '1e3', '2024-01-02'],
      ]);
      expect((t.rows, t.cols, t.moreRows, t.totalCols), (3, 3, false, 3));
    });

    test('sniffs the separator of a CSV and splits a TSV on tabs alone', () {
      expect(readDelimited(bytesOf('ID;name\n1;alpha'), tsv: false).data, [
        ['ID', 'name'],
        ['1', 'alpha'],
      ]);
      expect(readDelimited(bytesOf('a,b\tc\n1\t2\n'), tsv: true).data.first, ['a,b', 'c']);
    });

    test('reads ragged rows, shorter ones empty past their end', () {
      final t = readDelimited(bytesOf('a,b,c\n1\n1,2,3,4\n'), tsv: false);
      expect((t.cols, t.totalCols), (4, 4));
      expect([t.cell(1, 0), t.cell(1, 1), t.cell(2, 3)], ['1', '', '4']);
    });

    test('shows 5,000 rows of a longer file and says there is more', () {
      final csv = List.generate(delimitedMaxRows + 10, (i) => 'r$i,x').join('\n');
      final t = readDelimited(bytesOf(csv), tsv: false);
      expect((t.rows, t.moreRows), (delimitedMaxRows, true));
      expect(t.cell(delimitedMaxRows - 1, 0), 'r4999');

      final exact = readDelimited(bytesOf(List.generate(delimitedMaxRows, (i) => '$i').join('\n')), tsv: false);
      expect((exact.rows, exact.moreRows), (delimitedMaxRows, false));
    });

    test('shows 200 columns of a wider file and counts them all', () {
      final t = readDelimited(bytesOf(List.generate(350, (i) => 'c$i').join(',')), tsv: false);
      expect((t.cols, t.totalCols), (delimitedMaxCols, 350));
    });

    test('drops the row a byte cap may have cut and says there is more', () {
      final t = readDelimited(bytesOf('a,b\n1,2\n3,"cut off mid'), tsv: false, cut: true);
      expect(t.data, [
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(t.moreRows, true);
    });

    test('reads an empty file as no rows', () {
      final t = readDelimited(bytesOf('﻿'), tsv: false);
      expect((t.rows, t.cols, t.moreRows), (0, 0, false));
    });

    test('parses a large file off the UI thread the same way', () async {
      final csv = List.generate(30000, (i) => '$i,"quoted, $i",tail').join('\n');
      final t = await readDelimitedAsync(bytesOf(csv), tsv: false);
      expect((t.rows, t.moreRows, t.cell(4999, 1)), (delimitedMaxRows, true, 'quoted, 4999'));
    });
  });

  test('names columns as a spreadsheet does', () {
    expect([0, 25, 26, 27, 51, 52, 701, 702].map(columnName), ['A', 'Z', 'AA', 'AB', 'AZ', 'BA', 'ZZ', 'AAA']);
  });
}
