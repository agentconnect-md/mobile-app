import 'dart:convert';

import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/message_markdown.dart';
import 'package:agentconnect/features/chat/tool_body.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// What an opened step shows, and a person's own message as Markdown.

String _body(Map<String, Object?> m) => jsonEncode({'toolCallId': 't1', 'status': 'completed', ...m});
Map<String, Object?> _text(String s) => {
      'type': 'content',
      'content': {'type': 'text', 'text': s}
    };

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  test('Claude Code puts what a command printed in content', () {
    expect(
        toolBodyParts(_body({
          'rawInput': {'command': 'echo hi'},
          'content': [_text('```console\nhi\nthere\n```')],
        })),
        [(ToolPart.input, '{\n  "command": "echo hi"\n}'), (ToolPart.content, 'hi\nthere')]);
  });

  test('output, edits and pictures', () {
    expect(toolBodyParts(_body({'rawOutput': 'done', 'content': [_text('done')]})), [(ToolPart.output, 'done')]);
    expect(
        toolBodyParts(_body({
          'content': [
            {'type': 'diff', 'path': 'a.txt', 'oldText': 'one', 'newText': 'two\nthree'},
            {'type': 'terminal', 'terminalId': 'x'},
            {'type': 'content', 'content': {'type': 'image', 'mimeType': 'image/png', 'data': 'AAAA'}},
          ]
        })),
        [(ToolPart.content, 'a.txt\n- one\n+ two\n+ three\n[image/png]')]);
  });

  test('anything else stays readable', () {
    expect(toolBodyParts(null), isEmpty);
    expect(toolBodyParts(_body({})), isEmpty);
    expect(toolBodyParts('{"cut off'), [(ToolPart.raw, '{"cut off')]);
    expect(toolBodyParts('{"odd":1}'), [(ToolPart.raw, '{"odd":1}')]);
    expect(toolBodyParts(_body({'content': 'done'})), [(ToolPart.content, 'done')]);
    expect(toolBodyParts(_body({'content': 'text', 'rawOutput': false})),
        [(ToolPart.output, 'false'), (ToolPart.content, 'text')]);
  });

  testWidgets('an opened step shows the input and what came back', (tester) async {
    final long = 'x' * 1300;
    await tester.pumpWidget(_host(ToolGroup(tools: [
      ToolEntry(
          title: 'echo finished',
          body: _body({'rawInput': {'command': 'echo finished'}, 'content': [_text('finished-one $long')]})),
    ])));
    await tester.tap(find.text('Ran 1 command'));
    await tester.pump();
    expect(find.text('Input'), findsOneWidget);
    expect(find.text('Content'), findsOneWidget);
    expect(find.textContaining('finished-one'), findsOneWidget);
    expect(find.text('finished-one $long'), findsNothing);
    await tester.ensureVisible(find.text('Show full'));
    await tester.tap(find.text('Show full'));
    await tester.pump();
    expect(find.text('finished-one $long'), findsOneWidget);
  });

  testWidgets("a person's own message is formatted like a reply", (tester) async {
    await tester.pumpWidget(
        _host(const EntryView(entry: UserEntry('**Bold** and\n\n- one\n- two', 'Me'), agent: null)));
    expect(find.byType(MessageMarkdown), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
  });
}
