import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/meeting_schedules.dart';
import 'package:agentconnect/core/api/meetings.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/meetings/agent_meetings.dart';
import 'package:agentconnect/core/meetings/upcoming.dart';
import 'package:agentconnect/features/meetings/agent_meetings_card.dart';
import 'package:agentconnect/features/meetings/meeting_text.dart';
import 'package:agentconnect/l10n/app_localizations_en.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'meeting_fakes.dart';

const _path = '/orgs/org/agents/$agentId/meeting-schedules';

/// A schedule whose next occurrence is [at] by this device's clock, unless [date] and [time] say otherwise.
Map<String, Object?> scheduleRow(DateTime at,
        {String id = 's-1', String repeat = 'weekly', String? date, String? time, String zone = 'Test/Here', Map<String, Object?> more = const {}}) =>
    {
      'id': id,
      'code': 'abc-defg-hij',
      'record': 'audio',
      'joinMode': 'account',
      'timezone': zone,
      'date': date ?? MeetingWhen.dateOf(at),
      'time': time ?? MeetingWhen.timeOf(at.hour, at.minute),
      'repeat': repeat,
      'nextAt': at.toUtc().toIso8601String(),
      'scheduledBy': 'Dana',
      'canEdit': true,
      ...more,
    };

/// `intl` puts a narrow space before AM and PM.
String _plain(String s) => s.replaceAll('\u202f', ' ');

class FakeScheduleApi extends FakeJoinApi {
  Object upcoming = {'schedules': <Object?>[], 'invited': <Object?>[]};

  /// What a change answers; an [Exception] is thrown.
  Object change = <String, Object?>{};
  final changes = <(String, String, Object?)>[];
  int reads = 0;

  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async {
    if (!path.startsWith(_path)) return super.request(method, path, query: query, body: body);
    if (method == 'GET') {
      reads++;
      return upcoming is Exception ? throw upcoming : upcoming;
    }
    changes.add((method, path.substring(_path.length), body));
    return change is Exception ? throw change : change;
  }
}

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true});
  final bool writable;
  @override
  bool get canWrite => writable;
}

void main() {
  final l = AppLocalizationsEn();
  final soon = DateTime(DateTime.now().year + 1, 1, 5, 10);

  group('a start', () {
    const w = MeetingWhen(timezone: 'America/New_York', date: '2027-01-02', time: '09:30');
    test('in words, by its own clock', () {
      final now = DateTime(2027);
      String say(MeetingRepeat r, {String date = '2027-01-02'}) =>
          _plain(whenSentence(l, w.copyWith(repeat: r, date: date), now: now));
      expect(say(MeetingRepeat.none), 'Sat, Jan 2 at 9:30 AM. America/New York.');
      expect(say(MeetingRepeat.weekdays), 'Mon, Jan 4 at 9:30 AM, then every weekday. America/New York.',
          reason: 'from a Saturday it starts on the Monday');
      expect(say(MeetingRepeat.biweekly), 'Sat, Jan 2 at 9:30 AM, then every 2 weeks on Saturday. America/New York.');
      expect(say(MeetingRepeat.daily, date: '2028-02-29'), 'Tue, Feb 29, 2028 at 9:30 AM, then every day. America/New York.');
    });

    test('stays what was chosen in an hour that clocks skip or repeat', () {
      // Across zones, some device's own clock skips each of these.
      for (final (date, time, says) in [
        ('2027-03-14', '02:30', '2:30 AM'),
        ('2027-03-28', '02:30', '2:30 AM'),
        ('2027-10-31', '02:30', '2:30 AM'),
        ('2027-09-05', '00:15', '12:15 AM'),
      ]) {
        final at = w.copyWith(date: date, time: time);
        expect(_plain(whenSentence(l, at, now: DateTime(2027))), contains('at $says.'));
        expect(at.toJson(), {'timezone': 'America/New_York', 'date': date, 'time': time, 'repeat': 'none'});
      }
    });

    test('is suggested at the next full hour that leaves time to fill it in', () {
      String at(DateTime now) => (suggestedWhen(now, 'Z').toJson()..remove('timezone')).values.join(' ');
      expect(at(DateTime(2027, 1, 5, 9, 10)), '2027-01-05 10:00 none');
      expect(at(DateTime(2027, 1, 5, 9, 55)), '2027-01-05 11:00 none');
      expect(at(DateTime(2026, 12, 31, 23, 5)), '2027-01-01 00:00 none');
    });
  });

  test('a schedule this app can’t read whole is left to the console', () {
    MeetingSchedule? read(Map<String, Object?> more) => MeetingSchedule.fromJson(scheduleRow(soon, more: more));
    expect(read({})!.canEdit, isTrue);
    expect(read({'repeat': 'monthly'})!.canEdit, isFalse);
    expect(read({'record': 'hologram'})!.canEdit, isFalse);
    expect(read({'canEdit': null})!.canEdit, isFalse);
    expect(read({'date': 'tomorrow'}), isNull);
    expect(read({'nextAt': null}), isNull);
    final m = AgentMeetings.fromJson({
      'meetings': <Object?>[],
      'unsent': [
        {'id': 'u', 'code': 'abc-defg-hij', 'startsAt': '2026-12-29T09:00:00Z', 'state': 'missed'},
        {'id': 'v', 'code': 'abc-defg-hij', 'startsAt': '2026-12-29T09:00:00Z', 'state': 'pondering'},
        null,
      ],
    });
    expect(m.unsent.map((u) => u.id), ['u']);
    expect(AgentMeetings.fromJson({'meetings': <Object?>[]}).unsent, isEmpty);
  });

  group('kept current', () {
    late FakeScheduleApi api;
    late UpcomingMeetingsController c;
    late int started;
    void run(void Function(FakeAsync clock, DateTime Function() now) body) => fakeAsync((clock) {
          final now = clock.getClock(DateTime(2027, 1, 5, 9)).now;
          api = FakeScheduleApi();
          started = 0;
          c = UpcomingMeetingsController(client: api, org: 'org', agentId: agentId, onStarted: () => started++, now: now);
          body(clock, now);
          c.dispose();
        });

    test('every 30 seconds in sight, and when one is due', () => run((clock, now) {
          api.upcoming = {'schedules': [scheduleRow(now().add(const Duration(seconds: 100)))]};
          c.active = true;
          clock.elapse(const Duration(seconds: 1));
          expect((api.reads, c.read!.schedules.length), (1, 1));
          clock.elapse(const Duration(seconds: 30));
          expect((api.reads, started), (2, 0));
          // The notetaker goes a minute before the start, 40 seconds in.
          clock.elapse(const Duration(seconds: 14));
          expect((api.reads, started), (3, 1));
          c.active = false;
          clock.elapse(const Duration(minutes: 5));
          expect(api.reads, 3);
        }));

    test('a server without it is asked once; another failure keeps the last answer', () => run((clock, now) {
          api.upcoming = ApiException(404);
          c.active = true;
          clock.elapse(const Duration(minutes: 5));
          expect((api.reads, c.read), (1, null));
          api.upcoming = {'schedules': [scheduleRow(soon)]};
          c.refresh();
          clock.elapse(const Duration(seconds: 1));
          api.upcoming = ApiException(503);
          clock.elapse(const Duration(seconds: 31));
          expect((api.reads, c.read!.schedules.length), (3, 1));
        }));

    test('an occurrence that passed during a change shows the next one, or that it is gone', () => run((clock, now) {
          final old = MeetingSchedule.fromJson(scheduleRow(soon))!;
          final next = scheduleRow(soon.add(const Duration(days: 7)));
          ({JoinRefusal why, MeetingSchedule? now})? came;
          void save(MeetingWhen w, Object answer, List<Object?> then) {
            api
              ..change = answer
              ..upcoming = {'schedules': then};
            c.save(old.join, w, old: old).then((r) => came = r);
            clock.flushMicrotasks();
          }

          save(old.when.copyWith(time: '11:00'), ApiException(409, 'MEETING_OCCURRENCE_PASSED'), [next]);
          expect((came!.why, came!.now!.nextAt), (JoinRefusal.passed, soon.add(const Duration(days: 7))));
          expect(api.changes.single.$3, containsPair('nextAt', soon.toUtc().toIso8601String()));
          save(old.when, ApiException(400, 'MEETING_TIME_PAST'), [next]);
          expect(came!.why, JoinRefusal.passed, reason: 'nobody touched the start: it moved on by itself');
          save(old.when.copyWith(date: '2020-01-01'), ApiException(400, 'MEETING_TIME_PAST'), [scheduleRow(soon)]);
          expect((came!.why, came!.now), (JoinRefusal.past, null));
          save(old.when, ApiException(409, 'MEETING_OCCURRENCE_PASSED'), []);
          expect((came!.why, came!.now), (JoinRefusal.gone, null));
          save(old.when, <String, Object?>{}, [next]);
          expect(came, isNull);
        }));

    test('skipping and deleting', () => run((clock, now) {
          final s = MeetingSchedule.fromJson(scheduleRow(soon))!;
          UpcomingFailure? after(Object answer, Future<void> Function() f) {
            api.change = answer;
            f();
            clock.flushMicrotasks();
            return c.failure;
          }

          expect(after(<String, Object?>{}, () => c.skip(s)), isNull);
          expect(after(ApiException(409, 'MEETING_OCCURRENCE_PASSED'), () => c.skip(s)), UpcomingFailure.started);
          expect(after(ApiException(404), () => c.skip(s)), UpcomingFailure.failed);
          expect(after(ApiException(404), () => c.delete(s)), isNull, reason: 'gone is what was asked for');
          expect(after(NetworkException(), () => c.delete(s)), UpcomingFailure.failed);
          expect(api.changes.map((x) => '${x.$1} ${x.$2}').toSet(), {'POST /s-1/skip', 'DELETE /s-1'});
          expect(c.busy, isFalse);
        }));

    test('refusals', () {
      JoinRefusal why(int status, [String? code, bool editing = false]) =>
          scheduleRefusalOf(ApiException(status, code), editing: editing);
      expect(why(409, 'MEETING_SCHEDULES_FULL'), JoinRefusal.full);
      expect(why(400, 'MEETING_LINK_INVALID'), JoinRefusal.invalidLink);
      expect(why(403, 'FEATURE_NOT_INCLUDED'), JoinRefusal.notIncluded);
      expect(why(404), JoinRefusal.unavailableLater);
      expect(why(404, null, true), JoinRefusal.gone);
      expect(why(403), JoinRefusal.forbidden);
      expect(why(500), JoinRefusal.unsaved);
      expect(scheduleRefusalOf(NetworkException(), editing: false), JoinRefusal.unsaved);
    });
  });

  group('on the agent’s page', () {
    setUpAll(() async => (FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'))).load());
    late FakeScheduleApi api;
    final agent = Agent.fromJson({'id': agentId, 'name': 'Scribe', 'status': 'active'});
    const native = MethodChannel('agentconnect/native');
    String? zone;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ArtifactsAvailability.debugSet('https://example.test/v1', null);
      api = FakeScheduleApi();
      zone = 'Europe/Berlin';
    });
    tearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> show(WidgetTester tester, {bool writable = true, Size size = const Size(375, 1100), double text = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(native, (call) async => call.method == 'timeZone' ? zone : null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(native, null));
      await tester.pumpWidget(wrapArtifactApp(_App(api, writable: writable),
          Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [AgentMeetingsCard(agent: agent)]))));
      await settle(tester);
    }

    void on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) =>
        testWidgets(name, (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          try {
            await body(tester);
            await tester.pumpWidget(const SizedBox());
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });

    on('Upcoming lists both kinds by start; only what the caller may change has a menu', TargetPlatform.iOS, (tester) async {
      api.upcoming = {
        'schedules': [
          scheduleRow(soon),
          scheduleRow(soon.add(const Duration(days: 2)),
              id: 's-2', repeat: 'daily', date: '${soon.year}-01-07', time: '23:45', zone: 'Pacific/Auckland', more: {'canEdit': false}),
        ],
        'invited': [
          {'id': 'i-1', 'startsAt': soon.add(const Duration(days: 1)).toUtc().toIso8601String(), 'repeats': true, 'title': 'Weekly sync', 'invitedBy': 'Kim'},
        ],
        'invitedUnread': true,
      };
      await show(tester);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('From a calendar invite · Repeats · Invited by Kim'), findsOneWidget);
      expect(find.textContaining('Scribe is offline, so meetings'), findsOneWidget);
      final day = MeetingSchedule.fromJson(scheduleRow(soon))!.when;
      expect(find.text('${repeatText(l, day)} · Scheduled by Dana'), findsOneWidget, reason: 'the device’s own clock needs no name');
      expect(find.text('Every day · 11:45\u202fPM, Pacific/Auckland · Scheduled by Dana'), findsOneWidget);
      double y(String t) => tester.getTopLeft(find.textContaining(t).first).dy;
      expect(y('Every week on') < y('From a calendar') && y('From a calendar') < y('Every day'), isTrue);
      expect(find.byTooltip('Meeting actions'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    on('a view-only sign-in, an older server and an unknown zone', TargetPlatform.android, (tester) async {
      api.upcoming = {'schedules': [scheduleRow(soon)]};
      await show(tester, writable: false);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.byTooltip('Meeting actions'), findsNothing);

      for (final older in [true, false]) {
        api.upcoming = older ? ApiException(404) : {'schedules': <Object?>[]};
        zone = older ? 'Europe/Berlin' : null;
        await tester.pumpWidget(const SizedBox());
        await show(tester);
        expect(find.text('Upcoming'), findsNothing);
        await tester.tap(find.text('Join'));
        await settle(tester);
        expect(find.text('Join a meeting'), findsOneWidget);
        expect(find.text('Later'), findsNothing);
      }
    });

    on('joins sent by a schedule that never arrived are among the recent ones', TargetPlatform.android, (tester) async {
      api.list = {
        'meetings': [meetingRow(state: 'ended', more: {'createdAt': '2026-12-29T09:00:00.000Z', 'title': 'Launch review'})],
        'unsent': [
          for (final (i, state, reason) in [(0, 'refused', 'AGENT_PAUSED'), (1, 'missed', null), (2, 'refused', 'BRAND_NEW')])
            {'id': 'u$i', 'code': 'abc-defg-hij', 'startsAt': '2026-12-3${i % 2}T0$i:00:00.000Z', 'state': state, 'reason': reason},
        ],
      };
      await show(tester);
      expect(find.text('Failed: the agent was paused'), findsOneWidget);
      expect(find.text('Missed: the notetaker could not be sent in time'), findsOneWidget);
      expect(find.text('Failed: unknown reason'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Launch review')).dy, greaterThan(tester.getTopLeft(find.textContaining('Missed')).dy));
    });

    on('a call going on stays, however many joins were not sent since', TargetPlatform.android, (tester) async {
      api.list = {
        'meetings': [
          meetingRow(state: 'in_call', more: {'createdAt': '2026-12-29T09:00:00.000Z', 'title': 'The long call'}),
        ],
        'unsent': [
          for (var i = 0; i < 6; i++)
            {'id': 'u$i', 'code': 'abc-defg-hij', 'startsAt': '2026-12-30T0$i:00:00.000Z', 'state': 'missed'},
        ],
      };
      await show(tester, size: const Size(400, 1400));
      expect(find.text('The long call'), findsOneWidget);
      expect(find.textContaining('Missed'), findsNWidgets(5));
    });

    on('a join at a later time', TargetPlatform.iOS, (tester) async {
      await show(tester);
      await tester.tap(find.text('Join'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'abc-defg-hij');
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(find.text('Scribe’s notetaker joins one minute before the start.'), findsOneWidget);
      await tester.tap(find.text('Repeat'));
      await settle(tester);
      await tester.tap(find.text('Every weekday (Monday to Friday)'));
      await settle(tester);
      await tester.tap(find.text('Later'));
      await settle(tester);
      expect(find.text('Every weekday (Monday to Friday)'), findsOneWidget, reason: 'Later again keeps what was chosen');
      await tester.tap(find.text('Starts at'));
      await settle(tester);
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      await tester.tap(find.text('Done'));
      await settle(tester);
      api.change = ApiException(400, 'MEETING_TIME_PAST');
      await tester.ensureVisible(find.text('Schedule'));
      await tester.tap(find.text('Schedule'));
      await settle(tester);
      expect(find.text('Choose a time in the future.'), findsOneWidget);
      api.change = <String, Object?>{};
      await tester.tap(find.text('Schedule'));
      await settle(tester);
      expect(find.text('Join a meeting'), findsNothing);
      final (method, path, body) = api.changes.last;
      expect((method, path), ('POST', ''));
      expect(body, allOf(containsPair('timezone', 'Europe/Berlin'), containsPair('repeat', 'weekdays'),
          containsPair('url', 'https://meet.google.com/abc-defg-hij'), containsPair('record', 'audio')));
      expect(api.joins, 0, reason: 'nothing joins now');
    });

    on('an edit whose meeting started meanwhile goes on with the next one', TargetPlatform.android, (tester) async {
      api.upcoming = {'schedules': [scheduleRow(soon, zone: 'Pacific/Auckland', more: {'hosted': 'other', 'joinMode': 'anonymous'})]};
      await show(tester);
      await tester.tap(find.byTooltip('Meeting actions'));
      await settle(tester);
      await tester.tap(find.text('Edit'));
      await settle(tester);
      expect(find.text('Edit scheduled meeting'), findsOneWidget);
      expect(find.text('Now'), findsNothing);
      expect(find.text('Someone else'), findsOneWidget, reason: 'its host stays with it');
      api.change = ApiException(409, 'MEETING_OCCURRENCE_PASSED');
      final next = soon.add(const Duration(days: 7));
      api.upcoming = {'schedules': [scheduleRow(next, zone: 'Pacific/Auckland', more: {'hosted': 'other', 'joinMode': 'anonymous'})]};
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.textContaining('This meeting started while you were editing'), findsOneWidget);
      api.change = <String, Object?>{};
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text('Edit scheduled meeting'), findsNothing);
      expect(api.changes.last.$3, {
        'url': 'https://meet.google.com/abc-defg-hij', 'record': 'audio', 'joinMode': 'anonymous', 'hosted': 'other',
        'timezone': 'Pacific/Auckland', 'date': MeetingWhen.dateOf(next), 'time': '10:00', 'repeat': 'weekly',
        'nextAt': next.toUtc().toIso8601String(),
      });
    });

    on('skip, and delete after asking', TargetPlatform.macOS, (tester) async {
      api.upcoming = {'schedules': [scheduleRow(soon)]};
      await show(tester, size: const Size(760, 900));
      Future<void> pick(String action) async {
        await tester.tap(find.byTooltip('Meeting actions'));
        await settle(tester);
        await tester.tap(find.text(action));
        await settle(tester);
      }

      await pick('Skip Jan 5');
      expect(api.changes.single.$2, '/s-1/skip');
      await pick('Delete');
      expect(find.text('Scribe’s notetaker won’t join Google Meet abc-defg-hij at any of the scheduled times.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(api.changes, hasLength(1));
      await pick('Delete');
      api.upcoming = {'schedules': <Object?>[]};
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      expect(api.changes.last.$1, 'DELETE');
      expect(find.text('Upcoming'), findsNothing);
    });

    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      on('fits a narrow phone with large text on ${platform.name}', platform, (tester) async {
        api.upcoming = {'schedules': [scheduleRow(soon, zone: 'America/Argentina/ComodRivadavia', time: '03:15')], 'invitedUnread': true};
        await show(tester, text: 3.1, size: const Size(375, 667));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Join'));
        await settle(tester);
        await tester.ensureVisible(find.text('Later'));
        await tester.tap(find.text('Later'));
        await settle(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
