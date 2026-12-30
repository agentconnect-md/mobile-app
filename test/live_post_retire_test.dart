import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/features/chat/bubbles.dart';
import 'package:agentconnect/features/chat/chat_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';

class _Api extends FakeArtifactApi {
  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async =>
      throw ApiException(404);
}

String _post(String thread, String id, String text) => jsonEncode({
      'type': 'post',
      'initiator': 'agent',
      'post': {
        'postId': id,
        'conversationId': 'room',
        'author': {'kind': 'agent', 'agentId': 'peer'},
        'text': text,
        'thread': thread,
      },
    });

/// A post another agent sends to a thread is drawn live until the saved transcript takes over. In a long thread its
/// saved row is soon older than the newest page, so it must go without that row (agentconnect #4938).
void main() {
  /// The newest page: [from] and [to] are the first and last seq on it.
  List<Entry> page(int from, int to) => [
        for (var seq = from; seq <= to; seq++)
          seq.isOdd ? UserEntry('Question $seq', 'Sam', seq: seq) : AgentEntry('Answer $seq', seq: seq),
      ];

  Future<void> render(WidgetTester tester, FakeArtifactApp app, List<Entry> header) async {
    await tester.pumpWidget(wrapArtifactApp(
      app,
      Scaffold(
        body: ChatView(
          agentId: 'agent',
          agentName: 'Agent',
          agent: null,
          sessionId: 'parent',
          conversationId: 'room',
          thread: 'root',
          header: header,
          attachOnOpen: true,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('goes once the thread is quiet, though its row is not on the newest page', (tester) async {
    final app = FakeArtifactApp(_Api());
    await render(tester, app, page(1, 6));
    final chat = tester.widget<EntryView>(find.byType(EntryView).first).chat!..debugConnect((_) {});
    chat.debugFrame(_post('root', 'p-7', 'An earlier post'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('An earlier post', findRichText: true), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await render(tester, app, page(101, 106));
    expect(find.text('An earlier post', findRichText: true), findsNothing);
    expect(find.text('Answer 106', findRichText: true), findsOneWidget);
  });

  testWidgets('goes while other threads of the conversation stay active', (tester) async {
    final app = FakeArtifactApp(_Api());
    await render(tester, app, page(1, 6));
    final chat = tester.widget<EntryView>(find.byType(EntryView).first).chat!..debugConnect((_) {});
    chat.debugFrame(_post('root', 'p-7', 'An earlier post'));
    await tester.pump();

    for (var n = 0; n < 10; n++) {
      await tester.pump(const Duration(seconds: 1));
      chat.debugFrame(_post('other', 'other-$n', 'Elsewhere $n'));
      chat.debugFrame(jsonEncode({
        'type': 'prompt_suggestion',
        'suggestion': {'conversationId': 'room', 'agentId': 'peer', 'text': 'Next?', 'thread': 'other'},
      }));
    }
    await render(tester, app, page(101, 106));
    expect(find.text('An earlier post', findRichText: true), findsNothing);
    expect(find.text('Question 105'), findsOneWidget);
    expect(find.text('Answer 106', findRichText: true), findsOneWidget);
    expect(find.textContaining('Elsewhere', findRichText: true), findsNothing);
  });
}
