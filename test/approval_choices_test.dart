import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/approvals.dart';
import 'package:agentconnect/core/approvals_controller.dart';
import 'package:agentconnect/core/auth/app_state.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/approvals/approval_card.dart';
import 'package:agentconnect/features/approvals/approval_parts.dart';
import 'package:agentconnect/features/chat/bubbles.dart' show ToolEntry, runningSteps;
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// An approval's answers are never cut short, and its whole command can be read.

class _Tokens implements TokenProvider {
  @override
  bool get canWrite => true;
  @override
  Future<String> accessToken() async => 'test';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
}

class _Api extends ApiClient {
  _Api() : super('https://api.example.test/v1', _Tokens());
  @override
  Future<dynamic> request(String method, String path, {ApiQuery? query, Object? body}) async => null;
}

class _App extends AppState {
  @override
  final _Api client = _Api();
}

const _always = "Yes, and don't ask again for similar commands";

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(30), child: child)),
      ),
    );

void main() {
  setUpAll(() async {
    final geist = FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Medium.ttf'));
    await geist.load();
  });

  void phones(String name, Future<void> Function(WidgetTester) body) {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
      testWidgets('$name (${platform.name})', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        try {
          await body(tester);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  ApprovalChoices choices(List<String> labels, [void Function(String)? onPick]) => ApprovalChoices(
      [for (final x in labels) ApprovalChoice(x, () => onPick?.call(x), primary: x == 'Yes')]);

  /// Every line of [label] is laid out inside its own button.
  void whole(WidgetTester tester, String label) {
    final paragraph = find.text(label);
    expect(paragraph, findsOneWidget);
    expect(tester.widget<Text>(paragraph).maxLines, isNull);
    final button = find.ancestor(of: paragraph, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
    final inside = tester.getRect(paragraph), outside = tester.getRect(button);
    expect(outside.contains(inside.topLeft) && outside.contains(inside.bottomRight - const Offset(.1, .1)), isTrue);
  }

  phones('short answers share a row', (tester) async {
    await tester.pumpWidget(_host(choices(['No', 'Yes'])));
    expect(tester.getCenter(find.text('No')).dy, tester.getCenter(find.text('Yes')).dy);
  });

  phones('a long answer puts them one under another, in full', (tester) async {
    final picked = <String>[];
    await tester.pumpWidget(_host(choices(['No', _always, 'Yes'], picked.add)));
    for (final x in ['No', _always, 'Yes']) {
      whole(tester, x);
      await tester.tap(find.text(x));
    }
    expect(picked, ['No', _always, 'Yes']);
    expect(tester.getTopLeft(find.text(_always)).dy, greaterThan(tester.getBottomLeft(find.text('No')).dy));
  });

  phones('large text and a very long label stay whole', (tester) async {
    final long = 'Yes, and always allow access to ${'/Users/someone/a/very/long/path ' * 6}from this project'.trim();
    await tester.pumpWidget(_host(choices(['No', long, 'Yes']), scale: 3.1));
    whole(tester, 'No');
    whole(tester, long);
    whole(tester, 'Yes');
  });

  phones('a long command can be read to its end', (tester) async {
    final command = '${'cp /agent/files/some/long/path ' * 20}LAST';
    await tester.pumpWidget(_host(ApprovalCommand(command)));
    expect(tester.widget<Text>(find.text(command)).maxLines, 6);
    await tester.tap(find.text('Show whole command'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(command)).maxLines, isNull);
    await tester.tap(find.text('Show less'));
    await tester.pump();
    expect(tester.widget<Text>(find.text(command)).maxLines, 6);
  });

  phones('the whole card, as a chat shows it', (tester) async {
    final app = _App();
    final controller = ApprovalsController(app.client, 'org', null);
    await tester.pumpWidget(AppScope(
      state: app,
      child: _host(ApprovalCard(
        controller: controller,
        approval: Approval.fromJson({
          'id': 'r1',
          'agentId': 'a1',
          'sessionId': 's1',
          'status': 'pending',
          'command': 'cp /agent/files/some/long/path ' * 12,
          'options': [
            {'optionId': '1', 'name': 'Yes', 'kind': 'allow_once'},
            {'optionId': '2', 'name': _always, 'kind': 'allow_always'},
            {'optionId': '3', 'name': 'No', 'kind': 'reject_once'},
          ],
        }),
      )),
    ));
    expect(tester.takeException(), isNull);
    for (final x in ['No', _always, 'Yes']) {
      whole(tester, x);
    }
    expect(find.text('Show whole command'), findsOneWidget);
    controller.dispose();
  });

  phones('a short command offers nothing more', (tester) async {
    await tester.pumpWidget(_host(const ApprovalCommand('ls -la')));
    expect(find.byType(TextButton), findsNothing);
  });

  group('a request the server cut at its limit', () {
    String sent(String s) => s.length > approvalCommandLimit ? s.substring(0, approvalCommandLimit) : s;
    final long = '${'cp /agent/files/some/long/path ' * 12}&& rm -rf /LAST';

    test('is known by its length only', () {
      expect(approvalCommandCut(sent(long)), isTrue);
      expect(approvalCommandCut('ls'), isFalse);
      // A server that keeps more.
      expect(approvalCommandCut(long), isFalse);
    });

    test('names the one running step that goes on where it stops', () {
      expect(approvalStep(sent(long), ['ls', long, long]), long);
      expect(approvalStep(sent(long), [long.replaceFirst(' ', '\n')]), isNotNull);
      // Two different steps, one that is itself shortened, one that says no more, or none.
      expect(approvalStep(sent(long), [long, '$long more']), isNull);
      expect(approvalStep(sent(long), ['${long.substring(0, 300)}…']), isNull);
      expect(approvalStep(sent(long), [sent(long)]), isNull);
      expect(approvalStep(sent(long), ['ls']), isNull);
      expect(approvalStep('ls', ['ls -la']), isNull);
    });

    test('only steps that have not finished count', () {
      expect(
          runningSteps(const [
            ToolEntry(title: 'a', status: 'completed'),
            ToolEntry(title: 'b', status: 'failed'),
            ToolEntry(title: 'c', status: 'pending'),
            ToolEntry(title: 'd'),
          ]),
          ['c', 'd']);
    });

    phones('keeps what was sent and says the end is missing', (tester) async {
      // A title of 237 characters, then one character of what it acts on: neither may be dropped.
      final title = 'e'.padRight(237, 'x');
      for (final steps in [<String>[], [title], [sent('$title: echo hello')]]) {
        final command = sent('$title: echo hello');
        await tester.pumpWidget(_host(RunningSteps(titles: steps, child: ApprovalCommand(command))));
        expect(find.text(command), findsOneWidget);
        expect(find.text('Show whole command'), findsNothing);
        expect(find.textContaining('Only the start'), findsOneWidget);
      }
    });

    phones('shows the running step under it, not instead of it', (tester) async {
      await tester.pumpWidget(_host(RunningSteps(titles: [long], child: ApprovalCommand(sent(long)))));
      expect(find.text(sent(long)), findsOneWidget);
      expect(tester.widget<Text>(find.text(long)).maxLines, isNull);
      expect(tester.getSize(find.text(long)).height, greaterThan(tester.getSize(find.text(sent(long))).height));
      expect(find.text('Show whole command'), findsNothing);
      expect(find.textContaining('Only the start'), findsOneWidget);
      expect(tester.getTopLeft(find.text(long)).dy, greaterThan(tester.getTopLeft(find.text(sent(long))).dy));
    });
  });

  test('a command the runtime sends twice is said once', () {
    expect(approvalCommandText('ls -la: ls -la'), 'ls -la');
    expect(approvalCommandText('Write a.txt: /tmp/a.txt'), 'Write a.txt: /tmp/a.txt');
    for (final s in ['', ': ', 'a', 'ab', 'a: b']) {
      expect(approvalCommandText(s), s);
    }
  });
}
