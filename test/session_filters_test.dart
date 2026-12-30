import 'package:agentconnect/core/api/api_client.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/auth/oauth_session.dart';
import 'package:agentconnect/features/agents/agents_screen.dart';
import 'package:agentconnect/features/files/agent_workspace_screen.dart';
import 'package:agentconnect/features/sessions/session_filters.dart';
import 'package:agentconnect/l10n/app_localizations.dart';
import 'package:agentconnect/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Anonymized fixture shaped like GET /orgs/{org}/sessions/facets.
const facetsJson = {
  'agents': ['a1', 'a2', 'gone'],
  'agentNames': {'a1': 'deploy-bot', 'gone': 'old-bot'},
  'integrations': ['slack', 'webchat', 'github'],
  'channels': [
    {'value': 'C1', 'platform': 'slack', 'integration': 'slack', 'name': 'deploys', 'triggeredByName': null},
    {'value': 'D9', 'platform': 'slack', 'integration': 'slack', 'name': null, 'triggeredByName': 'Dana'},
    {'value': 'conv-1', 'platform': 'webchat', 'integration': 'webchat', 'name': null, 'triggeredByName': null},
    {'value': 'conv-2', 'platform': 'webchat', 'integration': 'webchat', 'name': null, 'triggeredByName': null},
    {'value': 'h1', 'platform': 'hook', 'integration': 'github', 'name': null, 'triggeredByName': null},
  ],
  'triggers': [
    {'value': 'u-me', 'integration': 'webchat', 'name': 'Me Myself', 'hookKind': null, 'githubRepoId': null},
    {'value': 'u-2', 'integration': 'slack', 'name': 'Bo', 'hookKind': null, 'githubRepoId': null},
    {'value': 'a2', 'integration': 'webchat', 'name': null, 'hookKind': null, 'githubRepoId': null},
    {'value': 'hook:h1', 'integration': 'github', 'name': 'acme/api', 'hookKind': 'github', 'githubRepoId': '42'},
    {'value': 'hook:h2', 'integration': 'github', 'name': 'acme/api', 'hookKind': 'github', 'githubRepoId': '42'},
    {'value': 'cron:0123456789ab', 'integration': 'schedule', 'name': null, 'hookKind': null, 'githubRepoId': null},
  ],
};

const agents = [
  Agent(id: 'a1', name: 'deploy-bot'),
  Agent(id: 'a2', name: 'review', displayName: 'Review bot'),
  Agent(id: 'a3', name: 'idle-bot'),
];

class _NoTokens implements TokenProvider {
  @override
  Future<String> accessToken() async => 't';
  @override
  Future<bool> refreshAfter401(String rejected) async => false;
  @override
  bool get canWrite => true;
}

/// Answers facets from the fixture instead of the network.
class _FixtureFilters extends SessionFilterController {
  _FixtureFilters() : super(ApiClient('https://api.example.test/v1', _NoTokens()), 'org');
  int loads = 0;
  @override
  Future<void> loadFacets() async {
    loads++;
    facets = SessionFacets.fromJson(facetsJson);
    notifyListeners();
  }
}

/// Two pages of sessions: the newest has no worktree, the older one has.
class _PagedClient extends ApiClient {
  _PagedClient() : super('https://api.example.test/v1', _NoTokens());
  final cursors = <String?>[];
  @override
  Future<({List<SessionRow> rows, String? cursor})> sessionRowsPage(String org,
      {String? agentId, String? cursor, int limit = 50}) async {
    cursors.add(cursor);
    SessionRow row(String id, String iso) => SessionRow.fromJson(
        {'sessionId': id, 'agentId': 'a1', 'workspaceIsolation': iso, 'sessionKey': {'platform': 'webchat'}});
    return cursor == null ? (rows: [row('s1', 'shared')], cursor: 'p2') : (rows: [row('s2', 'session')], cursor: null);
  }
}

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  final f = SessionFacets.fromJson(facetsJson);

  List<String> labels(SessionFacet facet, {String? selected}) => filterOptions(l, facet, f,
          agents: agents, userId: 'u-me', userName: 'Me Myself', selected: selected)
      .map((o) => o.label)
      .toList();

  test('filters map to the console query parameters', () {
    const defaults = {'kind': ['conversation'], 'tasks': 'exclude', 'dreams': 'exclude'};
    expect(const SessionFilters().query, defaults);
    expect(const SessionFilters().active, isFalse);
    expect(
      const SessionFilters(agent: 'a1', integration: 'slack', channel: 'C1', trigger: 'u-2').query,
      {...defaults, 'agentId': 'a1', 'integration': 'slack', 'channel': 'C1', 'triggeredBy': 'u-2'},
    );
    // Chat channels collapse to one value, sent as a platform filter.
    expect(const SessionFilters(channel: 'webchat').query, {...defaults, 'platform': 'webchat'});
    // GitHub triggers are per repository.
    expect(const SessionFilters(trigger: 'github-repo:42').query, {...defaults, 'githubRepoId': '42'});
    expect(const SessionFilters(trigger: 'github-repo:x').query, {...defaults, 'triggeredBy': 'github-repo:x'});
    expect(const SessionFilters().with_(SessionFacet.channel, 'C1'), const SessionFilters(channel: 'C1'));
  });

  test('all seven selections have stable repeated keys and only exclude unselected legacy kinds', () {
    final client = ApiClient('https://api.example.test/v1/', _NoTokens());
    const defaults = SessionFilters();
    expect(defaults.toggle(SessionKind.conversation), same(defaults));
    final both = defaults.toggle(SessionKind.task);
    final all = both.toggle(SessionKind.dream);
    expect(all, SessionFilters.all);
    expect(all.hashCode, SessionFilters.all.hashCode);
    expect(all.query, isEmpty);
    final cases = {
      defaults: ['conversation'],
      both: ['conversation', 'task'],
      both.toggle(SessionKind.conversation): ['task'],
      defaults.toggle(SessionKind.dream): ['conversation', 'dream'],
      defaults.toggle(SessionKind.dream).toggle(SessionKind.conversation): ['dream'],
      all.toggle(SessionKind.conversation): ['task', 'dream'],
    };
    expect(cases, hasLength(6));
    for (final MapEntry(key: filters, value: kinds) in cases.entries) {
      final uri = client.uri('/sessions', {
        ...filters.query, 'cursor': 'a&b +%', 'unused': '', 'missing': null,
      });
      expect(uri.path, '/v1/sessions');
      expect(uri.queryParametersAll, {
        'kind': kinds,
        if (!kinds.contains('task')) 'tasks': ['exclude'],
        if (!kinds.contains('dream')) 'dreams': ['exclude'],
        'cursor': ['a&b +%'],
      });
    }
  });

  test('facets decode and tolerate missing fields', () {
    expect(f.agents, ['a1', 'a2', 'gone']);
    expect(f.channels, hasLength(5));
    expect(f.triggers.firstWhere((t) => t.value == 'hook:h1').filterValue, 'github-repo:42');
    expect(() => SessionFacets.fromJson(null), returnsNormally);
    expect(SessionFacets.fromJson({'channels': [{}]}).channels, isEmpty);
  });

  test('page total is read', () {
    expect(ConversationPage.fromJson({'conversations': [], 'total': 7}).total, 7);
    expect(ConversationPage.fromJson({'conversations': []}).total, isNull);
  });

  test('agent pills: roster agents in the facet, then named facet-only ids', () {
    expect(labels(SessionFacet.agent), ['deploy-bot', 'Review bot', 'old-bot']);
  });

  test('integration and channel pills use console names', () {
    expect(labels(SessionFacet.integration), ['Slack', 'Chat', 'GitHub']);
    expect(labels(SessionFacet.channel), ['#deploys', '@Dana', 'Chat', 'GitHub']);
    final webchat = filterOptions(l, SessionFacet.channel, f).where((o) => o.label == 'Chat');
    expect(webchat.single.value, 'webchat');
  });

  test('trigger options: agents, people (me marked), schedules, events per repo', () {
    expect(labels(SessionFacet.trigger),
        ['Review bot', 'Bo', 'Me Myself (me)', 'Schedule 01234567', 'GitHub · acme/api']);
    final groups = filterOptions(l, SessionFacet.trigger, f, agents: agents).map((o) => o.group).toSet();
    expect(groups, {TriggerGroup.agents, TriggerGroup.people, TriggerGroup.schedules, TriggerGroup.events});
  });

  test('agents sort by last session, name and status', () {
    final now = DateTime(2026, 11, 4, 12);
    const list = [
      Agent(id: 'a', name: 'alpha', status: 'inactive'),
      Agent(id: 'b', name: 'beta', status: 'active'),
      Agent(id: 'c', name: 'gamma', status: 'active', paused: true),
      Agent(id: 'd', name: 'delta', status: 'active'),
    ];
    final last = {'a': now, 'c': now.subtract(const Duration(hours: 1)), 'd': now.subtract(const Duration(days: 2))};
    List<String> ids(AgentSort s) => sortAgents(list, s, last).map((a) => a.id).toList();
    expect(ids(AgentSort.lastSession), ['a', 'c', 'd', 'b']);
    expect(ids(AgentSort.name), ['a', 'b', 'd', 'c']);
    // online (d has a session, b none) · paused · offline
    expect(ids(AgentSort.status), ['d', 'b', 'c', 'a']);
  });

  test('agent repo label and session worktrees', () {
    expect(AgentRepo.fromJson({'mode': 'git', 'gitRepo': 'https://github.com/acme/infra.git'})!.label, 'acme/infra');
    expect(AgentRepo.fromJson({'mode': 'git', 'gitRepo': 'git@github.com:acme/api.git'})!.label, 'acme/api');
    expect(AgentRepo.fromJson({'mode': 'scratch'}), isNull);
    final rows = [
      for (final (id, iso, purged) in [('s1', 'session', null), ('s2', 'shared', null), ('s3', 'session', 'x')])
        SessionRow.fromJson({
          'sessionId': id,
          'agentId': 'a1',
          'workspaceIsolation': iso,
          'contentPurgedAt': purged,
          'sessionKey': {'platform': 'webchat'},
        }),
    ];
    expect(worktreeSessions(rows, 'a1').map((r) => r.sessionId), ['s1']);
  });

  test('a selected value the facets no longer list still has a pill', () {
    expect(labels(SessionFacet.channel, selected: 'C404'), contains('C404'));
  });

  testWidgets('filter bar: a dropdown opens its sheet, a pick applies and closes it', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final ctl = _FixtureFilters()..setTotal(12);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SessionFilterBar(ctl: ctl, who: const FilterContext(agents: agents, userId: 'u-me')),
        ),
      ),
    ));
    for (final s in ['Agent', 'Integration', 'Channel', 'Trigger']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('12 sessions'), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);

    await tester.tap(find.text('Channel'));
    await tester.pumpAndSettle();
    expect(find.text('Filter by channel'), findsOneWidget);
    expect(find.text('All channels'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'dep');
    await tester.pumpAndSettle();
    expect(find.text('@Dana'), findsNothing);
    await tester.tap(find.text('#deploys'));
    await tester.pumpAndSettle();
    expect(ctl.filters, const SessionFilters(channel: 'C1'));
    expect(find.text('Filter by channel'), findsNothing);
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(ctl.filters.query, {'kind': ['conversation', 'task'], 'channel': 'C1', 'dreams': 'exclude'});
    await tester.tap(find.text('Conversations'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    expect(ctl.filters.kinds, {SessionKind.task});
    await tester.tap(find.text('Dreams'));
    await tester.pumpAndSettle();
    expect(ctl.filters.kinds, {SessionKind.task, SessionKind.dream});
    // The dropdown now shows the pick; "Clear all" drops it.
    expect(find.text('#deploys'), findsOneWidget);
    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(ctl.filters.active, isFalse);
    expect(ctl.filters.kinds, {SessionKind.conversation});

    await tester.ensureVisible(find.text('Trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();
    for (final h in ['AGENTS', 'PEOPLE', 'SCHEDULES', 'EVENTS']) {
      expect(find.text(h), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('type choices and count wrap at phone and desktop widths with large text', (tester) async {
    await tester.runAsync(() async {
      final geist = FontLoader(sansFamily)..addFont(rootBundle.load('assets/fonts/Geist-Regular.ttf'));
      await geist.load();
      for (final (family, path) in [
        (monoFamily, 'assets/fonts/GeistMono-Regular.ttf'),
        ('packages/cupertino_icons/CupertinoIcons', 'packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(path))).load();
      }
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ctl = _FixtureFilters()..set(SessionFilters.all)..setTotal(123456);
    try {
      for (final (platform, size, brightness, scale) in [
        (TargetPlatform.iOS, const Size(375, 667), Brightness.light, 1.0),
        (TargetPlatform.iOS, const Size(375, 900), Brightness.dark, 3.1),
        (TargetPlatform.android, const Size(375, 667), Brightness.dark, 1.0),
        (TargetPlatform.macOS, const Size(760, 520), Brightness.dark, 1.0),
        (TargetPlatform.macOS, const Size(1280, 800), Brightness.light, 1.0),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = size;
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(size),
          theme: buildTheme(brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                SessionFilterBar(ctl: ctl, who: const FilterContext()),
              ]),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Agent', 'Integration', 'Channel', 'Trigger', 'Conversations', 'Tasks', 'Dreams', 'Clear all']) {
          final tap = find.ancestor(of: find.text(label), matching: find.byType(InkWell));
          expect(tester.getSize(tap).height, greaterThanOrEqualTo(44));
          expect(tester.getSize(tap).width, greaterThanOrEqualTo(44));
        }
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('worktrees are read page by page until the last one', () async {
    final client = _PagedClient();
    final list = WorktreeList(client, 'org', 'a1');
    expect(list.hasMore, isTrue);
    await list.more();
    // Newest page: shared sessions only, but older ones may still have worktrees.
    expect(list.worktrees, isEmpty);
    expect(list.hasMore, isTrue);
    await list.more();
    expect(list.worktrees.map((w) => w.sessionId), ['s2']);
    expect(list.hasMore, isFalse);
    await list.more();
    expect(client.cursors, [null, 'p2']);
  });
}
