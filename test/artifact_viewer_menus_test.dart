import 'package:agentconnect/core/api/artifacts.dart';
import 'package:agentconnect/core/artifacts/cache.dart';
import 'package:agentconnect/features/artifacts/artifact_viewer.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artifact_fakes.dart';
import 'artifacts_test.dart' show artifactJson, id, revisionJson;

const _all = {'rename': true, 'changeAudience': true, 'sharePublic': true, 'revokeShares': true};

/// The viewer's artifact with `permissions` and `forkedFrom`, and `updateArtifact` / `deleteArtifact` from memory.
class _Api extends FakeArtifactApi {
  Map<String, bool>? permissions = _all;
  Map<String, Object?>? forkedFrom;
  String title = 'Q4 sales dashboard';
  String visibility = 'org';
  final calls = <({String method, String path, Object? body})>[];

  Map<String, Object?> get _artifact => {
        ...artifactJson(latest: latest, kept: kept),
        'title': title,
        'audience': {'visibility': visibility},
        'permissions': permissions,
        'forkedFrom': forkedFrom,
      };

  @override
  Future<dynamic> request(String method, String path, {Map<String, String?>? query, Object? body}) async {
    calls.add((method: method, path: path, body: body));
    if (path == '/orgs/org/artifacts/$id') {
      if (method == 'PATCH') {
        final b = body! as Map;
        title = (b['title'] as String?) ?? title;
        visibility = (b['audience'] as String?) ?? visibility;
        return _artifact;
      }
      if (method == 'DELETE') return null;
      paths.add(path);
      return _artifact;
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

/// Frames enough for a sheet or route to finish; a spinner in the body keeps pumpAndSettle from returning on iOS.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Taps [text] in the open menu, scrolling to it first.
Future<void> _pick(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.scrollUntilVisible(f, 80, scrollable: find.byType(Scrollable).last);
  await tester.tap(f);
  await _settle(tester);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ArtifactCache.debugReset();
    ArtifactsAvailability.debugSet('https://example.test/v1', true);
  });

  /// The viewer pushed over a launcher, on a 375 × 667 phone.
  Future<void> viewer(WidgetTester tester, _Api api, {bool writable = true}) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapArtifactApp(
      _App(api, writable: writable),
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const ArtifactViewer(artifactId: id),
              )),
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('launch'));
    await _settle(tester);
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('twelve revisions: the menu fits the screen and scrolls to r1 (${platform.name})', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final api = _Api()
          ..latest = 12
          ..kept = [for (var n = 12; n >= 1; n--) n];
        await viewer(tester, api);
        expect(find.text('r12'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Revision 12, choose another'));
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: 'no overflow');
        final sheet = platform == TargetPlatform.iOS ? find.byType(CupertinoActionSheet) : find.byType(BottomSheet);
        final r1 = find.textContaining('r1 · writer');
        await tester.scrollUntilVisible(r1, 80,
            scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
        await tester.tap(r1);
        await _settle(tester);
        expect(find.text('r1'), findsOneWidget);
        expect(find.text('A newer revision (r12) is available.'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets("More offers the row menu's owner actions as permissions allow", (tester) async {
    await viewer(tester, _Api());
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    for (final t in ['Share', 'Copy link', 'Rename', 'Change who can see it', 'Delete']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('no owner actions without the rights, nor for a view-only sign-in', (tester) async {
    await viewer(tester, _Api()..permissions = const {});
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    expect(find.text('Copy link'), findsOneWidget);
    for (final t in ['Rename', 'Change who can see it', 'Delete']) {
      expect(find.text(t), findsNothing, reason: t);
    }
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);

    await tester.pumpWidget(const SizedBox());
    ArtifactCache.debugReset();
    await viewer(tester, _Api(), writable: false);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    expect(find.textContaining('View only.'), findsOneWidget);
    for (final t in ['Share', 'Rename', 'Change who can see it', 'Delete']) {
      expect(find.text(t), findsNothing, reason: t);
    }
  });

  testWidgets('rename from the viewer retitles it', (tester) async {
    final api = _Api();
    await viewer(tester, api);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    await _pick(tester, 'Rename');
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Q4 dashboard v2');
    await tester.tap(find.widgetWithText(TextButton, 'Rename'));
    await _settle(tester);
    expect(api.calls.last.method, 'PATCH');
    expect(api.calls.last.body, {'title': 'Q4 dashboard v2'});
    expect(find.text('Q4 dashboard v2'), findsOneWidget);
  });

  testWidgets('change who can see it from the viewer', (tester) async {
    final api = _Api();
    await viewer(tester, api);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    await _pick(tester, 'Change who can see it');
    await _settle(tester);
    await tester.tap(find.text('Private (only the owner)'));
    await _settle(tester);
    expect(api.calls.last.body, {'audience': 'private'});
    expect(find.textContaining('· Private ·'), findsOneWidget);
  });

  testWidgets('delete from the viewer confirms, then closes the viewer', (tester) async {
    final api = _Api();
    await viewer(tester, api);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    await _pick(tester, 'Delete');
    await _settle(tester);
    expect(find.text('Delete “Q4 sales dashboard”?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await _settle(tester);
    expect(api.calls.any((c) => c.method == 'DELETE'), isTrue);
    expect(find.byType(ArtifactViewer), findsNothing);
    expect(find.text('launch'), findsOneWidget);
  });

  testWidgets('a fork says what it was forked from, with the title only when it can be seen', (tester) async {
    await viewer(tester, _Api()..forkedFrom = {'artifactId': 'src', 'revision': 2, 'title': 'Source plan'});
    expect(find.text('Fork of Source plan'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    ArtifactCache.debugReset();
    await viewer(tester, _Api()..forkedFrom = {'artifactId': 'src', 'revision': 2, 'title': null});
    expect(find.text('Fork of an artifact'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    ArtifactCache.debugReset();
    await viewer(tester, _Api());
    expect(find.textContaining('Fork of'), findsNothing);
  });

  test('forkedFrom reads the source title; an update keeps what only the row knew', () {
    final fork = Artifact.fromJson({
      ...artifactJson(),
      'forkedFrom': {'artifactId': 'src', 'revision': 2, 'title': 'Source plan'},
    })!;
    expect(fork.forkedFromId, 'src');
    expect(fork.forkedFromTitle, 'Source plan');
    expect(Artifact.fromJson({...artifactJson(), 'forkedFrom': {'artifactId': 'src', 'revision': 2, 'title': null}})!
        .forkedFromTitle, isNull);

    final row = Artifact.fromJson({
      ...artifactJson(),
      'revisions': null,
      'latest': revisionJson(3),
      'kind': 'page',
      'shared': {'any': true, 'public': true},
      'permissions': _all,
    })!;
    final updated = Artifact.fromJson({...artifactJson(), 'title': 'New'})!.keeping(row);
    expect(updated.title, 'New');
    expect(updated.kind, ArtifactKind.page);
    expect(updated.sharedPublic, isTrue);
    expect(updated.permissions?.rename, isTrue);
    expect(updated.revisions, hasLength(3));
  });
}
