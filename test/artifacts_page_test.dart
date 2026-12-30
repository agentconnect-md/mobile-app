import 'dart:async';

import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/api/models.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/core/org_data.dart';
import 'package:agentconnect/features/artifacts/artifact_manage.dart';
import 'package:agentconnect/features/artifacts/artifacts_page.dart';
import 'package:agentconnect/features/desktop/desktop_nav.dart';
import 'package:agentconnect/features/desktop/desktop_shell.dart';
import 'package:agentconnect/features/home/home_screen.dart';
import 'package:agentconnect/features/home_shell.dart';
import 'package:agentconnect/features/infra/infra_screen.dart';
import 'package:agentconnect/ui/tab_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show artifactJson, revisionJson;

const _perms = {'rename': true, 'changeAudience': true, 'sharePublic': true, 'revokeShares': true};
const _none = {'rename': false, 'changeAudience': false, 'sharePublic': false, 'revokeShares': false};

Map<String, Object?> rowJson(String id, String title,
        {String kind = 'document', bool shared = false, bool public = false, Map<String, bool> permissions = _perms,
        String visibility = 'org'}) =>
    {
      ...artifactJson(),
      'id': id,
      'title': title,
      'audience': {'visibility': visibility},
      'revisions': null,
      'latest': revisionJson(3, bytes: 4096),
      'kind': kind,
      'shared': {'any': shared, 'public': public},
      'originSessionVisible': true,
      'permissions': permissions,
    };

/// `listArtifacts`, `updateArtifact` and `deleteArtifact` from memory.
class _PageApi extends FakeArtifactApi {
  List<Map<String, Object?>> rows = [
    rowJson('a-1', 'Q4 sales dashboard', kind: 'page', shared: true, public: true),
    rowJson('a-2', 'Launch notes', shared: true),
    rowJson('a-3', 'Logo', kind: 'image', permissions: _none),
    rowJson('a-4', 'Ops runbook', kind: 'code'),
  ];
  final calls = <({String method, String path, Map<String, Object?>? query, Object? body})>[];

  @override
  Future<dynamic> request(String method, String path, {Map<String, Object?>? query, Object? body}) async {
    calls.add((method: method, path: path, query: query, body: body));
    if (path == '/orgs/org/artifacts' && method == 'GET') {
      final limit = int.parse(query?['limit'] as String? ?? '25');
      return {'artifacts': rows.take(limit).toList(), 'nextCursor': null};
    }
    final m = RegExp(r'^/orgs/org/artifacts/([^/]+)$').firstMatch(path);
    if (m != null && method == 'PATCH') {
      final row = rows.firstWhere((r) => r['id'] == m.group(1));
      final b = body! as Map;
      rows = [
        for (final r in rows)
          if (r['id'] != row['id'])
            r
          else
            {
              ...r,
              'title': b['title'] ?? r['title'],
              if (b['audience'] != null) 'audience': {'visibility': b['audience']},
            },
      ];
      return {
        ...artifactJson(),
        'id': row['id'],
        'title': b['title'] ?? row['title'],
        'audience': {'visibility': b['audience'] ?? (row['audience']! as Map)['visibility']},
      };
    }
    if (m != null && method == 'DELETE') {
      rows = [for (final r in rows) if (r['id'] != m.group(1)) r];
      return null;
    }
    return super.request(method, path, query: query, body: body);
  }
}

class _App extends FakeArtifactApp {
  _App(super.client, {this.writable = true});
  final bool writable;
  @override
  bool get canWrite => writable;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  group('models', () {
    test('a page row reads its kind and whether it is shared; an unknown kind reads as other', () {
      final a = Artifact.fromJson(rowJson('a-1', 'T', kind: 'page', shared: true, public: true))!;
      expect(a.kind, ArtifactKind.page);
      expect(a.sharedAny, isTrue);
      expect(a.sharedPublic, isTrue);
      expect(a.permissions?.rename, isTrue);
      expect(Artifact.fromJson(rowJson('a-1', 'T', kind: 'hologram'))!.kind, ArtifactKind.other);
      // A session list row has no kind: it comes from the entry.
      expect(Artifact.fromJson({...artifactJson(), 'revisions': null, 'latest': revisionJson(3)})!.kind,
          ArtifactKind.document);
    });

    test('filters become the query listArtifacts reads', () {
      expect(const ArtifactFilters().query.values.whereType<String>(), isEmpty);
      expect(const ArtifactFilters(place: ArtifactPlace.mine, kind: ArtifactKind.spreadsheet, publiclyShared: true).query,
          {'scope': 'mine', 'place': null, 'type': 'spreadsheet', 'publiclyShared': 'true'});
      expect(const ArtifactFilters(place: ArtifactPlace.shared).query, {'scope': null, 'place': 'shared', 'type': null, 'publiclyShared': null});
      expect(const ArtifactFilters(place: ArtifactPlace.mine).any, isFalse);
      expect(const ArtifactFilters(place: ArtifactPlace.mine).copyWith(kind: () => ArtifactKind.pdf).any, isTrue);
      expect(const ArtifactFilters(kind: ArtifactKind.pdf).copyWith(kind: () => null), const ArtifactFilters());
    });

    test("a row's actions follow its permissions and write access", () {
      final app = _App(_PageApi());
      final all = artifactRowActions(app, Artifact.fromJson(rowJson('a', 'T'))!);
      expect([all.share, all.rename, all.audience, all.delete], everyElement(isTrue));
      final none = artifactRowActions(app, Artifact.fromJson(rowJson('a', 'T', permissions: _none))!);
      expect(none.share, isTrue, reason: 'anyone who can view may turn on an org link');
      expect([none.rename, none.audience, none.delete], everyElement(isFalse));
      final viewOnly = artifactRowActions(_App(_PageApi(), writable: false), Artifact.fromJson(rowJson('a', 'T'))!);
      expect([viewOnly.share, viewOnly.rename, viewOnly.audience, viewOnly.delete], everyElement(isFalse));
      final fixed = artifactRowActions(
          app,
          Artifact.fromJson(rowJson('a', 'T',
              visibility: 'external',
              permissions: {'rename': true, 'changeAudience': false, 'sharePublic': true, 'revokeShares': true}))!);
      expect(fixed.audience, isFalse);
      expect(fixed.audienceFixed, isTrue);
    });
  });

  group('Artifacts page', () {
    Future<_PageApi> page(WidgetTester tester, {bool writable = true}) async {
      tester.view.physicalSize = const Size(375, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PageApi();
      await tester.pumpWidget(wrapArtifactApp(_App(api, writable: writable), const ArtifactsPage()));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('rows: title, type · agent · updated · size, and whether shared, in words', (tester) async {
      await page(tester);
      expect(find.text('Artifacts'), findsOneWidget);
      expect(find.text('Q4 sales dashboard'), findsOneWidget);
      expect(find.textContaining('Page · writer · '), findsOneWidget);
      expect(find.textContaining('4.0 KB'), findsNWidgets(4));
      expect(find.text('Public link'), findsOneWidget);
      expect(find.text('Shared with members'), findsOneWidget);
    });

    testWidgets('filters: mine, a type, publicly shared, each read from the CP', (tester) async {
      final api = await page(tester);
      await tester.tap(find.text('Mine'));
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['scope'], 'mine');
      await tester.tap(find.text('All types'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spreadsheet').last);
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['type'], 'spreadsheet');
      expect(api.calls.last.query?['scope'], 'mine');
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['publiclyShared'], 'true');
      await tester.tap(find.text('Spreadsheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All types').last);
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['type'], isNull);
    });

    testWidgets('Shared with me shows once the server keeps artifacts in places, and an empty one says what belongs there',
        (tester) async {
      final api = await page(tester);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Organization'), findsNothing);
      expect(find.text('Shared with me'), findsNothing, reason: 'an older server would answer with everything');
      api.rows = [for (final r in api.rows) {...r, 'folder': null}];
      await tester.tap(find.text('Mine'));
      await tester.pumpAndSettle();
      api.rows = [];
      await tester.tap(find.text('Shared with me'));
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['place'], 'shared');
      expect(api.calls.last.query?['scope'], isNull);
      expect(find.text('Nothing shared with you yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Clearing the filters stays in the place.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['place'], 'shared');
      expect(api.calls.last.query?['publiclyShared'], isNull);
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(api.calls.last.query?['place'], isNull);
      expect(find.text('No artifacts yet'), findsOneWidget);
    });

    testWidgets('a rename or delete made in a viewer reaches the rows', (tester) async {
      String? deleted;
      tester.view.physicalSize = const Size(375, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapArtifactApp(_App(_PageApi()), ArtifactsPage(onDeleted: (id) => deleted = id)));
      await tester.pumpAndSettle();
      ArtifactCache.changed('a-2', Artifact.fromJson({...artifactJson(), 'id': 'a-2', 'title': 'Launch notes v2'}));
      ArtifactCache.changed('a-4', null);
      await tester.pumpAndSettle();
      expect(find.text('Launch notes v2'), findsOneWidget);
      // The row keeps what only the list said.
      expect(find.text('Shared with members'), findsOneWidget);
      expect(find.text('Ops runbook'), findsNothing);
      expect(deleted, 'a-4');
    });

    testWidgets('a fork row says what it was forked from', (tester) async {
      tester.view.physicalSize = const Size(375, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PageApi()
        ..rows = [
          {...rowJson('a-1', 'Plan copy'), 'forkedFrom': {'artifactId': 'src', 'revision': 2, 'title': 'Source plan'}},
          {...rowJson('a-2', 'Hidden copy'), 'forkedFrom': {'artifactId': 'src2', 'revision': 1, 'title': null}},
          rowJson('a-3', 'Original'),
        ];
      await tester.pumpWidget(wrapArtifactApp(_App(api), const ArtifactsPage()));
      await tester.pumpAndSettle();
      expect(find.text('Fork of Source plan'), findsOneWidget);
      expect(find.text('Fork of an artifact'), findsOneWidget);
      expect(find.textContaining('Fork of'), findsNWidgets(2));
    });

    testWidgets("the row menu offers what the row's permissions allow", (tester) async {
      await page(tester);
      await tester.tap(find.byTooltip('Actions for “Q4 sales dashboard”'));
      await tester.pumpAndSettle();
      for (final t in ['Open', 'Share', 'Rename', 'Change who can see it', 'Delete']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for “Logo”'));
      await tester.pumpAndSettle();
      expect(find.text('Share'), findsOneWidget);
      for (final t in ['Rename', 'Change who can see it', 'Delete']) {
        expect(find.text(t), findsNothing, reason: t);
      }
    });

    testWidgets('a view-only sign-in: Open only, and the view-only notice', (tester) async {
      await page(tester, writable: false);
      expect(find.textContaining('View only.'), findsOneWidget);
      await tester.tap(find.byTooltip('Actions for “Q4 sales dashboard”'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      for (final t in ['Share', 'Rename', 'Change who can see it', 'Delete']) {
        expect(find.text(t), findsNothing, reason: t);
      }
    });

    testWidgets('rename asks for the title and updates the row', (tester) async {
      final api = await page(tester);
      await tester.tap(find.byTooltip('Actions for “Launch notes”'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Launch notes v2');
      await tester.tap(find.widgetWithText(TextButton, 'Rename'));
      await tester.pumpAndSettle();
      expect(api.calls.last.method, 'PATCH');
      expect(api.calls.last.body, {'title': 'Launch notes v2'});
      expect(find.text('Launch notes v2'), findsOneWidget);
    });

    testWidgets('change who can see it', (tester) async {
      final api = await page(tester);
      await tester.tap(find.byTooltip('Actions for “Launch notes”'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change who can see it'));
      await tester.pumpAndSettle();
      expect(find.text('Existing share links stay on. Turn them off in Share.'), findsOneWidget);
      await tester.tap(find.text('Private (only the owner)'));
      await tester.pumpAndSettle();
      expect(api.calls.last.body, {'audience': 'private'});
    });

    testWidgets('delete confirms first, then the row leaves the list', (tester) async {
      final api = await page(tester);
      await tester.tap(find.byTooltip('Actions for “Ops runbook”'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete “Ops runbook”?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(api.calls.any((c) => c.method == 'DELETE' && c.path.endsWith('/a-4')), isTrue);
      expect(find.text('Ops runbook'), findsNothing);
    });
  });

  group('Mobile shell', () {
    Future<_PageApi> showShell(WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PageApi();
      final data = OrgData(api, 'org', null)
        ..agents = []
        ..machines = []
        ..myChats = []
        ..recent = []
        ..homePage = const ConversationPage(conversations: []);
      addTearDown(data.dispose);
      await tester.pumpWidget(wrapArtifactApp(_App(api)..orgData = data, const HomeShell()));
      await tester.pumpAndSettle();
      return api;
    }

    final tabs = find.byType(AppTabBar);
    Finder tab(String label) => find.descendant(of: tabs, matching: find.text(label));

    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets('${platform.name}: Artifacts is fourth and Infra returns to Home', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await showShell(tester);
          final positions = ['Home', 'Agents', 'Sessions', 'Artifacts'].map((label) => tester.getCenter(tab(label)).dx);
          expect(positions, orderedEquals(positions.toList()..sort()));
          expect(tab('Infra'), findsNothing);
          expect(tester.widget<AppTabBar>(tabs).index, 0);

          await tester.tap(tab('Artifacts'));
          await tester.pumpAndSettle();
          expect(tester.widget<AppTabBar>(tabs).index, 3);
          expect(tester.widget<ArtifactsPage>(find.byType(ArtifactsPage)).root, isTrue);
          expect(find.text('Ops runbook'), findsOneWidget);
          expect(find.byType(BackButton), findsNothing);

          await tester.tap(tab('Home'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Details'));
          await tester.tap(find.text('Details'));
          await tester.pumpAndSettle();
          expect(find.byType(InfraScreen), findsOneWidget);
          expect(tabs, findsNothing);
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.byType(InfraScreen), findsNothing);
          expect(find.byType(HomeScreen), findsOneWidget);
          expect(tester.widget<AppTabBar>(tabs).index, 0);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    testWidgets('the Artifacts tab reports when a deployment does not offer artifacts', (tester) async {
      ArtifactsAvailability.debugSet('https://example.test/v1', false);
      final api = await showShell(tester);
      await tester.tap(tab('Artifacts'));
      await tester.pumpAndSettle();
      expect(find.text('Artifacts are not enabled'), findsOneWidget);
      expect(api.calls.any((call) => call.path == '/orgs/org/artifacts'), isFalse);
    });
  });

  group('Home', () {
    Future<void> home(WidgetTester tester) async {
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapArtifactApp(_App(_PageApi()), HomeScreen(onTab: (_) {})));
      // Home's other sections spin without organization data: pump rather than settle.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('phones: Recent artifacts with three rows and All, which opens the Artifacts page', (tester) async {
      await home(tester);
      expect(find.text('Recent artifacts'), findsOneWidget);
      expect(find.text('Q4 sales dashboard'), findsOneWidget);
      expect(find.text('Logo'), findsOneWidget);
      expect(find.text('Ops runbook'), findsNothing);
      final all = find.descendant(
          of: find.ancestor(of: find.text('Recent artifacts'), matching: find.byType(Row)).first,
          matching: find.text('All'));
      await tester.tap(all);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ArtifactsPage), findsOneWidget);
    });

    testWidgets('pull to refresh reads Recent artifacts again: a first artifact shows up', (tester) async {
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PageApi()..rows = [];
      await tester.pumpWidget(wrapArtifactApp(_App(api), HomeScreen(onTab: (_) {})));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Recent artifacts'), findsNothing);
      api.rows = [rowJson('a-9', 'Fresh report')];
      unawaited(tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator).first).show());
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.calls.where((c) => c.path == '/orgs/org/artifacts'), hasLength(2));
      expect(find.text('Recent artifacts'), findsOneWidget);
      expect(find.text('Fresh report'), findsOneWidget);
    });

    testWidgets('a rename or delete on the Artifacts page shows on Home without a refresh', (tester) async {
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PageApi();
      await tester.pumpWidget(wrapArtifactApp(_App(api), HomeScreen(onTab: (_) {})));
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      expect(find.text('Launch notes'), findsOneWidget);
      expect(find.text('Ops runbook'), findsNothing);
      await tester.tap(find.descendant(
          of: find.ancestor(of: find.text('Recent artifacts'), matching: find.byType(Row)).first,
          matching: find.text('All')));
      await settle();
      final page = find.byType(ArtifactsPage);
      await tester.tap(find.byTooltip('Actions for “Launch notes”'));
      await settle();
      await tester.tap(find.text('Rename'));
      await settle();
      await tester.enterText(find.byType(TextField), 'Launch notes v2');
      await tester.tap(find.widgetWithText(TextButton, 'Rename'));
      await settle();
      await tester.tap(find.byTooltip('Actions for “Q4 sales dashboard”'));
      await settle();
      await tester.tap(find.text('Delete'));
      await settle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await settle();
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle();
      expect(page, findsNothing);
      expect(find.text('Launch notes v2'), findsOneWidget);
      expect(find.text('Launch notes'), findsNothing);
      expect(find.text('Q4 sales dashboard'), findsNothing);
      expect(find.text('Ops runbook'), findsOneWidget, reason: 'the next artifact takes the deleted one\'s place');
    });

    testWidgets('a fork made elsewhere shows first on Home', (tester) async {
      final api = _PageApi();
      tester.view.physicalSize = const Size(375, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(wrapArtifactApp(_App(api), HomeScreen(onTab: (_) {})));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final fork = rowJson('a-5', 'Fork of the dashboard');
      api.rows = [fork, ...api.rows];
      ArtifactCache.changed('a-5', Artifact.fromJson(fork));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Fork of the dashboard'), findsOneWidget);
      expect(find.text('Logo'), findsNothing);
    });

    testWidgets('a deployment without artifacts shows no section', (tester) async {
      ArtifactsAvailability.debugSet('https://example.test/v1', false);
      await home(tester);
      expect(find.text('Recent artifacts'), findsNothing);
    });

    testWidgets('the Mac has no Home section: Artifacts is in its sidebar', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await home(tester);
        expect(find.text('Recent artifacts'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  testWidgets('the Mac sidebar has Artifacts where the deployment offers them', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      final nav = DesktopNav();
      addTearDown(nav.dispose);
      await tester.pumpWidget(wrapArtifactApp(
        _App(_PageApi()),
        Material(
          child: ListenableBuilder(
            listenable: nav,
            builder: (context, _) => Row(children: [DesktopSidebar(nav: nav, compact: false)]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final labels = ['Home', 'Agents', 'Sessions', 'Artifacts', 'Infra'];
      final ys = [for (final t in labels) tester.getTopLeft(find.text(t)).dy];
      expect(ys, orderedEquals([...ys]..sort()));
      await tester.tap(find.text('Artifacts'));
      await tester.pump();
      expect(nav.tab, DesktopNav.artifacts);
      nav.showArtifact(Artifact.fromJson(rowJson('a-1', 'Q4 sales dashboard'))!);
      expect(nav.artifactsDetail?.artifactId, 'a-1');
      nav.closeArtifact('a-1');
      expect(nav.artifactsDetail, isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
