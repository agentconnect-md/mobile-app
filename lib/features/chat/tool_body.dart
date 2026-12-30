import 'dart:convert';

import '../../core/api/models.dart';

/// The parts of a tool call's saved body, in the web console's order. [raw] is a body the app can't take apart.
enum ToolPart { input, output, content, raw }

String _value(Object? v) => v is String ? v : const JsonEncoder.withIndent('  ').convert(v);

final _fence = RegExp(r'^\s*(`{3,})[^\n`]*\n([\s\S]*?)\n?\1\s*$');

/// One block of an ACP tool call's `content`: text (without the fence a runtime wraps it in), an edit as − and +
/// lines, or what else it is.
String _block(Object? block) {
  if (block is! Map) return _value(block);
  final b = asMap(block);
  switch (b['type']) {
    case 'diff':
      String lines(String mark, Object? v) =>
          v == null || v == '' ? '' : _value(v).split('\n').map((l) => '$mark $l').join('\n');
      return [asStr(b['path']) ?? '', lines('-', b['oldText']), lines('+', b['newText'])]
          .where((s) => s.isNotEmpty)
          .join('\n');
    case 'terminal':
      // The text a terminal printed comes in the output; the block only names it.
      return '';
    case 'content':
      final inner = b['content'];
      if (inner is! Map) return inner == null ? '' : _value(inner);
      final m = asMap(inner);
      if (m['text'] case final String text) return _fence.firstMatch(text)?.group(2) ?? text;
      // A picture or sound is named, not printed as base64.
      if (m['data'] is String) return '[${asStr(m['mimeType']) ?? asStr(m['type']) ?? ''}]';
      return _value(m);
  }
  return _value(b);
}

/// What a saved tool call was given and what it returned. A runtime puts the result in `rawOutput`, in `content`
/// (Claude Code), or in both; the same text twice shows once.
List<(ToolPart, String)> toolBodyParts(String? body) {
  if (body == null || body.isEmpty) return const [];
  final Object? j;
  try {
    j = jsonDecode(body);
  } catch (_) {
    return [(ToolPart.raw, body)];
  }
  if (j is! Map) return [(ToolPart.raw, body)];
  final m = asMap(j);
  final out = <(ToolPart, String)>[];
  void add(ToolPart part, String text) {
    if (text.trim().isEmpty) return;
    if (part != ToolPart.input && out.any((e) => e.$1 != ToolPart.input && e.$2.trim() == text.trim())) return;
    out.add((part, text));
  }

  if (m['rawInput'] case final input?) add(ToolPart.input, _value(input));
  if (m['rawOutput'] ?? m['output'] ?? m['result'] case final output?) add(ToolPart.output, _value(output));
  switch (m['content']) {
    case final List content:
      add(ToolPart.content, content.map(_block).where((s) => s.isNotEmpty).join('\n'));
    case final String text:
      add(ToolPart.content, text);
  }
  // Nothing to show of a call that is only named; a body of another shape is shown as it is.
  if (out.isEmpty && !m.containsKey('toolCallId') && !m.containsKey('status') && m.isNotEmpty) {
    return [(ToolPart.raw, body)];
  }
  return out;
}
