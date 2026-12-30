import 'dart:convert';
import 'dart:typed_data';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/features/meetings/meeting_transcript_view.dart';
import 'package:flutter_test/flutter_test.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show artifactJson, id, revisionJson;

// Fakes for the meeting tests: notes and transcripts answered from memory, in the shapes the server's DTOs give.

const meetingId = '7f0c9d1e-2b3a-4c5d-8e6f-1a2b3c4d5e6f';
const meetingStart = '2026-12-29T09:00:00.000Z';

const transcriptSegments = <Object?>[
  {'startMs': 0, 'endMs': 4200, 'speaker': 'Dana', 'text': 'Morning, everyone. Shall we start with the launch?'},
  {'startMs': 5000, 'endMs': 9000, 'text': 'The billing change is ready to go out.'},
  {'startMs': 60000, 'endMs': 180000, 'gap': 'audio_lost'},
  {'startMs': 200000, 'endMs': 200000, 'speaker': 'Kim', 'text': 'https://example.test/runbook', 'chat': true},
];

Map<String, Object?> notesRow(String artifactId, String title, {String kind = 'meeting'}) => {
      'artifactId': artifactId,
      'title': title,
      'agentId': 'a-1',
      'integrationId': null,
      'conversationId': meetingId,
      'kind': kind,
      'meetingId': meetingId,
      'latestRevision': 3,
      'writtenAt': '2026-12-29T10:00:00.000Z',
    };

/// The artifact routes plus notes and transcripts. Every request's method, path and query is in [asked].
class FakeMeetingApi extends FakeArtifactApi {
  /// `meetingService` in runtime-config; null leaves it out, as an older server does.
  bool? meetings = true;

  /// The notes pages by cursor ('' the first).
  Map<String, Map<String, Object?>> notes = {
    '': {
      'notes': [notesRow(id, 'Launch review')],
      'nextCursor': null,
    },
  };

  /// What the transcript route answers, in turn; the last one stays. An [ApiException] is thrown, a [FakeLive] gives
  /// its link of that moment.
  List<Object> transcript = [
    {'meetingId': meetingId, 'startedAt': meetingStart, 'url': 'https://meet.example.test/f/1?sig=a'},
  ];

  /// What the recording route answers; an [ApiException] is thrown.
  Object recording = {'meetingId': meetingId, 'state': 'ended', 'endedAt': '2026-12-29T10:00:00.000Z', 'files': <Object?>[]};

  /// The artifact's `notesSource`.
  Map<String, Object?>? notesSource = {'agentId': 'a-1', 'integrationId': null, 'kind': 'meeting', 'meetingId': meetingId};
  final asked = <(String, String, Map<String, Object?>)>[];

  Iterable<String> get askedPaths => asked.map((a) => a.$2);

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    asked.add((method, path, {...?query}));
    if (path == '/runtime-config') {
      return {
        'artifacts': {'enabled': true, 'contentDomain': 'c.example.test'},
        if (meetings != null) 'meetingService': {'enabled': meetings},
      };
    }
    if (path == '/orgs/org/notes') return notes[query?['cursor'] ?? ''];
    if (path == '/orgs/org/meetings/$meetingId/transcript') {
      final answer = transcript.length > 1 ? transcript.removeAt(0) : transcript.first;
      if (answer is Exception) throw answer;
      return answer is FakeLive ? answer.link : answer;
    }
    if (path == '/orgs/org/meetings/$meetingId/recording') {
      final answer = recording;
      if (answer is Exception) throw answer;
      return answer;
    }
    if (path == '/orgs/org/artifacts') return {'artifacts': <Object?>[], 'nextCursor': null};
    if (path == '/orgs/org/artifacts/$id') {
      const yes = {'rename': true, 'changeAudience': true, 'sharePublic': true, 'revokeShares': true, 'delete': true, 'restore': true};
      return {
        ...artifactJson(latest: latest, kept: kept),
        'title': 'Launch review',
        // More than the server grants on notes, so what is missing in the app is the app's own doing.
        'permissions': yes,
        'originSessionVisible': true,
        'notes': notesSource != null,
        'notesSource': notesSource,
        'revisions': [for (final n in kept) revisionJson(n, entry: 'notes.md')],
      };
    }
    return super.request(method, path, query: query, body: body);
  }
}

/// Signed files from memory: [answers] by URL, bytes or an error to throw.
class FakeSignedFetch extends SignedFetch {
  FakeSignedFetch(this.answers);
  factory FakeSignedFetch.transcript([List<Object?> segments = transcriptSegments]) =>
      FakeSignedFetch({'https://meet.example.test/f/1?sig=a': {'meetingId': meetingId, 'version': 1, 'segments': segments}});
  final Map<String, Object> answers;
  final fetched = <String>[];

  @override
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async {
    fetched.add('$url');
    final a = answers['$url'];
    if (a is Exception) throw a;
    if (a == null) throw SignedFetchException(403);
    return (bytes: utf8.encode(jsonEncode(a)), truncated: false);
  }
}

/// A growing transcript as the meeting service answers it: the lines after `after`, 500 at a time, and [over] once the
/// notetaker has left. [failure] is thrown instead while set; a link signed with another [sig] answers 403.
class FakeLive extends SignedFetch {
  FakeLive([Iterable<Map<String, Object?>> lines = const []]) : lines = [...lines];
  final List<Map<String, Object?>> lines;
  List<Object?>? finished;
  bool over = false;
  Exception? failure;
  String sig = 'a';

  /// The `after` of each read of the lines, and the reads of the final file.
  final asked = <int>[];
  int files = 0;

  Map<String, Object?> get link => {
        'meetingId': meetingId,
        'startedAt': meetingStart,
        if (finished != null) 'url': 'https://meet.example.test/f/1?sig=$sig' else 'live': {
          'url': 'https://meet.example.test/live/1?exp=1&sig=$sig',
          'expiresAt': '2026-12-29T09:15:00.000Z',
        },
      };

  void say(String text, {String speaker = 'Dana', int? at}) {
    final seq = lines.length + 1;
    final ms = at ?? seq * 1000;
    lines.add({'seq': seq, 'startMs': ms, 'endMs': ms + 900, 'speaker': speaker, 'text': text});
  }

  @override
  Future<({Uint8List bytes, bool truncated})> head(Uri url, int max) async {
    final file = url.path.startsWith('/f/');
    final after = int.parse(url.queryParameters['after'] ?? '0');
    file ? files++ : asked.add(after);
    if (failure != null) throw failure!;
    if (url.queryParameters['sig'] != sig) throw SignedFetchException(403);
    if (!file && finished != null) throw SignedFetchException(410);
    final page = lines.where((l) => (l['seq']! as int) > after).take(500).toList();
    final body = file
        ? {'segments': finished}
        : {'startedAt': meetingStart, 'over': over, 'segments': page, 'next': page.isEmpty ? after : page.last['seq']};
    return (bytes: utf8.encode(jsonEncode(body)), truncated: false);
  }
}

Finder inTranscript(Finder f) => find.descendant(of: find.byType(MeetingTranscriptView), matching: f);

const agentId = 'a-1';

/// One of an agent's meetings as `GET /agents/{id}/meetings` lists it.
Map<String, Object?> meetingRow({
  String id = meetingId,
  String session = 's-1',
  String state = 'in_call',
  Map<String, Object?> more = const {},
}) =>
    {
      'meetingId': id,
      'sessionId': session,
      'state': state,
      'code': 'abc-defg-hij',
      'record': 'audio',
      'canLeave': state != 'ended' && state != 'failed',
      'createdAt': '2026-12-29T09:00:00.000Z',
      ...more,
    };

/// The agent's meeting routes on top of [FakeMeetingApi]: what each answers is set by the test, an [Exception] is
/// thrown, and every POST is in [sent].
class FakeJoinApi extends FakeMeetingApi {
  Object integration = {
    'integration': {'addedAt': '2026-12-01T00:00:00.000Z'},
    'included': true,
  };

  /// The list's answer; a test changes it as the meeting goes on.
  Object list = {'meetings': <Object?>[]};
  Object? sessionAnswer = {'meeting': null};
  Object joinAnswer = {'meetingId': meetingId, 'sessionId': 's-new', 'state': 'joining', 'record': 'audio'};
  Object leaveAnswer = {'state': 'in_call', 'reached': true};

  /// A switch's answer; null says what was asked.
  Object? switchAnswer;

  /// Held until completed, to look at the moment in between.
  Future<void>? hold;
  final sent = <(String, Object?)>[];

  int get lists => askedPaths.where((p) => p == '/orgs/org/agents/$agentId/meetings').length - joins;
  int get joins => sent.where((s) => s.$1 == '/orgs/org/agents/$agentId/meetings').length;

  Object? _give(Object? answer) => answer is Exception ? throw answer : answer;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (method == 'POST') {
      asked.add((method, path, {}));
      sent.add((path, body));
      await hold;
      if (path.endsWith('/leave')) return _give(leaveAnswer);
      if (path.endsWith('/audio') || path.endsWith('/screen')) return _give(switchAnswer ?? {'on': (body! as Map)['on']});
      return _give(joinAnswer);
    }
    if (path.endsWith('/meeting-integration')) {
      asked.add((method, path, {}));
      return _give(integration);
    }
    if (path == '/orgs/org/agents/$agentId/meetings') {
      asked.add((method, path, {}));
      return _give(list);
    }
    if (path.startsWith('/orgs/org/sessions/') && path.endsWith('/meeting')) {
      asked.add((method, path, {}));
      return _give(sessionAnswer);
    }
    return super.request(method, path, query: query, body: body);
  }
}
