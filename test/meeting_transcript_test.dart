import 'dart:convert';
import 'dart:io';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/api/meetings.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/artifacts/files.dart';
import 'package:agentconnect/core/meetings/transcript.dart';
import 'package:flutter_test/flutter_test.dart';

import 'meeting_fakes.dart';

void main() {
  final start = DateTime.parse(meetingStart);
  tearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));

  test('the transcript is laid out in time order, with gaps, chat and unknown speakers', () {
    final items = transcriptTimeline(start, transcriptSegments);
    expect(items.map((i) => i.runtimeType), [TranscriptDay, TranscriptLine, TranscriptLine, TranscriptGap, TranscriptLine]);
    final first = items[1] as TranscriptLine;
    expect((first.speaker, first.text, first.chat), ('Dana', 'Morning, everyone. Shall we start with the launch?', false));
    expect(first.at, start.toLocal());
    expect((items[2] as TranscriptLine).speaker, isNull);
    final gap = items[3] as TranscriptGap;
    expect(gap.until.difference(gap.at), const Duration(minutes: 2));
    expect((items[4] as TranscriptLine).chat, isTrue);
  });

  test('entries that cannot be placed or say nothing are left out; a gap goes ahead of a line at its instant', () {
    final items = transcriptTimeline(start, [
      {'startMs': 1000, 'speaker': 'Kim', 'text': 'second'},
      {'startMs': 1000, 'text': 'third', 'something': 'new'},
      {'startMs': 1000, 'gap': 'x'},
      {'startMs': 0, 'text': 'first'},
      {'startMs': 2000, 'text': '   '},
      {'startMs': 'soon', 'text': 'no time'},
      {'text': 'no time either'},
      'not an entry',
      null,
    ]);
    expect(items.whereType<TranscriptLine>().map((l) => l.text), ['first', 'second', 'third']);
    expect(items.indexWhere((i) => i is TranscriptGap), 2);
    final gap = items[2] as TranscriptGap;
    expect(gap.until, gap.at, reason: 'without an end it is a moment');
  });

  test('a meeting past midnight starts a new day', () {
    final night = DateTime(2026, 12, 29, 23, 59);
    final items = transcriptTimeline(night, [
      {'startMs': 0, 'text': 'late'},
      {'startMs': 120000, 'text': 'later'},
    ]);
    expect(items.whereType<TranscriptDay>().map((d) => d.at), [DateTime(2026, 12, 29), DateTime(2026, 12, 30)]);
  });

  group('reading it', () {
    late FakeMeetingApi api;
    setUp(() => api = FakeMeetingApi());
    MeetingTranscript of(SignedFetch f) => MeetingTranscript(client: api, org: 'org', meetingId: meetingId, fetch: f);
    Map<String, Object?> link(String sig) =>
        {'startedAt': meetingStart, 'url': 'https://meet.example.test/f/1?sig=$sig'};

    test('an expired link is renewed once', () async {
      api.transcript = [link('old'), link('a')];
      final fetch = FakeSignedFetch.transcript();
      final t = of(fetch);
      await t.load();
      expect(t.state, TranscriptState.ready);
      expect(fetch.fetched, ['https://meet.example.test/f/1?sig=old', 'https://meet.example.test/f/1?sig=a']);
    });

    test('a link refused twice is a failure, not a loop', () async {
      api.transcript = [link('old')];
      final fetch = FakeSignedFetch({});
      final t = of(fetch);
      await t.load();
      expect(t.state, TranscriptState.failed);
      expect(fetch.fetched, hasLength(2));
    });

    test('what each answer means', () async {
      Future<TranscriptState> state(Object answer, [SignedFetch? fetch]) async {
        api.transcript = [answer];
        final t = of(fetch ?? FakeSignedFetch.transcript());
        await t.load();
        return t.state;
      }

      expect(await state(ApiException(410)), TranscriptState.deleted);
      expect(await state(ApiException(404)), TranscriptState.hidden);
      expect(await state(ApiException(503)), TranscriptState.failed);
      expect(await state(NetworkException()), TranscriptState.failed);
      expect(await state({'meetingId': meetingId}), TranscriptState.failed);
      expect(await state({'startedAt': meetingStart, 'live': {'url': null}}), TranscriptState.growing);
      expect(await state(link('a'), FakeSignedFetch({'https://meet.example.test/f/1?sig=a': SignedFetchException(410)})),
          TranscriptState.deleted);
      expect(await state(link('a'), FakeSignedFetch({'https://meet.example.test/f/1?sig=a': 'not a transcript'})),
          TranscriptState.failed);
      expect(await state(link('a')), TranscriptState.ready);
    });

    test('a call the notetaker lost for good says so', () {
      final gaps = transcriptTimeline(start, [
        {'startMs': 0, 'endMs': 1000, 'gap': 'audio_lost'},
        {'startMs': 2000, 'endMs': 2000, 'gap': 'call_lost'},
      ]).whereType<TranscriptGap>();
      expect(gaps.map((g) => g.lost), [false, true]);
    });

    test('the file is fetched without the app sign-in', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final headers = <String, String>{};
      server.listen((req) {
        req.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(','));
        req.response
          ..write(jsonEncode({'segments': transcriptSegments}))
          ..close();
      });
      api.transcript = [
        {'startedAt': meetingStart, 'url': 'http://127.0.0.1:${server.port}/f/1?sig=a'},
      ];
      final t = of(SignedFetch());
      await t.load();
      expect(t.state, TranscriptState.ready);
      expect(headers, isNotEmpty);
      expect(headers.keys, isNot(contains('authorization')));
      expect(headers.keys, isNot(contains('cookie')));
    });
  });

  group('the server contract', () {
    test('runtime-config says whether there are meetings; older servers have none', () async {
      expect(RuntimeConfig.fromJson({'meetingService': {'enabled': true}}).meetingsEnabled, isTrue);
      expect(RuntimeConfig.fromJson({'meetingService': {'enabled': false}}).meetingsEnabled, isFalse);
      expect(RuntimeConfig.fromJson({'artifacts': {'enabled': true}}).meetingsEnabled, isFalse);
      final api = FakeMeetingApi()..meetings = null;
      expect(await ArtifactsAvailability.meetings(api), isFalse);
      expect(await ArtifactsAvailability.of(api), isTrue);
      expect(api.askedPaths, ['/runtime-config'], reason: 'both come from one read');
    });

    test('a notes page keeps meetings only, and a cursor naming its own page ends the list', () async {
      final api = FakeMeetingApi()
        ..notes = {
          '': {'notes': [notesRow('n-1', 'A'), notesRow('n-2', 'B', kind: 'group'), {'kind': 'meeting'}], 'nextCursor': 'c1'},
          'c1': {'notes': <Object?>[], 'nextCursor': 'c1'},
        };
      final first = await api.meetingNotes('org');
      expect(first.notes.map((n) => n.artifactId), ['n-1']);
      expect(first.nextCursor, 'c1');
      expect((await api.meetingNotes('org', cursor: 'c1')).nextCursor, isNull);
      final (method, path, query) = api.asked.first;
      expect((method, path), ('GET', '/orgs/org/notes'));
      expect(query, {'kind': 'meeting', 'limit': '50', 'cursor': null});
    });

    test('an artifact names its meeting only when its source is one', () {
      Artifact? a(Object? source) => Artifact.fromJson({'id': 'x', 'notesSource': source});
      expect(a({'kind': 'meeting', 'meetingId': meetingId})!.meetingId, meetingId);
      expect(a({'kind': 'group', 'integrationId': 'i'})!.meetingId, isNull);
      expect(a(null)!.meetingId, isNull);
    });

    test('a session row says it is a meeting', () {
      expect(SessionRow.fromJson({'sessionId': 's', 'meeting': true}).meeting, isTrue);
      expect(SessionRow.fromJson({'sessionId': 's'}).meeting, isFalse);
    });
  });
}
