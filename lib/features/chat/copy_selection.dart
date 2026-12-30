import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Text that is copied as it reads: what a person selects across several texts keeps its lines. Flutter's own
/// selection joins the texts of a selection with nothing between them.
///
/// Texts on one line are joined by a tab when they stand apart (table cells), or by a space after a list's bullet.
/// A text below another starts [lineBreak].
class CopyLines extends StatefulWidget {
  const CopyLines({super.key, required this.child, this.lineBreak = '\n'});
  final Widget child;
  final String lineBreak;

  @override
  State<CopyLines> createState() => _CopyLinesState();
}

class _CopyLinesState extends State<CopyLines> {
  late final _delegate = _CopyLinesDelegate(widget.lineBreak);

  @override
  void didUpdateWidget(CopyLines old) {
    super.didUpdateWidget(old);
    _delegate.lineBreak = widget.lineBreak;
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionContainer(delegate: _delegate, child: widget.child);
}

class _CopyLinesDelegate extends StaticSelectionContainerDelegate {
  _CopyLinesDelegate(this.lineBreak);
  String lineBreak;

  static final _bullet = RegExp(r'^(?:•|\d+\.)$');

  @override
  SelectedContent? getSelectedContent() {
    final out = StringBuffer();
    Rect? last;
    var lastText = '';
    for (final s in selectables) {
      final text = s.getSelectedContent()?.plainText;
      if (text == null || text.isEmpty) continue;
      final at = _place(s);
      if (last != null && at != null) out.write(_between(last, lastText, at));
      out.write(text);
      last = at ?? last;
      lastText = text;
    }
    return out.isEmpty ? null : SelectedContent(plainText: out.toString());
  }

  String _between(Rect a, String text, Rect b) {
    // Less than half a line of overlap is the line below.
    final overlap = (a.bottom < b.bottom ? a.bottom : b.bottom) - (a.top > b.top ? a.top : b.top);
    final height = a.height < b.height ? a.height : b.height;
    if (overlap < height / 2) return text.endsWith('\n') ? '' : lineBreak;
    if (_bullet.hasMatch(text.trim())) return ' ';
    return b.left - a.right >= 8 ? '\t' : '';
  }

  static Rect? _place(Selectable s) {
    final boxes = s.boundingBoxes;
    if (boxes.isEmpty) return null;
    return MatrixUtils.transformRect(s.getTransformTo(null), boxes.reduce((a, b) => a.expandToInclude(b)));
  }
}
