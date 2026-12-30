import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/features/agents/agent_console.dart';
import 'package:agentconnect/features/agents/agent_detail_screen.dart';
import 'package:agentconnect/features/agents/agent_editor.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'agent_fakes.dart';

class _Launcher extends UrlLauncherPlatform {
  _Launcher({this.customTabs = true, this.opens = true});
  final bool customTabs;
  final bool opens;
  final opened = <(String, PreferredLaunchMode)>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      mode != PreferredLaunchMode.inAppBrowserView || customTabs;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return opens;
  }
}

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  const base = '2026-12-30T08:00:00.000Z';

  group('saving', () {
    test('who may edit and the last change are read; an older server says neither', () {
      final a = Agent.fromJson(agentJson());
      expect(a.canEdit, isTrue);
      expect(a.lastModifiedAt, base);
      final old = Agent.fromJson({'id': 'a1', 'name': 'x'});
      expect(old.canEdit, isFalse);
      expect(old.lastModifiedAt, isNull);
    });

    test('only the changes and the starting point are sent', () async {
      final api = FakeAgentApi();
      final saved = await api.updateAgent('org', 'a1', {'displayName': 'Ship it'}, base: base);
      expect(api.patches, [
        {'displayName': 'Ship it', 'expectedLastModifiedAt': base}
      ]);
      expect(saved.label, 'Ship it');
    });

    test('a read that began before a save does not bring the older agent back', () async {
      final api = FakeAgentApi();
      final editor = AgentEditor(api, 'org', 'a1');
      final late = api.readGate = Completer<void>();
      final read = editor.read();
      await editor.save(agentOf(api), {'displayName': 'Ship it'});
      late.complete();
      expect((await read).label, 'Ship it');
      expect(editor.latest!.label, 'Ship it');
    });

    test('a change made meanwhile is refused and not retried', () async {
      final api = FakeAgentApi()..change({'description': 'Theirs'});
      await expectLater(api.updateAgent('org', 'a1', {'displayName': 'Mine'}, base: base),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'AGENT_CHANGED')));
      expect(api.patches, hasLength(1));
      expect(api.agentRow['displayName'], 'Deploy bot');
    });

    test('an older server: compared here, then saved without the check', () async {
      final api = FakeAgentApi(older: true);
      await api.updateAgent('org', 'a1', {'displayName': 'Mine'}, base: base);
      expect(api.patches.last, {'displayName': 'Mine'});
      // Changed since: the unchecked save is never sent.
      api.calls.clear();
      await expectLater(api.updateAgent('org', 'a1', {'displayName': 'Again'}, base: base),
          throwsA(isA<ApiException>().having((e) => e.code, 'code', 'AGENT_CHANGED')));
      expect(api.patches, hasLength(1));
    });

    test('any other refused value is not taken for an older server', () async {
      final api = FakeAgentApi()
        ..writeError = ApiException(400, null, 'request does not match schema', {
          'issues': [
            {'instancePath': '/displayName', 'message': 'Too small'}
          ]
        });
      await expectLater(
          api.updateAgent('org', 'a1', {'displayName': ''}, base: base), throwsA(isA<ApiException>()));
      expect(api.patches, hasLength(1));
    });

    test('errors: a Viewer is not told to sign in again', () {
      String text(int status, [String? code, String? message]) =>
          agentEditError(l, ApiException(status, code, message));
      expect(text(403, null, 'viewers are read-only'), l.agentErrNoEdit);
      expect(text(403, null, 'cannot edit this agent'), l.agentErrNoEdit);
      expect(text(403, null, 'this token is limited to read-only access'), l.readOnlyGrant);
      expect(text(409, 'AGENT_CHANGED'), l.agentErrChanged);
      expect(text(409, null, 'agent move is in progress; retry the edit'), l.agentErrBusy);
      expect(text(400), l.agentErrRefused);
      expect(agentEditError(l, NetworkException()), l.errNetwork);
    });

    test('the list takes a saved agent, in its place by name', () {
      final data = OrgData(FakeAgentApi(), 'org', null)
        ..agents = [Agent.fromJson(agentJson()), Agent.fromJson({'id': 'a2', 'name': 'other'})];
      data.putAgent(Agent.fromJson(agentJson({'displayName': 'Zed'})));
      expect(data.agents!.map((a) => a.label), ['other', 'Zed']);
      data.dispose();
    });
  });

  /// The page on a phone or the Mac, once its first reads are done.
  Future<FakeAgentApi> open(WidgetTester tester, {FakeAgentApi? api, bool canWrite = true, String? console}) async {
    final a = api ?? FakeAgentApi();
    final app = FakeAgentApp(a, canWrite: canWrite, consoleOrigin: console ?? 'https://console.example.test');
    await tester.pumpWidget(wrapAgentApp(app, AgentDetailScreen(agent: agentOf(a))));
    await tester.pumpAndSettle();
    return a;
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  final save = find.widgetWithText(FilledButton, l.agentEditSave);
  bool canSave(WidgetTester t) => t.widget<FilledButton>(save).onPressed != null;

  void on(String name, TargetPlatform platform, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await body(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    on('${platform.name}: name and description are edited and shown at once', platform, (tester) async {
      final api = await open(tester);
      await tester.tap(find.byTooltip(l.agentEditBasics));
      await tester.pumpAndSettle();
      expect(canSave(tester), isFalse);
      await tester.enterText(field(l.agentDisplayName), 'Release bot');
      await tester.enterText(field(l.agentDescription), '');
      await tester.pump();
      expect(canSave(tester), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.patches, [
        {'displayName': 'Release bot', 'description': null, 'expectedLastModifiedAt': base}
      ]);
      expect(save, findsNothing);
      expect(find.text('Release bot'), findsWidgets);
      expect(find.text('Ships the releases.'), findsNothing);
      expect(find.text(l.agentEditSaved), findsOneWidget);
    });
  }

  testWidgets('no editing and no console entry without edit rights or write access', (tester) async {
    await open(tester, api: FakeAgentApi(agent: agentJson({'canEdit': false})));
    expect(find.byTooltip(l.agentEditBasics), findsNothing);
    expect(find.text(l.agentConsoleTitle), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await open(tester, canWrite: false);
    expect(find.byTooltip(l.agentEditBasics), findsNothing);
    expect(find.text(l.agentConsoleTitle), findsNothing);
  });

  testWidgets('a built-in agent keeps its name', (tester) async {
    final api = await open(tester, api: FakeAgentApi(agent: agentJson({'builtin': true})));
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field(l.agentDisplayName)).enabled, isFalse);
    expect(find.text(l.agentBuiltinName), findsOneWidget);
    await tester.enterText(field(l.agentDescription), 'New');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect((api.patches.single! as Map).keys, isNot(contains('displayName')));
  });

  testWidgets('a conflict loses neither side: mine stays typed, theirs is shown, then I decide', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    await tester.enterText(field(l.agentDisplayName), 'Mine');
    await tester.pump();
    api.beforeWrite = () => api.change({'displayName': 'Theirs', 'description': 'Their text'});
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.agentRow['displayName'], 'Theirs');
    expect(find.text(l.agentErrChanged), findsOneWidget);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text(l.agentNowReads('Theirs')), findsOneWidget);
    // The field I left alone follows theirs and is not sent back.
    expect(tester.widget<TextField>(field(l.agentDescription)).controller!.text, 'Their text');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect((api.patches.last! as Map)['displayName'], 'Mine');
    expect((api.patches.last! as Map).containsKey('description'), isFalse);
    expect(api.agentRow['description'], 'Their text');
  });

  testWidgets('a failed save keeps the edits, also after the sheet was closed', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    await tester.enterText(field(l.agentDisplayName), 'Offline name');
    await tester.pump();
    api.writeError = NetworkException();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text(l.errNetwork), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    expect(find.text('Offline name'), findsOneWidget);
    expect(canSave(tester), isTrue);
  });

  testWidgets('opened again after someone else changed it: their text is shown before anything is saved', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    await tester.enterText(field(l.agentDescription), 'My text');
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    api.change({'description': 'Console text'});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    // Twice: closing without a decision does not make the note go away.
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip(l.agentEditBasics));
      await tester.pumpAndSettle();
      expect(find.text('My text'), findsOneWidget);
      expect(find.text(l.agentNowReads('Console text')), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    }
    expect(api.patches, isEmpty);
  });

  testWidgets('opened again with the agent unreadable: Save is still refused over a change', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    await tester.enterText(field(l.agentDescription), 'My text');
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    api.change({'description': 'Console text'});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    api.readError = NetworkException();
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    api.readError = null;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.agentRow['description'], 'Console text');
    expect(find.text(l.agentNowReads('Console text')), findsOneWidget);
  });

  testWidgets('closed while it saves: the page under the sheet stays', (tester) async {
    final api = await open(tester);
    await tester.tap(find.byTooltip(l.agentEditBasics));
    await tester.pumpAndSettle();
    await tester.enterText(field(l.agentDisplayName), 'Late');
    await tester.pump();
    final answer = api.writeGate = Completer<void>();
    await tester.tap(save);
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 20));
    answer.complete();
    await tester.pumpAndSettle();
    expect(api.agentRow['displayName'], 'Late');
    expect(find.byType(AgentDetailScreen), findsOneWidget);
    expect(find.text('Late'), findsWidgets);
  });

  testWidgets('back in front: the agent is read again', (tester) async {
    final api = await open(tester);
    final before = api.reads;
    api.change({'displayName': 'Renamed in the console'});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.reads, before + 1);
    expect(find.text('Renamed in the console'), findsWidgets);
  });

  group('console', () {
    late UrlLauncherPlatform was;
    setUp(() => was = UrlLauncherPlatform.instance);
    tearDown(() => UrlLauncherPlatform.instance = was);

    Future<_Launcher> tapEntry(WidgetTester tester, _Launcher launcher) async {
      UrlLauncherPlatform.instance = launcher;
      await open(tester);
      await tester.scrollUntilVisible(find.byType(AgentConsoleCard), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text(l.agentConsoleTitle));
      await tester.pumpAndSettle();
      return launcher;
    }

    const link = 'https://console.example.test/acme/agents/a1?edit=placement';
    on('Android: a Custom Tab', TargetPlatform.android, (tester) async {
      final o = await tapEntry(tester, _Launcher());
      expect(o.opened, [(link, PreferredLaunchMode.inAppBrowserView)]);
    });
    on('Android without Custom Tabs: the browser, never a web view', TargetPlatform.android, (tester) async {
      final o = await tapEntry(tester, _Launcher(customTabs: false));
      expect(o.opened, [(link, PreferredLaunchMode.externalApplication)]);
    });
    on('iPhone: Safari', TargetPlatform.iOS, (tester) async {
      final o = await tapEntry(tester, _Launcher());
      expect(o.opened, [(link, PreferredLaunchMode.externalApplication)]);
    });
    on('the Mac: the default browser', TargetPlatform.macOS, (tester) async {
      final o = await tapEntry(tester, _Launcher());
      expect(o.opened, [(link, PreferredLaunchMode.externalApplication)]);
    });
    testWidgets('no browser: it says so', (tester) async {
      await tapEntry(tester, _Launcher(opens: false));
      expect(find.text(l.agentConsoleFailed), findsOneWidget);
    });
  });
}
