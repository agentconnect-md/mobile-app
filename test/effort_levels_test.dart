import 'dart:convert';

import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/api/runtime_catalog.dart';
import 'package:agentconnect/core/api/runtime_efforts.dart';
import 'package:agentconnect/core/api/runtime_models.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/core/webchat/chat_controller.dart';
import 'package:agentconnect/features/agents/agent_detail_screen.dart';
import 'package:agentconnect/features/agents/agent_run_sheet.dart';
import 'package:agentconnect/features/agents/choice_sheet.dart';
import 'package:agentconnect/features/chat/run_settings.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agent_fakes.dart';

// The effort levels offered for an agent and in a chat, by the web console's rules.

/// As the daemon in Cloud reports it: levels for `default` only, nothing about sonnet, and none for haiku.
const _profile = {
  'runtime': 'claude-acp',
  'models': ['default', 'sonnet', 'haiku'],
  'modelCatalog': {
    'defaultModel': 'default',
    'models': [
      {
        'id': 'default',
        'name': 'Default (recommended)',
        'efforts': [
          {'value': 'default'},
          {'value': 'low'},
          {'value': 'xhigh'},
        ],
      },
      {'id': 'sonnet', 'name': 'Sonnet 5.6'},
      {'id': 'haiku', 'name': 'Haiku 5.5', 'efforts': <Object>[]},
    ],
  },
};

/// An older server names the models only.
const _older = {
  'runtime': 'claude-acp',
  'models': ['default', 'sonnet'],
};

const _all = ['low', 'medium', 'high', 'xhigh', 'max', 'ultracode'];

void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  test('the fixed list belongs to the runtime', () {
    expect(fixedEfforts('claude-acp'), _all);
    expect(fixedEfforts('something-new'), _all);
    expect(fixedEfforts('codex-acp'), ['low', 'medium', 'high', 'xhigh']);
    expect(fixedEfforts('codex'), fixedEfforts('codex-acp'));
    expect(fixedEfforts('opencode'), isEmpty);
    expect(fixedEfforts(null), isEmpty);
    expect([for (final e in _all) effortLabel(l, 'claude-acp', e)],
        ['Low', 'Medium', 'High', 'Extra', 'Max', 'Ultracode']);
    expect([for (final e in fixedEfforts('codex')) effortLabel(l, 'codex', e)],
        ['Light', 'Medium', 'High', 'Extra High']);
  });

  test('the level shown: the stored one, else "default", else the model\'s own default', () {
    expect(effortShown('max', ['low'], 'low'), 'max');
    expect(effortShown(null, ['default', 'low'], 'low'), 'default');
    expect(effortShown('', ['low', 'high'], 'high'), 'high');
    expect(effortShown(null, ['low'], 'high'), isNull);
    expect(effortShown(null, _all, null), isNull);
  });

  test('the level kept: the same, else the default, else the nearest', () {
    expect(effortAfter('max', _all, null), 'max');
    expect(effortAfter('medium', ['low', 'high'], 'high'), 'high');
    expect(effortAfter('high', ['low', 'max'], null), 'low'); // down first
    expect(effortAfter('minimal', ['low', 'max'], null), 'low'); // then up
    expect(effortAfter('invented', _all, null), isNull);
    expect(effortAfter('max', const [], null), isNull);
    expect(effortAfter(null, _all, 'high'), isNull);
  });

  List<String> levels(RuntimeProfile p, String? model) => [for (final e in p.efforts(model)) e.value];

  test('an agent: nothing reported, an empty list, a reported list, an older server', () {
    final p = RuntimeProfile.fromJson(_profile);
    expect(levels(p, 'sonnet'), _all);
    expect(levels(p, 'haiku'), isEmpty);
    expect(levels(p, 'default'), ['default', 'low', 'xhigh']);
    expect(levels(p, null), ['default', 'low', 'xhigh']);
    expect(levels(RuntimeProfile.fromJson(_older), 'sonnet'), _all);
    const max = RunChoice(runtime: 'claude-acp', model: 'sonnet', effort: 'max');
    expect(max.withModel(p, 'default').effort, 'xhigh');
    expect(max.withModel(p, 'haiku').effort, isNull);
  });

  group('a chat', () {
    final offer = RuntimeOffer.fromProfile(_profile);
    final agent = Agent.fromJson(agentJson({'model': 'sonnet', 'reasoningEffort': 'high'}));
    final all = _all.join(' ');
    (String?, String?) of(RunDefaults d, [RuntimeOffer? o, ChatController? chat]) {
      final r = RunOptions.of(chat, d, o ?? offer);
      return (r.efforts?.join(' '), r.effort);
    }

    test('offers the same levels, once there is one to mark', () {
      expect(of(RunDefaults(model: 'claude-sonnet-5-6', agent: agent)), (all, 'high'));
      expect(of(RunDefaults(model: 'sonnet', effort: 'max', agent: agent)).$2, 'max');
      expect(of(RunDefaults(model: 'haiku', agent: agent)).$1, isNull);
      expect(of(RunDefaults(model: 'sonnet', agent: agent), RuntimeOffer.fromProfile(_older)), (all, 'high'));
      final unset = Agent.fromJson(agentJson({'model': 'sonnet'}));
      expect(of(RunDefaults(model: 'sonnet', agent: unset)), (null, null));
      expect(of(RunDefaults(model: 'default', agent: unset)), ('default low xhigh', 'default'));
      expect(of(RunDefaults(agent: unset)), ('default low xhigh', 'default'));
      final byDecision = Agent.fromJson(agentJson({
        'reasoningEffort': 'high',
        'modelSelection': {'decisionId': 'd', 'rules': <Object>[]}
      }));
      expect(of(RunDefaults(model: 'sonnet', agent: byDecision)).$1, isNull);
    });

    test('what the session reports counts, for the model it reported it for', () {
      final sent = <Map<String, dynamic>>[];
      final chat = ChatController(client: FakeAgentApi(), orgId: 'org', agentId: 'a1')
        ..debugConnect((s) => sent.add(jsonDecode(s) as Map<String, dynamic>));
      addTearDown(chat.dispose);
      chat.debugFrame(jsonEncode({
        'type': 'ready',
        'conversationId': 'c',
        'participants': [
          {'agentId': 'a1', 'name': 'A'}
        ],
        'features': <String>[],
      }));
      chat.debugFrame(jsonEncode({
        'type': 'output',
        'output': {
          'conversationId': 'c',
          'turnId': 't',
          'agentId': 'a1',
          'index': 0,
          'status': {'model': 'default', 'effort': 'max', 'efforts': ['low', 'max']}
        }
      }));
      sent.clear();
      final d = RunDefaults(model: 'default', agent: agent);
      expect(of(d, null, chat), ('low max', 'max'));

      RunOptions.setModel(chat, d, offer, 'default'); // the one that runs
      expect(of(d, null, chat), ('low max', 'max'));
      expect(sent, isEmpty);
      RunOptions.setModel(chat, d, offer, 'sonnet');
      expect(of(d, null, chat), (all, 'max'));
      expect(sent, [
        {'type': 'set_model', 'model': 'sonnet'}
      ]);
      RunOptions.setModel(chat, d, offer, 'haiku');
      expect(of(d, null, chat), (null, null));
      expect(sent.skip(1), [
        {'type': 'set_model', 'model': 'haiku'},
        {'type': 'set_effort', 'effort': ''},
      ]);
    });

    test('an agent in Cloud: read from an online daemon there', () async {
      final api = FakeAgentApi()
        ..daemons = [
          daemonJson({'daemonId': 'off', 'cloud': true, 'memberSetId': 'pool', 'status': 'offline'}),
          daemonJson({'daemonId': 'on', 'cloud': true, 'memberSetId': 'pool', 'runtimeProfiles': [_profile]}),
        ];
      final data = OrgData(api, 'org', null);
      addTearDown(data.dispose);
      final a = Agent.fromJson(agentJson({'placementKind': 'set', 'setId': 'pool', 'daemonId': null}));
      await data.loadModels(a);
      expect(api.calls.map((c) => c.$2), contains('/orgs/org/daemons/on'));
      expect(data.offerOf(a).models.map((m) => m.id), ['default', 'sonnet', 'haiku']);
    });
  });

  testWidgets('the sheet: a fixed level is saved, and dropped with a model that has none', (tester) async {
    tester.view
      ..physicalSize = const Size(1125, 3000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = FakeAgentApi(agent: agentJson({'model': 'haiku', 'permissionMode': 'default'}))
      ..daemons = [
        daemonJson({'runtimeProfiles': [_profile]})
      ];
    final app = FakeAgentApp(api);
    await app.withLists();
    addTearDown(() => app.orgData?.dispose());
    await tester.pumpWidget(wrapAgentApp(app, AgentDetailScreen(agent: agentOf(api))));
    await tester.pumpAndSettle();
    Finder row(String label) =>
        find.descendant(of: find.byType(AgentRunSheet), matching: find.widgetWithText(SettingRow, label));
    Future<void> tap(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text(l.fieldModel));
    expect(row(l.effort), findsNothing);
    await tap(row(l.fieldModel));
    await tap(find.widgetWithText(ChoiceRow, 'sonnet'));
    expect(tester.widget<SettingRow>(row(l.effort)).value, l.agentModeRuntimeDefault);
    await tap(row(l.effort));
    expect(find.widgetWithText(ChoiceRow, 'Ultracode'), findsOneWidget);
    await tap(find.widgetWithText(ChoiceRow, 'Extra'));
    await tap(find.widgetWithText(FilledButton, l.agentEditSave));
    expect(api.agentRow['reasoningEffort'], 'xhigh');

    await tap(find.text(l.fieldModel));
    expect(tester.widget<SettingRow>(row(l.effort)).value, 'Extra');
    await tap(row(l.fieldModel));
    await tap(find.widgetWithText(ChoiceRow, 'haiku'));
    expect(row(l.effort), findsNothing);
    await tap(find.widgetWithText(FilledButton, l.agentEditSave));
    expect((api.agentRow['model'], api.agentRow['reasoningEffort']), ('haiku', null));
  });

  testWidgets('the chat\'s settings list the levels on a narrow phone', (tester) async {
    tester.view
      ..physicalSize = const Size(1125, 2436)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final chat = ChatController(client: FakeAgentApi(), orgId: 'org', agentId: 'a1');
    addTearDown(chat.dispose);
    final agent = Agent.fromJson(agentJson({'model': 'sonnet', 'reasoningEffort': 'high'}));
    await tester.pumpWidget(wrapAgentApp(
        FakeAgentApp(FakeAgentApi()),
        Builder(
          builder: (context) => TextButton(
              onPressed: () => showRunSettings(context,
                  chat: chat,
                  defaults: RunDefaults(model: 'sonnet', agent: agent),
                  offer: RuntimeOffer.fromProfile(_profile)),
              child: const Text('open')),
        )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<Segmented<String>>(find.byType(Segmented<String>)).value, 'high');
    await tester.tap(find.text('Extra'));
    await tester.pumpAndSettle();
    expect(tester.widget<Segmented<String>>(find.byType(Segmented<String>)).value, 'xhigh');
    await tester.tap(find.text('Haiku 5.5'));
    await tester.pumpAndSettle();
    expect(find.byType(Segmented<String>), findsNothing);
  });
}
