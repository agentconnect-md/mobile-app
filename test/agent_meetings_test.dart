import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/meetings.dart';
import 'package:agentconnect/core/meetings/agent_meetings.dart';
import 'package:agentconnect/features/meetings/meeting_text.dart';
import 'package:agentconnect/l10n/app_localizations_en.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'meeting_fakes.dart';

void main() {
  final l = AppLocalizationsEn();

  test('a Meet link or a bare code is taken, anything else is not', () {
    for (final ok in [
      'abc-defg-hij',
      ' ABC-defg-HIJ ',
      'https://meet.google.com/abc-defg-hij',
      'https://meet.google.com/ABC-DEFG-HIJ/',
      'https://meet.google.com/abc-defg-hij?authuser=1&pli=1',
      'HTTPS://MEET.GOOGLE.COM/abc-defg-hij',
    ]) {
      expect(parseMeetCode(ok), 'abc-defg-hij', reason: ok);
    }
    for (final bad in [
      '',
      'abc-defg',
      'abcdefghij',
      'http://meet.google.com/abc-defg-hij',
      'meet.google.com/abc-defg-hij',
      'https://meet.google.com.example.test/abc-defg-hij',
      'https://example.test/abc-defg-hij',
      'https://me@meet.google.com/abc-defg-hij',
      'https://meet.google.com:8443/abc-defg-hij',
      'https://meet.google.com/lookup/abc-defg-hij',
      'https://meet.google.com/',
      'https://zoom.us/j/123',
    ]) {
      expect(parseMeetCode(bad), isNull, reason: bad);
    }
  });

  test('a join sends only what was chosen, and who hosts only where it is asked', () {
    expect(const MeetingJoin(code: 'abc-defg-hij').toJson(), {'url': 'https://meet.google.com/abc-defg-hij', 'record': 'audio'});
    expect(const MeetingJoin(code: 'abc-defg-hij', record: MeetingRecord.none, anonymous: true, oursHosts: false).toJson(),
        {'url': 'https://meet.google.com/abc-defg-hij', 'record': 'none', 'joinMode': 'anonymous', 'hosted': 'other'});
  });

  test('the words for each step, end and failure', () {
    String t(String state, {String? attempt, String? step, String? reason, int? tries}) =>
        meetingStatusText(l, MeetingStatus(state: state, attempt: attempt, step: step, reason: reason, tries: tries));
    expect(t('joining', attempt: 'assigned'), 'Starting the notetaker…');
    expect(t('joining', attempt: 'signing_in', step: 'browser'), 'Opening the browser…');
    expect(t('joining', attempt: 'signing_in'), 'Signing in…');
    expect(t('joining', attempt: 'joining'), 'Opening the meeting…');
    expect(t('joining', attempt: 'joining', step: 'prejoin'), 'Joining…');
    expect(t('joining', attempt: 'waiting'), 'Waiting to be let in…');
    expect(t('joining', attempt: 'waiting', tries: 2), 'Retrying (attempt 2): Waiting to be let in…');
    expect(t('in_call', tries: 2), 'In the meeting');
    expect(t('rejoining'), 'Reconnecting…');
    expect(t('ended', reason: 'meeting_ended'), 'Ended');
    expect(t('ended', reason: 'alone'), 'Ended: everyone else left');
    expect(t('failed', reason: 'denied', tries: 3), 'Failed: denied entry by the host after 3 attempts');
    expect(t('failed', reason: 'waiting_timeout'),
        'Failed: asked to join, but nobody let the notetaker in. Invite it again or use Join.');
    expect(t('failed', reason: 'something_new'), 'Failed: unknown reason');
    expect(t('failed'), 'Failed: unknown reason');
    expect(t('something_new'), 'Status unknown');
  });

  test('every refusal code has its own words', () {
    const codes = {
      'MEETING_LINK_INVALID': (400, JoinRefusal.invalidLink),
      'MEETING_INTEGRATION_MISSING': (409, JoinRefusal.notEnabled),
      'MEETING_ALREADY_JOINED': (409, JoinRefusal.alreadyJoined),
      'MEETING_BUSY': (409, JoinRefusal.busy),
      'MEETING_NO_ACCOUNT': (409, JoinRefusal.noAccount),
      'AGENT_PAUSED': (409, JoinRefusal.paused),
      'NO_DAEMON': (409, JoinRefusal.noDaemon),
      'DAEMON_FEATURE_MISSING': (409, JoinRefusal.outdated),
      'FEATURE_NOT_INCLUDED': (403, JoinRefusal.notIncluded),
      'MEETING_TRANSCRIBE_ONLY_UNAVAILABLE': (409, JoinRefusal.transcribeOnly),
      'MEETING_SCREENS_UNAVAILABLE': (409, JoinRefusal.screens),
      'ORG_SUSPENDED': (402, JoinRefusal.suspended),
      'MEETINGS_NOT_ENABLED': (404, JoinRefusal.unavailable),
    };
    for (final MapEntry(key: code, value: (status, refusal)) in codes.entries) {
      expect(joinRefusalOf(ApiException(status, code), onCloud: false), refusal, reason: code);
    }
    JoinRefusal of(Object e, {bool onCloud = false}) => joinRefusalOf(e, onCloud: onCloud);
    expect(of(ApiException(409, 'DAEMON_FEATURE_MISSING'), onCloud: true), JoinRefusal.cloudOutdated);
    expect(of(ApiException(402, 'ORG_SUSPENDED', '[ERR:out_of_credits] No credits.')), JoinRefusal.noCredits);
    expect(of(ApiException(402, 'ORG_SUSPENDED', 'x: [ERR:never_funded] No credits.')), JoinRefusal.noCredits);
    expect(of(ApiException(402, 'ORG_SUSPENDED', '[ERR:standing_lapsed] Lapsed.')), JoinRefusal.suspended);
    expect(of(ApiException(403, null, 'this token is read-only')), JoinRefusal.readOnly);
    expect(of(ApiException(403)), JoinRefusal.forbidden);
    expect(of(ApiException(404)), JoinRefusal.unavailable);
    expect(of(ApiException(503)), JoinRefusal.unanswered);
    expect(of(ApiException(409, 'SOMETHING_NEW')), JoinRefusal.unanswered);
    expect(of(NetworkException()), JoinRefusal.unanswered);
    final texts = {for (final r in JoinRefusal.values) joinRefusalText(l, r, 'Scribe')};
    expect(texts, hasLength(JoinRefusal.values.length), reason: 'no two read the same');
  });

  group('following the agent’s meetings', () {
    late FakeJoinApi api;
    late DateTime now;
    setUp(() {
      api = FakeJoinApi();
      now = DateTime.utc(2026, 12, 29, 9);
    });

    void run(void Function(FakeAsync async, AgentMeetingsController c) body) => fakeAsync((async) {
          final start = now;
          final c = AgentMeetingsController(
              client: api, org: 'org', agentId: agentId, now: () => start.add(async.elapsed));
          body(async, c);
          c.dispose();
          async.elapse(const Duration(minutes: 2));
          expect(async.pendingTimers, isEmpty);
        });

    /// Reads made in the next minute.
    int perMinute(FakeAsync async) {
      final before = api.lists;
      async.elapse(const Duration(minutes: 1));
      return api.lists - before;
    }

    Object meetings(List<Object?> rows) => {'meetings': rows};

    test('reads every 2 s while joining, 10 s in the call, 30 s when idle, and not at all out of sight', () => run((async, c) {
          async.elapse(const Duration(minutes: 1));
          expect(api.lists, 0);
          api.list = meetings([meetingRow(state: 'joining')]);
          c.active = true;
          async.flushMicrotasks();
          expect(api.lists, 1);
          expect(perMinute(async), 30);
          api.list = meetings([meetingRow()]);
          async.elapse(const Duration(seconds: 2));
          expect(perMinute(async), 6);
          api.list = meetings([
            meetingRow(state: 'ended', more: {'endedAt': '2026-12-29T08:00:00.000Z', 'admittedAt': '2026-12-29T07:00:00.000Z'})
          ]);
          async.elapse(const Duration(seconds: 10));
          expect(perMinute(async), 2);
          c.active = false;
          expect(perMinute(async), 0);
          c.active = true;
          async.flushMicrotasks();
          expect(perMinute(async), 2);
        }));

    test('an ended meeting’s notes are looked for every 10 s for half an hour', () => run((async, c) {
          api.list = meetings([
            meetingRow(state: 'ended', more: {'admittedAt': '2026-12-29T08:30:00.000Z', 'endedAt': '2026-12-29T09:00:00.000Z'})
          ]);
          c.active = true;
          async.flushMicrotasks();
          expect(perMinute(async), 6);
          async.elapse(const Duration(minutes: 30));
          expect(perMinute(async), 2);
        }));

    test('a failed read keeps the last answer; a server without the route is told apart', () => run((async, c) {
          api.list = ApiException(404);
          c.active = true;
          async.flushMicrotasks();
          expect((c.settled, c.missing), (true, true));
          api.list = meetings([meetingRow()]);
          async.elapse(const Duration(seconds: 30));
          expect((c.read!.meetings.length, c.missing), (1, false));
          api.list = NetworkException();
          async.elapse(const Duration(seconds: 10));
          expect(c.read!.meetings, hasLength(1));
        }));

    test('a join goes from its answer to the list, and keeps its status when newer meetings push it out', () => run((async, c) {
          c.active = true;
          async.flushMicrotasks();
          JoinRefusal? refused = JoinRefusal.busy;
          c.join(const MeetingJoin(code: 'abc-defg-hij'), onCloud: false).then((r) => refused = r);
          expect(c.joining, isTrue);
          async.flushMicrotasks();
          expect((refused, c.joining, c.sent?.status.state), (null, false, 'joining'));
          expect(c.sentOpen, isFalse);
          api.list = meetings([meetingRow(session: 's-new', more: {'sessionPending': true})]);
          async.elapse(const Duration(seconds: 2));
          expect(c.sent, isNull, reason: 'its row says it');
          api.list = meetings([meetingRow(session: 's-new')]);
          async.elapse(const Duration(seconds: 10));
          api.list = meetings([meetingRow(id: 'other', session: 's-other', state: 'ended')]);
          api.sessionAnswer = {'meeting': {'state': 'ended', 'reason': 'alone'}};
          async.elapse(const Duration(seconds: 10));
          expect(c.sent!.status.reason, 'alone');
          expect(c.sentOpen, isTrue);
        }));

    test('an unanswered join is sent once and never again by itself', () => run((async, c) {
          c.active = true;
          api.joinAnswer = ApiException(503);
          final said = <JoinRefusal?>[];
          c.join(const MeetingJoin(code: 'abc-defg-hij'), onCloud: false).then(said.add);
          // A second tap while the first is on its way.
          c.join(const MeetingJoin(code: 'abc-defg-hij'), onCloud: false);
          final listed = api.lists;
          async.flushMicrotasks();
          expect(said, [JoinRefusal.unanswered]);
          expect(api.lists, greaterThan(listed), reason: 'the list is read again');
          async.elapse(const Duration(minutes: 10));
          expect(api.joins, 1);
          c.join(const MeetingJoin(code: 'abc-defg-hij', record: MeetingRecord.none), onCloud: false).then(said.add);
          async.flushMicrotasks();
          expect(said.last, JoinRefusal.unansweredNoAudio);
        }));

    test('a join that records something else than asked says so', () => run((async, c) {
          final said = <JoinRefusal?>[];
          for (final r in [MeetingRecord.none, MeetingRecord.screen, MeetingRecord.audio]) {
            c.join(MeetingJoin(code: 'abc-defg-hij', record: r), onCloud: false).then(said.add);
            async.flushMicrotasks();
          }
          expect(said, [JoinRefusal.recordsAudio, JoinRefusal.recordsNoScreens, null]);
        }));

    test('a switch shows what the server answers, and the row stays on its way until the next read', () => run((async, c) {
          api.list = meetings([meetingRow(more: {'audioOn': true, 'screenOn': false})]);
          c.active = true;
          async.flushMicrotasks();
          AgentMeeting m() => c.read!.meetings.single;
          final answer = Completer<void>();
          api.hold = answer.future;
          c.turn(m(), MeetingSwitch.audio, false);
          c.turn(m(), MeetingSwitch.screen, true);
          async.flushMicrotasks();
          expect(c.turning(m()), (what: MeetingSwitch.audio, on: false));
          expect(m().audioOn, isTrue, reason: 'not before the server says so');
          expect(api.sent, hasLength(1), reason: 'one at a time');
          // A read begun before the answer doesn't end it.
          async.elapse(const Duration(seconds: 10));
          expect(c.turning(m()), isNotNull);
          api.list = meetings([meetingRow(more: {'audioOn': false, 'screenOn': false})]);
          answer.complete();
          async.flushMicrotasks();
          expect((c.turning(m()), m().audioOn, c.unturned(m())), (null, false, null));

          api.hold = null;
          api.switchAnswer = {'on': false};
          c.turn(m(), MeetingSwitch.audio, true);
          async.flushMicrotasks();
          expect((c.turning(m()), c.unturned(m())), (null, SwitchFailure.refused));
          api.switchAnswer = ApiException(503);
          c.turn(m(), MeetingSwitch.audio, true);
          async.flushMicrotasks();
          expect(c.unturned(m()), SwitchFailure.unreachable);
          api.switchAnswer = ApiException(409);
          c.turn(m(), MeetingSwitch.audio, true);
          async.flushMicrotasks();
          expect(c.unturned(m()), isNull);
        }));

    test('End call shows leaving until the list says it is over', () => run((async, c) {
          api.list = meetings([meetingRow()]);
          c.active = true;
          async.flushMicrotasks();
          AgentMeeting m() => c.read!.meetings.single;
          c.leave(m());
          c.leave(m());
          async.flushMicrotasks();
          expect(api.sent.map((s) => s.$1), ['/orgs/org/sessions/s-1/meetings/$meetingId/leave']);
          expect(c.leaving(m()), isTrue);
          expect(perMinute(async), 30);
          api.list = meetings([meetingRow(state: 'ended', more: {'reason': 'left'})]);
          async.elapse(const Duration(seconds: 2));
          expect(c.leaving(m()), isFalse);

          api.list = meetings([meetingRow()]);
          api.leaveAnswer = NetworkException();
          c.refresh();
          async.flushMicrotasks();
          c.leave(m());
          async.flushMicrotasks();
          expect((c.leaving(m()), c.unleft(m())), (false, true));
          api.leaveAnswer = ApiException(409);
          c.leave(m());
          async.flushMicrotasks();
          expect((c.leaving(m()), c.unleft(m())), (false, false));
        }));

    test('a conversation that has not started 30 s after the call began is late', () => run((async, c) {
          api.list = meetings([meetingRow(more: {'sessionPending': true, 'admittedAt': '2026-12-29T09:00:00.000Z'})]);
          c.active = true;
          async.flushMicrotasks();
          expect(c.conversationLate(c.read!.meetings.single), isFalse);
          async.elapse(const Duration(seconds: 31));
          expect(c.conversationLate(c.read!.meetings.single), isTrue);
        }));
  });
}
