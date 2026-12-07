import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

// A delimited file read as nothing but fields of text, as the console's table viewer reads it (artifact-file-preview.md §4.3).

/// A table shows at most this many rows and columns, and says so when the file holds more (§5.2).
const delimitedMaxRows = 5000;
const delimitedMaxCols = 200;

const _candidates = [',', ';', '\t', '|'];

/// How much of the file is looked at to choose a separator.
const _sniffChars = 64 * 1024;

/// The separator a CSV uses: the candidate that splits its first line most often outside quotes, a comma when none does.
String sniffSeparator(String text) {
  final counts = {for (final c in _candidates) c: 0};
  var quoted = false;
  final end = text.length < _sniffChars ? text.length : _sniffChars;
  for (var at = 0; at < end; at++) {
    final char = text[at];
    if (char == '"') {
      quoted = !quoted;
    } else if (!quoted && (char == '\n' || char == '\r')) {
      break;
    } else if (!quoted && counts.containsKey(char)) {
      counts[char] = counts[char]! + 1;
    }
  }
  var best = ',';
  for (final c in _candidates) {
    if (counts[c]! > counts[best]!) best = c;
  }
  return best;
}

/// The rows of a delimited text, each field as written: quotes are removed and doubled quotes joined. Stops after [maxRows].
List<List<String>> parseDelimited(String text, String separator, int maxRows) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var at = 0;
  void endRow() {
    row.add(field.toString());
    // A file's last line break ends its last row; it does not start an empty one.
    if (row.length > 1 || row[0] != '' || at < text.length) rows.add(row);
    row = <String>[];
    field.clear();
  }

  while (at < text.length && rows.length < maxRows) {
    final char = text[at];
    if (char == '"' && field.isEmpty) {
      // A quoted field runs to its closing quote, taking separators and line breaks as text.
      at += 1;
      for (;;) {
        final close = text.indexOf('"', at);
        if (close == -1) {
          field.write(text.substring(at));
          at = text.length;
          break;
        }
        field.write(text.substring(at, close));
        at = close + 1;
        if (at >= text.length || text[at] != '"') break;
        field.write('"');
        at += 1;
      }
    } else if (char == separator) {
      row.add(field.toString());
      field.clear();
      at += 1;
    } else if (char == '\n' || char == '\r') {
      at += char == '\r' && at + 1 < text.length && text[at + 1] == '\n' ? 2 : 1;
      endRow();
    } else {
      field.write(char);
      at += 1;
    }
  }
  if (rows.length < maxRows && (field.isNotEmpty || row.isNotEmpty)) endRow();
  return rows;
}

/// What the table shows of one delimited file.
class DelimitedTable {
  const DelimitedTable({required this.data, required this.cols, required this.moreRows, required this.totalCols});

  /// The rows shown, each as long as the file wrote it.
  final List<List<String>> data;

  /// Columns shown.
  final int cols;

  /// The file holds rows past those shown; how many is not counted, as the console does not count them.
  final bool moreRows;

  /// The widest row among those shown.
  final int totalCols;

  int get rows => data.length;

  /// The field at a position; a short row reads as empty past its end.
  String cell(int row, int col) {
    final r = data[row];
    return col < r.length ? r[col] : '';
  }
}

/// [bytes] as a table: UTF-8 with any byte order mark dropped, split on tabs for a TSV and on the sniffed separator
/// otherwise. [cut] says the bytes are the start of a longer file, whose last row read may be partial.
DelimitedTable readDelimited(Uint8List bytes, {required bool tsv, bool cut = false}) {
  var text = utf8.decode(bytes, allowMalformed: true);
  if (text.startsWith('﻿')) text = text.substring(1);
  // One row past the limit is read, so a file that holds more is known to.
  final parsed = parseDelimited(text, tsv ? '\t' : sniffSeparator(text), delimitedMaxRows + 1);
  final more = parsed.length > delimitedMaxRows || cut;
  if (cut && parsed.length <= delimitedMaxRows && parsed.isNotEmpty) parsed.removeLast();
  final data = parsed.length > delimitedMaxRows ? parsed.sublist(0, delimitedMaxRows) : parsed;
  var widest = 0;
  for (final r in data) {
    if (r.length > widest) widest = r.length;
  }
  return DelimitedTable(
    data: data,
    cols: widest < delimitedMaxCols ? widest : delimitedMaxCols,
    moreRows: more,
    totalCols: widest,
  );
}

/// [readDelimited] off the UI thread for anything but a small file.
Future<DelimitedTable> readDelimitedAsync(Uint8List bytes, {required bool tsv, bool cut = false}) {
  if (bytes.length < 256 * 1024) return Future.value(readDelimited(bytes, tsv: tsv, cut: cut));
  return Isolate.run(() => readDelimited(bytes, tsv: tsv, cut: cut));
}

/// A column's letters: 0 is A, 26 is AA.
String columnName(int index) {
  var name = '';
  for (var n = index; n >= 0; n = n ~/ 26 - 1) {
    name = String.fromCharCode(65 + n % 26) + name;
  }
  return name;
}
