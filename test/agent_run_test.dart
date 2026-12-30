import 'dart:async';

import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/runtime_catalog.dart';
import 'package:agentconnect/features/agents/agent_detail_screen.dart';
import 'package:agentconnect/features/agents/agent_run_sheet.dart';
import 'package:agentconnect/features/agents/choice_sheet.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agent_fakes.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  final profiles = RuntimeProfile.listFromJson([claudeProfile, codexProfile]);
  final claude = profiles.first, codex = profiles.last;

  group('choices', () {
    test('effort follows the model: kept, else its default, else the nearest level', () {
      final opus = claude.capability('claude-opus'), haiku = claude.capability('claude-haiku');
      expect(effortFor(opus, 'max'), 'max');
      expect(effortFor(opus, 'medium'), 'high'); // its default
      expect(effortFor(opus, null), isNull);
      expect(effortFor(haiku, 'max'), isNull);
      const noDefault = ModelCapability(id: 'x', efforts: [RuntimeOption('low'), RuntimeOption('max')]);
      expect(effortFor(noDefault, 'high'), 'low'); // down first
      expect(effortFor(noDefault, 'minimal'), 'low'); // then up
      expect(effortFor(noDefault, 'invented'), isNull);
    });

    test('another runtime starts model, effort and mode over', () {
      const mine = RunChoice(
          runtime: 'claude-acp', model: 'claude-opus', effort: 'max', fastMode: true, permissionMode: 'default');
      final next = mine.withRuntime(codex);
      expect(next, const RunChoice(runtime: 'codex-acp', fastMode: true, permissionMode: 'agent'));
      expect(codex.preferredModel, 'gpt-codex');
      expect(mine.withRuntime(claude), same(mine));
    });

    test('the mode of a new runtime: automatic, else never asking, else its default', () {
      RuntimeProfile p(String id, List<String> modes, [String? dflt]) => RuntimeProfile(
          runtime: id, permissionModes: [for (final m in modes) RuntimeOption(m)], defaultPermissionMode: dflt);
      expect(p('claude-acp', ['default', 'bypassPermissions', 'auto']).switchPermissionMode, 'auto');
      expect(p('claude-acp', ['default', 'bypassPermissions']).switchPermissionMode, 'bypassPermissions');
      expect(p('other', ['a', 'b'], 'b').switchPermissionMode, 'b');
      expect(p('other', ['a', 'b'], 'gone').switchPermissionMode, 'a');
      // None reported: what the server itself would pick, so the sheet can warn about it.
      expect(p('dsh-acp', []).switchPermissionMode, 'danger-full-access');
      expect(p('other', []).switchPermissionMode, isNull);
      expect(neverAsks('danger-full-access'), isTrue);
      expect(neverAsks('auto'), isFalse);
      expect(neverAsks(null), isFalse);
    });

    test('a strategy has models of its own', () {
      final p = RuntimeProfile.fromJson({
        ...claudeProfile,
        'unavailableReason': 'image-binary-missing',
        'strategies': {
          'host': {'available': true, 'models': ['claude-haiku']},
          'microsandbox': {'available': false},
        },
      });
      expect(p.under('host').models, ['claude-haiku']);
      expect(p.under('host').missing, isFalse);
      expect(p.under('microsandbox').missing, isTrue);
      expect(p.under('docker').models, claude.models);
      expect(p.under(null).models, claude.models);
    });

    test('an alias shows once, under the id the agent has', () {
      final all = RuntimeProfile.listFromJson([
        {'runtime': 'claude-acp'},
        {'runtime': 'claude', 'aliasOf': 'claude-acp'},
        {'runtime': 'codex-acp'},
      ]);
      expect(selectableRuntimes(all, 'codex-acp').map((p) => p.runtime), ['claude-acp', 'codex-acp']);
      expect(selectableRuntimes(all, 'claude').map((p) => p.runtime), ['claude', 'codex-acp']);
    });

    test('a choice merged with another change is made to fit again', () {
      final onHaiku = Agent.fromJson(agentJson({'model': 'claude-haiku', 'permissionMode': 'default'}));
      RunChoice mine(String? model, {String? effort, bool fast = false, String mode = 'default', String rt = 'claude-acp'}) =>
          RunChoice(runtime: rt, model: model, effort: effort, fastMode: fast, permissionMode: mode);
      // Haiku has no efforts and no Fast mode.
      expect(mine('claude-haiku', effort: 'max', fast: true).settled(onHaiku, profiles), RunChoice.of(onHaiku));
      expect(mine('claude-opus', effort: 'max', fast: true).settled(onHaiku, profiles).effort, 'max');
      // Not offered any more, as after a move to another daemon.
      expect(mine('gone').settled(onHaiku, profiles), RunChoice.of(onHaiku));
      expect(mine('claude-haiku', mode: 'gone').settled(onHaiku, profiles), RunChoice.of(onHaiku));
      expect(mine(null, rt: 'codex-acp', mode: 'agent').settled(onHaiku, [claude]), RunChoice.of(onHaiku));
      expect(mine(null, rt: 'codex-acp', mode: 'agent').settled(onHaiku, profiles).runtime, 'codex-acp');
      final notThere = RuntimeProfile.fromJson({
        ...codexProfile,
        'strategies': {
          'microsandbox': {'available': false}
        }
      }).under('microsandbox');
      expect(mine(null, rt: 'codex-acp', mode: 'agent').settled(onHaiku, [claude, notThere]), RunChoice.of(onHaiku));
      // Read-only model: a permission mode of the saved runtime is all that is left.
      expect(mine('claude-opus', effort: 'max', mode: 'auto').settled(onHaiku, profiles, locked: true).changesTo(onHaiku),
          {'permissionMode': 'auto'});
      expect(mine(null, rt: 'codex-acp', mode: 'agent').settled(onHaiku, profiles, locked: true), RunChoice.of(onHaiku));
      // Lists not known: nothing is dropped. Nothing chosen: nothing changes, whatever is saved.
      expect(mine('gone', effort: 'max').settled(onHaiku, null), mine('gone', effort: 'max'));
      final odd = Agent.fromJson(agentJson({'model': 'claude-haiku', 'reasoningEffort': 'max'}));
      expect(RunChoice.of(odd).settled(odd, profiles), RunChoice.of(odd));
      expect(RunChoice.of(odd).withPermission('auto').settled(odd, profiles).effort, 'max');
    });

    test('only what differs is saved; a new runtime always sends its mode', () {
      final a = Agent.fromJson(agentJson({'reasoningEffort': 'low', 'permissionMode': 'auto', 'fastMode': null}));
      expect(RunChoice.of(a).changesTo(a), isEmpty);
      expect(RunChoice.of(a).withModel(claude, 'claude-opus').changesTo(a), {'model': 'claude-opus'});
      final b = Agent.fromJson(agentJson({'permissionMode': 'agent'}));
      expect(RunChoice.of(b).withRuntime(codex).changesTo(b),
          {'runtime': 'codex-acp', 'model': null, 'permissionMode': 'agent'});
    });
  });

  Future<FakeAgentApi> open(WidgetTester tester, [FakeAgentApi? api]) async {
    tester.view
      ..physicalSize = const Size(1125, 3000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final a = api ?? FakeAgentApi(agent: agentJson({'permissionMode': 'default', 'reasoningEffort': 'medium'}));
    final app = FakeAgentApp(a);
    await app.withLists();
    addTearDown(() => app.orgData?.dispose());
    await tester.pumpWidget(wrapAgentApp(app, AgentDetailScreen(agent: agentOf(a))));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.fieldModel));
    await tester.pumpAndSettle();
    expect(find.byType(AgentRunSheet), findsOneWidget);
    return a;
  }

  Finder row(String label) =>
      find.descendant(of: find.byType(AgentRunSheet), matching: find.widgetWithText(SettingRow, label));
  Finder mode(String label) => find.widgetWithText(ChoiceRow, label);
  String shown(WidgetTester t, String label) => t.widget<SettingRow>(row(label)).value;
  bool opens(WidgetTester t, String label) => t.widget<SettingRow>(row(label)).onTap != null;
  Future<void> pick(WidgetTester tester, String label, String value) async {
    await tester.tap(row(label));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceRow, value));
    await tester.pumpAndSettle();
  }

  final save = find.widgetWithText(FilledButton, l.agentEditSave);
  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(save);
    await tester.pumpAndSettle();
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android, TargetPlatform.macOS]) {
    testWidgets('${platform.name}: another model takes its effort along, saved together', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final api = await open(tester);
        expect(shown(tester, l.effort), 'Medium');
        expect(find.text(l.agentFastMode), findsNothing);
        await pick(tester, l.fieldModel, 'claude-opus');
        expect(shown(tester, l.effort), 'High');
        await tester.tap(find.text(l.agentFastMode));
        await tester.pumpAndSettle();
        await tapSave(tester);
        expect(api.patches.single, {
          'model': 'claude-opus',
          'reasoningEffort': 'high',
          'fastMode': true,
          'expectedLastModifiedAt': '2026-12-30T08:00:00.000Z',
        });
        expect(find.byType(AgentRunSheet), findsNothing);
        expect(find.text('claude-opus'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('another runtime: login note, its own model and mode; choosing back restores what is saved',
      (tester) async {
    await open(tester);
    await pick(tester, l.fieldRuntime, 'Codex');
    expect(find.text(l.agentRuntimeLogin), findsOneWidget);
    expect(shown(tester, l.fieldModel), 'gpt-codex');
    expect(tester.widget<ChoiceRow>(mode('Auto review')).selected, isTrue);
    await pick(tester, l.fieldRuntime, 'Claude Code');
    expect(shown(tester, l.fieldModel), 'claude-sonnet');
    expect(tester.widget<ChoiceRow>(mode('Manual')).selected, isTrue);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
  });

  testWidgets('a mode that never asks is confirmed first; Cancel saves nothing', (tester) async {
    final api = await open(tester);
    await tester.tap(mode('Bypass permissions'));
    await tester.pumpAndSettle();
    await tapSave(tester);
    expect(find.text(l.agentNeverAskTitle('Deploy bot')), findsOneWidget);
    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    expect(api.patches, isEmpty);
    await tapSave(tester);
    await tester.tap(find.text(l.agentNeverAskConfirm));
    await tester.pumpAndSettle();
    expect((api.patches.single! as Map)['permissionMode'], 'bypassPermissions');
  });

  testWidgets('no question again when a never-asking agent only changes its model', (tester) async {
    final api = await open(tester, FakeAgentApi(agent: agentJson({'permissionMode': 'bypassPermissions'})));
    await pick(tester, l.fieldModel, 'claude-haiku');
    await tapSave(tester);
    expect(api.patches, hasLength(1));
  });

  testWidgets('By decision: the model is read-only, the permission mode is not', (tester) async {
    final api = await open(
        tester,
        FakeAgentApi(
            agent: agentJson({
          'permissionMode': 'default',
          'modelSelection': {'decisionId': 'd', 'rules': <Object>[]}
        })));
    expect(find.text(l.agentByDecisionNote), findsOneWidget);
    expect(opens(tester, l.fieldModel), isFalse);
    expect(opens(tester, l.fieldRuntime), isFalse);
    await tester.tap(mode('Auto'));
    await tester.pumpAndSettle();
    await tapSave(tester);
    expect((api.patches.single! as Map).keys, ['permissionMode', 'expectedLastModifiedAt']);
  });

  testWidgets('saved provider keys: read-only on a daemon, ignored on Cloud', (tester) async {
    final keys = {'permissionMode': 'default', 'modelProvider': 'openai'};
    await open(tester, FakeAgentApi(agent: agentJson(keys)));
    expect(find.text(l.agentCredentialsNote), findsOneWidget);
    expect(opens(tester, l.fieldModel), isFalse);
    await tester.pumpWidget(const SizedBox());
    final cloud = FakeAgentApi(agent: agentJson({...keys, 'placementKind': 'set', 'setId': 'pool', 'daemonId': null}))
      ..daemons = [
        daemonJson({'cloud': true, 'memberSetId': 'pool'})
      ];
    await open(tester, cloud);
    expect(find.text(l.agentCredentialsNote), findsNothing);
    expect(opens(tester, l.fieldModel), isTrue);
  });

  testWidgets('a group: an online member stands in for it', (tester) async {
    final api = FakeAgentApi(agent: agentJson({'placementKind': 'set', 'setId': 'g', 'daemonId': null}))
      ..daemons = [
        daemonJson({'daemonId': 'off', 'memberSetId': 'g', 'status': 'offline', 'runtimeProfiles': <Object>[]}),
        daemonJson({'daemonId': 'on', 'memberSetId': 'g'}),
      ];
    await open(tester, api);
    expect(api.calls.map((c) => c.$2), contains('/orgs/org/daemons/on'));
    expect(opens(tester, l.fieldModel), isTrue);
  });

  testWidgets('choices that can\'t be read: the current values, and a way to try again', (tester) async {
    final api = FakeAgentApi(agent: agentJson({'permissionMode': 'auto'}))..daemonError = ApiException(404);
    await open(tester, api);
    expect(find.text(l.agentChoicesFailed), findsOneWidget);
    expect(shown(tester, l.fieldModel), 'claude-sonnet');
    expect(shown(tester, l.agentPermissionMode), 'Auto');
    expect(opens(tester, l.fieldModel), isFalse);
    api.daemonError = null;
    await tester.tap(find.text(l.tryAgain));
    await tester.pumpAndSettle();
    expect(opens(tester, l.fieldModel), isTrue);
  });

  testWidgets('a conflict keeps my model and takes their mode; saving again sends only mine', (tester) async {
    final api = await open(tester);
    await pick(tester, l.fieldModel, 'claude-haiku');
    api.beforeWrite = () => api.change({'permissionMode': 'auto'});
    await tapSave(tester);
    expect(find.text(l.agentErrChanged), findsOneWidget);
    expect(shown(tester, l.fieldModel), 'claude-haiku');
    expect(tester.widget<ChoiceRow>(mode('Auto')).selected, isTrue);
    await tapSave(tester);
    expect((api.patches.last! as Map).containsKey('permissionMode'), isFalse);
    expect(api.agentRow['model'], 'claude-haiku');
    expect(api.agentRow['permissionMode'], 'auto');
  });

  testWidgets('a conflict over the runtime starts the choices over', (tester) async {
    final api = await open(tester);
    await pick(tester, l.fieldModel, 'claude-haiku');
    api.beforeWrite = () => api.change({'runtime': 'codex-acp', 'model': null, 'permissionMode': 'agent'});
    await tapSave(tester);
    expect(find.text(l.agentErrRuntimeChanged), findsOneWidget);
    expect(shown(tester, l.fieldRuntime), 'Codex');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
  });

  void resume(WidgetTester tester) => tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

  testWidgets('opened again after someone else changed it: it says so, and my choice is kept', (tester) async {
    final api = await open(tester);
    await pick(tester, l.fieldModel, 'claude-opus');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    api.change({'model': 'claude-haiku'});
    resume(tester);
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text(l.fieldModel));
      await tester.pumpAndSettle();
      expect(shown(tester, l.fieldModel), 'claude-opus');
      expect(find.text(l.agentErrChanged), findsOneWidget);
      if (i == 0) {
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
    }
    await tapSave(tester);
    expect(api.agentRow['model'], 'claude-opus');
    expect(find.byType(AgentRunSheet), findsNothing);
  });

  testWidgets('a conflict that leaves an effort the new model lacks: it is dropped, not saved', (tester) async {
    final api = await open(tester,
        FakeAgentApi(agent: agentJson({'model': 'claude-opus', 'reasoningEffort': 'high', 'permissionMode': 'default'})));
    await pick(tester, l.effort, 'Max');
    api.beforeWrite = () => api.change({'model': 'claude-haiku', 'reasoningEffort': null});
    await tapSave(tester);
    expect(shown(tester, l.fieldModel), 'claude-haiku');
    expect(row(l.effort), findsNothing);
    expect(find.text(l.agentErrRuntimeChanged), findsOneWidget);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(api.agentRow['reasoningEffort'], isNull);
  });

  testWidgets('a model draft is dropped when a Decision picks the model meanwhile', (tester) async {
    final api = await open(tester);
    await pick(tester, l.fieldModel, 'claude-opus');
    await tester.tap(mode('Auto'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    api.change({
      'modelSelection': {'decisionId': 'd', 'rules': <Object>[]}
    });
    resume(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.fieldModel));
    await tester.pumpAndSettle();
    expect(shown(tester, l.fieldModel), l.agentByDecision);
    await tapSave(tester);
    expect((api.patches.single! as Map).keys, unorderedEquals(['permissionMode', 'expectedLastModifiedAt']));
  });

  testWidgets('closed while it saves: the page under the sheet stays', (tester) async {
    final api = await open(tester);
    await pick(tester, l.fieldModel, 'claude-opus');
    final answer = api.writeGate = Completer<void>();
    await tester.tap(save);
    await tester.pump();
    await tester.tap(find.byTooltip('Close'));
    await tester.pump(const Duration(milliseconds: 20));
    answer.complete();
    await tester.pumpAndSettle();
    expect(api.agentRow['model'], 'claude-opus');
    expect(find.byType(AgentDetailScreen), findsOneWidget);
  });

  testWidgets('the page\'s values line up on the right, and go under their label at twice the text size', (tester) async {
    tester.view
      ..physicalSize = const Size(1125, 3600)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    // The app's own fonts: the test font is so wide that nothing would fit beside anything.
    for (final (family, file) in [('Geist', 'Geist-Regular'), ('GeistMono', 'GeistMono-Regular')]) {
      await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file.ttf'))).load();
    }
    final api = FakeAgentApi(agent: agentJson({'permissionMode': 'default'}));
    await tester.pumpWidget(wrapAgentApp(FakeAgentApp(api), AgentDetailScreen(agent: agentOf(api))));
    await tester.pumpAndSettle();
    final model = find.text('claude-sonnet'), manual = find.text(permissionModeName(l, 'claude-acp', 'default'));
    // Both rows can be tapped, so both end in a chevron.
    expect(tester.getTopRight(model).dx, moreOrLessEquals(tester.getTopRight(find.text('Claude Code')).dx, epsilon: 0.5));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(tester.getSize(manual).width, greaterThan(50));
    expect(tester.getTopLeft(manual).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.text(l.agentPermissionMode)).dy));
  });
}
