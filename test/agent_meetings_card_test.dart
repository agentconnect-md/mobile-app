import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/features/meetings/agent_meetings_card.dart';
import 'package:agentconnect/features/meetings/join_meeting_sheet.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'meeting_fakes.dart';

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true});
  final bool writable;
  @override
  bool get canWrite => writable;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await body(tester);
        // The card stops reading once it is gone.
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

const _platforms = [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS];

void main() {
  setUpAll(() async => (FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'))).load());

  late FakeJoinApi api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactsAvailability.debugSet('https://example.test/v1', null);
    api = FakeJoinApi();
  });
  tearDown(() => ArtifactsAvailability.debugSet('https://example.test/v1', null));

  final agent = Agent.fromJson({'id': agentId, 'name': 'Scribe', 'status': 'active'});

  Future<void> show(WidgetTester tester, {bool writable = true, Size size = const Size(375, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapArtifactApp(
        _App(api, writable: writable),
        Scaffold(
            body: ListView(padding: const EdgeInsets.all(16), children: [AgentMeetingsCard(agent: agent)]))));
    await _settle(tester);
  }

  Future<void> join(WidgetTester tester,
      [String link = 'https://meet.google.com/abc-defg-hij', bool transcribeOnly = false]) async {
    if (find.byType(JoinMeetingSheet).evaluate().isEmpty) {
      await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
      await _settle(tester);
    }
    await tester.enterText(find.byType(TextField), link);
    if (transcribeOnly) {
      await tester.ensureVisible(find.text('Transcribe only'));
      await tester.pump();
      await tester.tap(find.text('Transcribe only'));
    }
    final button = find.descendant(of: find.byType(JoinMeetingSheet), matching: find.byType(FilledButton));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await _settle(tester);
  }

  Future<void> menu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Meeting actions').first);
    await _settle(tester);
  }

  group('nothing shows', () {
    testWidgets('and nothing is asked, where the deployment has no meetings', (tester) async {
      for (final off in [false, null]) {
        ArtifactsAvailability.debugSet('https://example.test/v1', null);
        api.meetings = off;
        await show(tester);
        expect(find.text('Google Meeting'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      expect(api.askedPaths.toSet(), {'/runtime-config'});
    });

    testWidgets('for an agent without the integration, or a server without its route', (tester) async {
      for (final answer in [
        {'integration': null, 'included': true},
        ApiException(404, 'MEETINGS_NOT_ENABLED'),
      ]) {
        api.integration = answer;
        await show(tester);
        expect(find.text('Google Meeting'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      expect(api.lists, 0);
    });

    testWidgets('where the server has no list of meetings', (tester) async {
      api.list = ApiException(404);
      await show(tester);
      expect(find.text('Google Meeting'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final platform in _platforms) {
    _on('sending the notetaker, from the link to the end of the call (${platform.name})', platform, (tester) async {
      await show(tester);
      expect(find.text('Recent meetings'), findsNothing);
      await join(tester, 'https://example.test/not-a-meeting');
      expect(find.textContaining('Only Google Meet links are supported'), findsOneWidget);
      expect(api.joins, 0, reason: 'a wrong link never leaves the phone');

      Map<String, Object?> row(String state, [Map<String, Object?> more = const {}]) =>
          meetingRow(session: 's-new', state: state, more: more);
      api.list = {'meetings': [row('joining', {'attempt': 'waiting', 'sessionPending': true})]};
      await join(tester);
      expect(find.byType(JoinMeetingSheet), findsNothing);
      expect(api.sent.single.$2, {'url': 'https://meet.google.com/abc-defg-hij', 'record': 'audio'});
      expect(find.text('Google Meet abc-defg-hij'), findsOneWidget);
      expect(find.textContaining('Waiting to be let in…'), findsOneWidget);

      api.list = {'meetings': [row('in_call', {'audioOn': true})]};
      await tester.pump(const Duration(seconds: 2));
      await _settle(tester);
      expect(find.textContaining('In the meeting · Recording audio'), findsOneWidget);

      await menu(tester);
      await tester.tap(find.text('End call'));
      await _settle(tester);
      expect(find.text('End Scribe’s call?'), findsOneWidget);
      await tester.tap(find.text('Cancel').last);
      await _settle(tester);
      expect(api.sent, hasLength(1), reason: 'End call asks first');
      await menu(tester);
      await tester.tap(find.text('End call'));
      await _settle(tester);
      await tester.tap(find.text('End call').last);
      await _settle(tester);
      expect(api.sent.last.$1, '/orgs/org/sessions/s-new/meetings/$meetingId/leave');
      expect(find.textContaining('Leaving…'), findsOneWidget);

      api.list = {'meetings': [row('ended', {'reason': 'left', 'title': 'Launch review', 'admittedAt': '2026-12-29T09:01:00.000Z'})]};
      await tester.pump(const Duration(seconds: 2));
      await _settle(tester);
      expect(find.text('Launch review'), findsOneWidget);
      expect(find.textContaining('Ended: asked to leave'), findsOneWidget);
      await menu(tester);
      expect(find.text('End call'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed join says why', (tester) async {
    api.list = {'meetings': [meetingRow(state: 'failed', more: {'reason': 'denied'})]};
    await show(tester);
    expect(find.textContaining('Failed: denied entry by the host'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only what the server offers can be chosen', (tester) async {
    await show(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
    await _settle(tester);
    expect(find.text('Record audio'), findsOneWidget);
    expect(find.text('Record audio and shared screens'), findsNothing);
    expect(find.text('Transcribe only'), findsNothing);
    expect(find.text('Hosted by'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    api.list = {'meetings': <Object?>[], 'screens': true, 'transcribeOnly': true, 'hosted': true};
    api.joinAnswer = {...api.joinAnswer as Map, 'record': 'none'};
    await show(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
    await _settle(tester);
    for (final choice in ['Record audio and shared screens', 'Transcribe only', 'Anonymous', 'Someone else']) {
      await tester.ensureVisible(find.text(choice));
      await tester.pump();
      await tester.tap(find.text(choice));
      await tester.pump();
    }
    expect(find.textContaining('Joins as a guest named AgentConnect Notetaker'), findsOneWidget);
    expect(find.textContaining(RegExp('approv', caseSensitive: false)), findsNothing, reason: 'the app has no approvals');
    await join(tester);
    expect(api.sent.single.$2,
        {'url': 'https://meet.google.com/abc-defg-hij', 'record': 'none', 'joinMode': 'anonymous', 'hosted': 'other'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a refusal stays in the sheet, and an unanswered join is not sent again', (tester) async {
    api.joinAnswer = ApiException(409, 'AGENT_PAUSED');
    await show(tester);
    await join(tester);
    expect(find.text('Scribe is paused. Resume it, then try again.'), findsOneWidget);
    api.joinAnswer = ApiException(503);
    await join(tester);
    expect(find.text('The meeting service did not respond. Check Recent meetings before trying again.'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(api.joins, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a join that records audio after all says so and offers no second one', (tester) async {
    api.list = {'meetings': <Object?>[], 'transcribeOnly': true};
    await show(tester);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
    await _settle(tester);
    await tester.tap(find.text('Transcribe only'));
    await tester.pump();
    await join(tester);
    expect(find.textContaining('is recording this meeting’s audio'), findsOneWidget);
    final done = find.widgetWithText(FilledButton, 'Done');
    expect(done, findsOneWidget);
    await tester.ensureVisible(done);
    await tester.tap(done);
    await _settle(tester);
    expect(find.byType(JoinMeetingSheet), findsNothing);
    expect(api.joins, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a sheet closed before the answer leaves the refusal on the card', (tester) async {
    final answer = Completer<void>();
    api
      ..hold = answer.future
      ..joinAnswer = ApiException(409, 'MEETING_BUSY');
    await show(tester);
    await join(tester);
    Navigator.of(tester.element(find.byType(JoinMeetingSheet))).pop();
    await _settle(tester);
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed, isNull, reason: 'one is on its way');
    answer.complete();
    await _settle(tester);
    expect(find.textContaining('All notetakers are busy right now'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (what, answer, says) in [
    ('a success', null, null),
    ('a refusal', ApiException(409, 'MEETING_BUSY'), 'All notetakers are busy right now'),
    (
      'a recording nobody asked for',
      {'meetingId': meetingId, 'sessionId': 's-new', 'state': 'joining', 'record': 'audio'},
      'is recording this meeting’s audio'
    ),
  ]) {
    testWidgets('$what that arrives while the sheet slides away closes nothing else', (tester) async {
      final held = Completer<void>();
      api
        ..list = {'meetings': <Object?>[], 'transcribeOnly': true}
        ..hold = held.future
        ..joinAnswer = answer ?? api.joinAnswer;
      await show(tester);
      await join(tester, 'abc-defg-hij', what == 'a recording nobody asked for');
      Navigator.of(tester.element(find.byType(JoinMeetingSheet))).pop();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.byType(JoinMeetingSheet), findsOneWidget, reason: 'still on its way out');
      held.complete();
      await _settle(tester);
      expect(find.byType(JoinMeetingSheet), findsNothing);
      expect(find.byType(AgentMeetingsCard), findsOneWidget);
      if (says != null) expect(find.textContaining(says), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('without write access there is no Join, switch or End call', (tester) async {
    api.list = {'meetings': [meetingRow(more: {'audioOn': true, 'screenOn': false})]};
    await show(tester, writable: false);
    expect(find.text('Google Meeting'), findsOneWidget);
    expect(find.text('Join'), findsNothing);
    await menu(tester);
    expect(find.text('Open the conversation'), findsOneWidget);
    for (final action in ['End call', 'Stop recording audio', 'Record shared screens']) {
      expect(find.text(action), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a plan without meetings keeps the past ones, and no credits disables Join with the reason', (tester) async {
    api.integration = {'integration': <String, Object?>{}, 'included': false};
    api.list = {'meetings': [meetingRow(state: 'ended')]};
    await show(tester);
    expect(find.text('Join'), findsNothing);
    expect(find.textContaining('Your plan doesn’t include the meeting notetaker'), findsOneWidget);
    expect(find.text('Recent meetings'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    api.integration = {'integration': <String, Object?>{}, 'included': true};
    api.list = {'meetings': <Object?>[], 'outOfCredits': true};
    await show(tester);
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed, isNull);
    expect(find.textContaining('Your organization is out of credits'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the switches: only those the server has, and what it answers', (tester) async {
    api.list = {'meetings': [meetingRow()]};
    await show(tester);
    expect(find.textContaining('Recording audio'), findsOneWidget, reason: 'an older service records what was asked');
    await menu(tester);
    expect(find.text('Stop recording audio'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    api.list = {'meetings': [meetingRow(more: {'audioOn': true, 'screenOn': false})]};
    api.switchAnswer = {'on': false};
    await show(tester);
    await menu(tester);
    await tester.tap(find.text('Record shared screens'));
    await _settle(tester);
    expect(api.sent.single.$1, '/orgs/org/sessions/s-1/meetings/$meetingId/screen');
    expect(api.sent.single.$2, {'on': true});
    expect(find.textContaining('In the meeting · Recording audio'), findsOneWidget);
    expect(find.textContaining('That didn’t work'), findsOneWidget);

    final answer = Completer<void>();
    api
      ..hold = answer.future
      ..switchAnswer = null;
    await menu(tester);
    await tester.tap(find.text('Stop recording audio'));
    await _settle(tester);
    expect(find.textContaining('Stopping audio recording…'), findsOneWidget);
    await menu(tester);
    expect(find.text('Record shared screens'), findsNothing, reason: 'one switch at a time');
    Navigator.of(tester.element(find.text('Open the conversation'))).pop();
    api.list = {'meetings': [meetingRow(more: {'audioOn': false, 'screenOn': false})]};
    answer.complete();
    await _settle(tester);
    expect(find.textContaining('In the meeting · Not recording'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  _on('a right-click opens the menu on the Mac', TargetPlatform.macOS, (tester) async {
    api.list = {'meetings': [meetingRow()]};
    await show(tester);
    await tester.tap(find.text('Google Meet abc-defg-hij'), buttons: kSecondaryButton);
    await _settle(tester);
    expect(find.text('Open in Google Meet'), findsOneWidget);
  });

  testWidgets('it stops reading under another page and in the background', (tester) async {
    api.list = {'meetings': [meetingRow(state: 'joining')]};
    await show(tester);
    Future<int> reads() async {
      final before = api.lists;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      return api.lists - before;
    }

    expect(await reads(), greaterThanOrEqualTo(4));
    final nav = Navigator.of(tester.element(find.byType(AgentMeetingsCard)));
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await reads(), 0);
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await reads(), greaterThanOrEqualTo(4));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(await reads(), 0);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(await reads(), greaterThanOrEqualTo(4));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('large text on a narrow phone wraps and does not overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    api.list = {
      'meetings': [meetingRow(more: {'audioOn': true, 'screenOn': true, 'invitedBy': 'Someone With A Long Name'})],
      'screens': true,
      'transcribeOnly': true,
      'hosted': true,
    };
    await show(tester, size: const Size(375, 667));
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Join'));
    await _settle(tester);
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
