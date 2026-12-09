import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/workspace.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/sessions/task_widgets.dart';
import 'package:agentconnect/l10n/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';

// Real sockets: no widget tests in this file (they stub every HttpClient).

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

final _now = DateTime(2026, 12, 9, 9);
final _today = DateTime(2026, 12, 9, 15).toUtc().toIso8601String();
final _later = DateTime(2026, 12, 11, 15).toUtc().toIso8601String();
const _parent = {'sessionId': 'conv-1', 'title': 'Release', 'platform': 'webchat', 'channelName': null};

Map<String, Object?> _row({
  String? sessionId,
  String state = 'open',
  bool canStop = true,
  String? kind = 'follow-up',
  Map<String, Object?>? followUp,
}) => {
  'sessionId': sessionId,
  'title': 'Check the release',
  'state': state,
  'startedAt': '2026-12-08T10:00:00.000Z',
  'visible': true,
  'canStop': canStop,
  'parent': _parent,
  'kind': ?kind,
  'followUp': ?followUp,
};

void main() {
  final l = AppLocalizationsEn();

  group('parsing', () {
    test('a reminder reads its follow-up, its conversation and how it is ended', () {
      final t = AgentTask.fromJson(
        _row(
          followUp: {
            'id': 'fu-1',
            'status': 'waiting',
            'nextCheck': _today,
            'once': 'remind',
            'doneWhen': null,
            'recentChecks': [],
          },
        ),
      );
      expect(t.kind, 'follow-up');
      expect(t.followUp!.id, 'fu-1');
      expect(t.followUp!.reminder, isTrue);
      expect(t.followUp!.nextCheck!.isAtSameMomentAs(DateTime.parse(_today)), isTrue);
      expect(t.parentSessionId, 'conv-1');
      // Waiting is not running.
      expect(t.running, isFalse);
      // No session: ended by its own id under its conversation.
      expect(t.endsByFollowUpId, isTrue);
      expect(t.stoppable, isTrue);
    });

    test('a follow-up runs only while it checks', () {
      AgentTask of(String status) => AgentTask.fromJson(
        _row(sessionId: 's2', followUp: {'id': 'fu-2', 'status': status, 'nextCheck': null, 'recentChecks': []}),
      );
      expect(of('checking').running, isTrue);
      for (final status in ['waiting', 'paused', 'done', 'stopped']) {
        expect(of(status).running, isFalse, reason: status);
      }
      // With a session it is stopped by that session, as the console does.
      expect(of('checking').endsByFollowUpId, isFalse);
      expect(of('checking').stoppable, isTrue);
    });

    test('Stop follows the server\'s canStop and needs something to stop by', () {
      final noPermission = AgentTask.fromJson(
        _row(canStop: false, followUp: {'id': 'fu-1', 'status': 'waiting', 'recentChecks': []}),
      );
      expect(noPermission.stoppable, isFalse);
      // A daemon that does not send the follow-up's id: nothing to end it by.
      final noId = AgentTask.fromJson(_row(followUp: {'status': 'waiting', 'recentChecks': []}));
      expect(noId.stoppable, isFalse);
      final ended = AgentTask.fromJson(
        _row(state: 'done', followUp: {'id': 'fu-1', 'status': 'stopped', 'recentChecks': []}),
      );
      expect(ended.stoppable, isFalse);
    });

    test('rows from an older server, without kind, read as before', () {
      final t = AgentTask.fromJson({'sessionId': 's1', 'title': 'Build', 'state': 'open', 'canStop': true});
      expect(t.kind, isNull);
      expect(t.followUp, isNull);
      expect(t.running, isTrue);
      expect(t.stoppable, isTrue);
      expect(taskStateLabel(l, t), 'Running');
      // An open task without a session was never stoppable, and still is not.
      final hidden = AgentTask.fromJson({'title': 'Build', 'state': 'open', 'canStop': true});
      expect(hidden.stoppable, isFalse);
      // A followUp on a row that is not a follow-up is ignored.
      final other = AgentTask.fromJson(_row(sessionId: 's1', kind: 'delegated', followUp: {'status': 'waiting'}));
      expect(other.followUp, isNull);
      expect(other.running, isTrue);
    });

    test('a follow-up ended here reads as stopped with nothing to stop', () {
      final t = AgentTask.fromJson(
        _row(followUp: {'id': 'fu-1', 'status': 'waiting', 'nextCheck': _today, 'once': 'do', 'recentChecks': []}),
      );
      final e = t.ended();
      expect(e.followUp!.status, 'stopped');
      expect(e.stoppable, isFalse);
      expect(e.running, isFalse);
      expect(taskMeta(l, e, now: _now), 'Stopped');
    });
  });

  group('labels', () {
    // DateFormat puts a narrow no-break space before AM / PM.
    String meta(Map<String, Object?> followUp) =>
        taskMeta(l, AgentTask.fromJson(_row(followUp: followUp)), now: _now).replaceAll('\u202f', ' ');

    test('a reminder says so and when it posts', () {
      expect(
        meta({'id': 'f', 'status': 'waiting', 'nextCheck': _today, 'once': 'remind', 'recentChecks': []}),
        'Reminder · Posts 3:00 PM',
      );
    });

    test('one that comes back once says when, with the date when not today', () {
      expect(
        meta({'id': 'f', 'status': 'waiting', 'nextCheck': _later, 'once': 'do', 'recentChecks': []}),
        'Comes back Dec 11, 3:00 PM',
      );
    });

    test('a watched follow-up names its next check and its last one', () {
      expect(
        meta({
          'id': 'f',
          'status': 'waiting',
          'nextCheck': _today,
          'recentChecks': [
            {'at': DateTime(2026, 12, 9, 8, 30).toUtc().toIso8601String(), 'observation': 'CI red', 'reported': false},
          ],
        }),
        'Next check 3:00 PM · last 8:30 AM',
      );
    });

    test('without a time, or once it checks or ends, its status', () {
      expect(meta({'id': 'f', 'status': 'waiting', 'nextCheck': null, 'recentChecks': []}), 'Waiting');
      expect(meta({'id': 'f', 'status': 'checking', 'nextCheck': _today, 'recentChecks': []}), 'Checking');
      expect(meta({'id': 'f', 'status': 'paused', 'recentChecks': []}), 'Paused');
      expect(meta({'id': 'f', 'status': 'done', 'once': 'remind', 'recentChecks': []}), 'Reminder · Done');
      expect(
        meta({'id': 'f', 'status': 'waiting', 'gettingToKnow': true, 'recentChecks': []}),
        'Getting to know · Waiting',
      );
    });

    test('the state label is the follow-up\'s status, not Running', () {
      final t = AgentTask.fromJson(_row(followUp: {'id': 'f', 'status': 'waiting', 'recentChecks': []}));
      expect(taskStateLabel(l, t), 'Waiting');
    });
  });

  group('stopping', () {
    late HttpServer server;
    final calls = <(String, Map<String, dynamic>)>[];
    var result = 'stopped';

    setUp(() async {
      calls.clear();
      result = 'stopped';
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final text = await utf8.decoder.bind(req).join();
        calls.add(('${req.method} ${req.uri.path}', text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>));
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'result': result}));
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    ApiClient client() => ApiClient('http://127.0.0.1:${server.port}/v1', _Tokens());

    test('a reminder is ended through the follow-ups route with its conversation', () async {
      final t = AgentTask.fromJson(
        _row(followUp: {'id': 'fu 1', 'status': 'waiting', 'nextCheck': _today, 'once': 'remind', 'recentChecks': []}),
      );
      expect(await client().stopTaskRow('o', 'a1', t), isTrue);
      expect(calls.single.$1, 'POST /v1/orgs/o/agents/a1/assistant/follow-ups/fu%201/stop');
      expect(calls.single.$2, {'parentSessionId': 'conv-1'});
    });

    test('one that had already ended answers not_running', () async {
      result = 'not_running';
      final t = AgentTask.fromJson(_row(followUp: {'id': 'fu-1', 'status': 'waiting', 'recentChecks': []}));
      expect(await client().stopTaskRow('o', 'a1', t), isFalse);
    });

    test('a follow-up with a session, and any other task, stop by that session', () async {
      final f = AgentTask.fromJson(
        _row(sessionId: 's2', followUp: {'id': 'fu-2', 'status': 'checking', 'recentChecks': []}),
      );
      await client().stopTaskRow('o', 'a1', f);
      final old = AgentTask.fromJson({'sessionId': 's3', 'title': 'Build', 'state': 'open', 'canStop': true});
      await client().stopTaskRow('o', 'a1', old);
      expect(calls.map((c) => c.$1), [
        'POST /v1/orgs/o/agents/a1/assistant/subsessions/s2/stop',
        'POST /v1/orgs/o/agents/a1/assistant/subsessions/s3/stop',
      ]);
    });
  });
}
