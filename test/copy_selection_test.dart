import 'package:agentconnect/features/chat/message_markdown.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Text selected in a message is copied with its lines, as the browser copies it.

const _message = '''
# Release notes 发布说明

This is a **long** paragraph with `code` and a [link](https://x.test).
Its second line.

- one
- two
  - inner

1. first
2. second

> quoted

| Day | Count |
| --- | --- |
| Mon | 3 |
| Tue | 5 |

```dart
final a = 1;
final b = 2;
```

The end.''';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('Select All and Copy keep every line (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
          return null;
        });
        await tester.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: SingleChildScrollView(child: SizedBox(width: 280, child: MessageMarkdown(_message)))),
        ));
        final region = tester.state<SelectableRegionState>(find.byType(SelectableRegion).first);
        await tester.longPressAt(tester.getTopLeft(find.textContaining('This is a', findRichText: true)) + const Offset(8, 8));
        region.selectAll(SelectionChangedCause.toolbar);
        await tester.pump();
        await tester.pumpAndSettle();
        region.contextMenuButtonItems.firstWhere((b) => b.type == ContextMenuButtonType.copy).onPressed!();
        await tester.pump();
        expect(
            copied,
            'Release notes 发布说明\n\n'
            'This is a long paragraph with code and a link.\nIts second line.\n\n'
            '• one\n• two\n• inner\n\n'
            '1. first\n2. second\n\n'
            'quoted\n\n'
            'Day\tCount\nMon\t3\nTue\t5\n\n'
            'final a = 1;\nfinal b = 2;\n\n'
            'The end.');
        await tester.pump(const Duration(seconds: 1));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
