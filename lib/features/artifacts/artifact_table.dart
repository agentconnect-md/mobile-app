import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:two_dimensional_scrollables/two_dimensional_scrollables.dart';

import '../../core/artifacts/delimited.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/icons.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// A delimited file as a read-only table (mobile-artifacts.md §4.5): sticky column letters and row numbers, built
/// lazily in both directions, with the console's line when the file holds more than is shown.
class ArtifactTable extends StatefulWidget {
  const ArtifactTable({super.key, required this.table});
  final DelimitedTable table;
  @override
  State<ArtifactTable> createState() => _ArtifactTableState();
}

/// A column is as wide as its widest sampled field, within these bounds.
const _minColumn = 48.0;
const _maxColumn = 280.0;

/// Rows measured to size the columns.
const _sampleRows = 200;
const _cellPad = 8.0;
const _fontSize = 13.0;

class _ArtifactTableState extends State<ArtifactTable> {
  List<double> _widths = const [];
  double _numberWidth = 0;
  double _rowHeight = 0;
  (DelimitedTable, TextScaler)? _measured;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void didUpdateWidget(ArtifactTable old) {
    super.didUpdateWidget(old);
    _measure();
  }

  TextStyle _cellStyle(BuildContext context) => DefaultTextStyle.of(context).style.merge(
        TextStyle(fontSize: _fontSize, height: 1.3, fontFeatures: const [FontFeature.tabularFigures()]),
      );

  void _measure() {
    final table = widget.table;
    final scaler = MediaQuery.textScalerOf(context);
    if (_measured?.$1 == table && _measured?.$2 == scaler) return;
    _measured = (table, scaler);
    final style = _cellStyle(context);
    final painter = TextPainter(textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1);
    double width(String text) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      return painter.width;
    }

    final sample = math.min(table.rows, _sampleRows);
    _widths = List.generate(table.cols, (col) {
      var longest = columnName(col);
      for (var row = 0; row < sample; row++) {
        final text = table.cell(row, col);
        if (text.length > longest.length) longest = text;
      }
      // Past a few dozen characters a field is cut at the maximum width anyway.
      if (longest.length > 64) longest = longest.substring(0, 64);
      return (width(_oneLine(longest)) + 2 * _cellPad + 1).clamp(_minColumn, _maxColumn).ceilToDouble();
    });
    _numberWidth = math.max(40, width('${table.rows}') + 2 * _cellPad + 1).ceilToDouble();
    painter.text = TextSpan(text: 'Ag', style: style);
    painter.layout();
    _rowHeight = (painter.height + 12).ceilToDouble();
    painter.dispose();
  }

  String? _notice(AppLocalizations l, String locale) {
    final t = widget.table;
    final count = NumberFormat.decimalPattern(locale).format;
    final parts = [
      if (t.moreRows) l.artifactTableRows(count(t.rows)),
      if (t.totalCols > t.cols) l.artifactTableColumns(count(t.cols), count(t.totalCols)),
    ];
    return parts.isEmpty ? null : [...parts, l.artifactTableMore].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = context.pal;
    final table = widget.table;
    final notice = _notice(l, Localizations.localeOf(context).toLanguageTag());
    final Widget body;
    if (table.rows == 0 || table.cols == 0) {
      body = StateView(icon: AppIcons.insertDriveFileOutlined, title: l.artifactTableEmpty);
    } else {
      final style = _cellStyle(context);
      final headStyle = style.copyWith(color: p.secondary, fontWeight: FontWeight.w500);
      final cellStyle = style.copyWith(color: p.ink);
      final line = BorderSide(color: p.hairline);
      body = ColoredBox(
        color: p.surface,
        child: TableView.builder(
          diagonalDragBehavior: DiagonalDragBehavior.weightedEvent,
          pinnedRowCount: 1,
          pinnedColumnCount: 1,
          rowCount: table.rows + 1,
          columnCount: table.cols + 1,
          rowBuilder: (_) => TableSpan(extent: FixedTableSpanExtent(_rowHeight)),
          columnBuilder: (i) => TableSpan(extent: FixedTableSpanExtent(i == 0 ? _numberWidth : _widths[i - 1])),
          cellBuilder: (context, at) {
            final head = at.row == 0 || at.column == 0;
            final text = switch ((at.row, at.column)) {
              (0, 0) => '',
              (0, final c) => columnName(c - 1),
              (final r, 0) => '$r',
              (final r, final c) => _oneLine(table.cell(r - 1, c - 1)),
            };
            return TableViewCell(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: head ? p.sunken : p.surface,
                  border: Border(right: line, bottom: line),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _cellPad),
                  child: Align(
                    alignment: head ? Alignment.center : AlignmentDirectional.centerStart,
                    child: Text(
                      text,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: head ? headStyle : cellStyle,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    return Column(children: [
      if (notice != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: p.amberBg, border: Border(bottom: BorderSide(color: p.hairline))),
          child: Text(notice, style: TextStyle(fontSize: 13, color: p.secondary)),
        ),
      Expanded(child: body),
    ]);
  }
}

/// A field's line breaks as spaces, as a table cell shows it on one line.
String _oneLine(String text) => text.contains(RegExp('[\r\n]')) ? text.replaceAll(RegExp('\r\n|[\r\n]'), ' ') : text;
