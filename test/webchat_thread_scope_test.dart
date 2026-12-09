import 'dart:convert';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/core/webchat/frames.dart';
import 'package:flutter_test/flutter_test.dart';

// Stop, the open probe and prompt suggestions in a coordinator conversation
// name the thread they are for (`webchat-thread-scope-v1`), so the root and a
// task's thread don't act on each other's turns.

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 'x';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

const _agent = '3e1c8d93-0dd4-46d1-8603-e70dc1a7293f';
const _root = '0b6f9c51-2d4e-4f3a-9a8b-1c2d3e4f5a6b';
const _other = '9d8c7b6a-5f4e-4d3c-8b2a-1f0e9d8c7b6a';

ChatController _chat(List<Map<String, dynamic>> sent, {String? thread, bool anyThread = false}) => ChatController(
      client: ApiClient('https://api.example.test/v1', _NoTokens()),
      orgId: 'o',
      agentId: _agent,
      conversationId: anyThread ? null : 'c',
      sessionId: anyThread ? 'task-session' : null,
      thread: thread,
      anyThread: anyThread,
    )..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));

String _ready({bool scoped = true}) => jsonEncode({
      'type': 'ready',
      'conversationId': 'c',
      'agentId': _agent,
      'features': [webchatThreadsFeature, if (scoped) webchatThreadScopeFeature],
    });

String _suggestion(String? text, {String? thread}) => jsonEncode({
      'type': 'prompt_suggestion',
      'suggestion': {'conversationId': 'c', 'agentId': _agent, 'text': text, 'thread': ?thread},
    });

Map<String, dynamic> _last(List<Map<String, dynamic>> sent, String type) => sent.lastWhere((m) => m['type'] == type);

void main() {
  group('Stop', () {
    test("at the conversation's root stops only the root's turn", () {
      final sent = <Map<String, dynamic>>[];
      _chat(sent)
        ..debugFrame(_ready())
        ..cancel();
      final f = _last(sent, 'cancel');
      expect(f, {'type': 'cancel', 'thread': null});
      expect(f.containsKey('thread'), isTrue, reason: 'null names the root; absent would mean any turn');
    });

    test('in a thread stops only that thread', () {
      final sent = <Map<String, dynamic>>[];
      _chat(sent, thread: _root)
        ..debugFrame(_ready())
        ..cancel();
      expect(_last(sent, 'cancel'), {'type': 'cancel', 'thread': _root});
    });

    test("on a task's own continuation stays unscoped: only the task's turns run there", () {
      final sent = <Map<String, dynamic>>[];
      _chat(sent, thread: _root, anyThread: true)
        ..debugFrame(_ready())
        ..cancel();
      expect(_last(sent, 'cancel'), {'type': 'cancel'});
    });

    test('without the feature it is the bare cancel it was', () {
      final sent = <Map<String, dynamic>>[];
      _chat(sent)
        ..debugFrame(_ready(scoped: false))
        ..cancel();
      expect(_last(sent, 'cancel'), {'type': 'cancel'});
      final inThread = <Map<String, dynamic>>[];
      _chat(inThread, thread: _root)
        ..debugFrame(_ready(scoped: false))
        ..cancel();
      expect(_last(inThread, 'cancel'), {'type': 'cancel'});
    });
  });

  group('the open probe', () {
    test("asks for the root's stream only, so a task's turn doesn't make the composer busy", () {
      final sent = <Map<String, dynamic>>[];
      final c = _chat(sent)..attachOnReady = true;
      c.debugFrame(_ready());
      expect(_last(sent, 'attach'), {'type': 'attach', 'agentId': _agent, 'thread': null});
      // The daemon finds nothing at the root, though a task streams in a thread.
      c.debugFrame(jsonEncode({
        'type': 'attached',
        'ack': {'accepted': false, 'agentId': _agent, 'reason': 'stream_not_found'},
      }));
      expect(c.busy, isFalse);
    });

    test('without the feature asks as before', () {
      final sent = <Map<String, dynamic>>[];
      _chat(sent)
        ..attachOnReady = true
        ..debugFrame(_ready(scoped: false));
      expect(_last(sent, 'attach'), {'type': 'attach', 'agentId': _agent});
    });
  });

  group('prompt suggestions', () {
    test("a task's suggestion stays out of the root composer", () {
      final c = _chat([])..debugFrame(_ready());
      c.debugFrame(_suggestion('Merge the PR', thread: _root));
      expect(c.suggestion, isNull);
      c.debugFrame(_suggestion('Run the tests'));
      expect(c.suggestion, 'Run the tests');
      // A task clearing its own suggestion leaves the root's.
      c.debugFrame(_suggestion(null, thread: _root));
      expect(c.suggestion, 'Run the tests');
    });

    test("a thread's composer shows only its own thread's", () {
      final c = _chat([], thread: _root)..debugFrame(_ready());
      c.debugFrame(_suggestion('Run the tests'));
      expect(c.suggestion, isNull, reason: "the coordinator's is the root's");
      c.debugFrame(_suggestion('Elsewhere', thread: _other));
      expect(c.suggestion, isNull);
      c.debugFrame(_suggestion('Merge the PR', thread: _root));
      expect(c.suggestion, 'Merge the PR');
    });

    test("a task's own continuation shows what reaches it", () {
      final c = _chat([], thread: _root, anyThread: true)..debugFrame(_ready());
      c.debugFrame(_suggestion('Merge the PR', thread: _root));
      expect(c.suggestion, 'Merge the PR');
    });

    test('the frame keeps its thread', () {
      final f = decodeFrame(_suggestion('Merge the PR', thread: _root)) as PromptSuggestionFrame;
      expect((f.text, f.thread), ('Merge the PR', _root));
      expect((decodeFrame(_suggestion('x')) as PromptSuggestionFrame).thread, isNull);
    });
  });
}
