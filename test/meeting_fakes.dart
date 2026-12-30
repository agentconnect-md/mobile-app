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

  /// What the transcript route answers, in turn; the last one stays. An [ApiException] is thrown.
  List<Object> transcript = [
    {'meetingId': meetingId, 'startedAt': meetingStart, 'url': 'https://meet.example.test/f/1?sig=a'},
  ];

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

Finder inTranscript(Finder f) => find.descendant(of: find.byType(MeetingTranscriptView), matching: f);
